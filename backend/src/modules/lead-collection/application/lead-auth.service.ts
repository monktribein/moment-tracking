import { Injectable, UnauthorizedException } from "@nestjs/common";
import { JwtService } from "@nestjs/jwt";
import { upgradePasswordHash, verifyNobody, verifyPassword } from "../../../common/auth/password";
import { InjectModel } from "../../../database/orm-nest";
import type { Model } from "../../../database/orm";
import { leadCollectionConfig } from "../config/lead-collection.config";
import {
  LEAD_CONNECTION,
  LEAD_USER_MODEL,
} from "../domain/lead-collection.constants";
import { COMPANY_MODEL, COMPANY_SUSPENDED_MESSAGE } from "../../platform/domain/platform.constants";
import { MODULE_DISABLED_CODE, enabledModules, moduleDisabledMessage } from "../../platform/domain/company-modules";
import type {
  AuthenticatedLeadUser,
  LeadTokenPayload,
  LeadUserDocument,
  LeadUserRecord,
} from "../domain/lead-collection.types";
import type { LeadLoginDto } from "../presentation/dtos/lead-auth.dto";
import { LeadUsersService } from "./lead-users.service";

export interface LeadLoginResult {
  token: string;
  expiresIn: string;
  user: AuthenticatedLeadUser;
}

@Injectable()
export class LeadAuthService {
  private readonly config = leadCollectionConfig();

  constructor(
    @InjectModel(LEAD_USER_MODEL, LEAD_CONNECTION)
    private readonly leadUsers: Model<LeadUserDocument>,
    @InjectModel(COMPANY_MODEL, LEAD_CONNECTION)
    private readonly companies: Model<any>,
    private readonly jwt: JwtService,
  ) {}

  private toAuthenticated(user: LeadUserRecord): AuthenticatedLeadUser {
    return {
      id: user._id.toString(),
      companyId: String(user.companyId),
      name: user.name,
      phone: user.phone,
      email: user.email ?? "",
      role: user.role,
      status: user.status,
      region: user.region ?? "",
      state: (user as any).state ?? "",
      district: (user as any).district ?? "",
      employeeCode: user.employeeCode ?? "",
    };
  }

  async login(dto: LeadLoginDto): Promise<LeadLoginResult> {
    const phone = LeadUsersService.normalisePhone(dto.phone);
    if (phone.length !== 10)
      throw new UnauthorizedException("Enter a valid 10-digit mobile number");

    const user = await this.leadUsers
      .findOne({ phone })
      .select("+passwordHash")
      .lean<LeadUserRecord>();

    const invalid = new UnauthorizedException("Invalid phone or password");
    if (!user) {
      await verifyNobody(dto.password);
      throw invalid;
    }
    if (!user.passwordHash || !(await verifyPassword(dto.password, user.passwordHash))) throw invalid;

    if (!user.createdByAdminId?.trim() || !user.companyId?.trim()) throw invalid;
    // Suspending a company also bumps every staff tokenVersion, so sessions
    // already open end too; this stops new sign-ins while it stays suspended.
    const company = await this.companies.findById(user.companyId).select("status disabledModules industry").lean<any>();
    if (!company) throw invalid;
    if (company.status !== "active") throw new UnauthorizedException(COMPANY_SUSPENDED_MESSAGE);
    // This app is the Field tracking module; the platform owner may have switched it off.
    if (!enabledModules(company.disabledModules, company.industry).includes("field_tracking"))
      throw new UnauthorizedException(moduleDisabledMessage(["field_tracking"]));
    if (!user.state?.trim() || !user.district?.trim())
      throw new UnauthorizedException(
        "No state and district are assigned to this account. Contact your supervisor.",
      );

    if (user.status !== "active")
      throw new UnauthorizedException(
        "This field agent account is suspended. Contact your supervisor.",
      );

    await this.leadUsers.updateOne(
      { _id: user._id },
      { $set: { lastLoginAt: new Date() } },
    );
    await upgradePasswordHash(dto.password, user.passwordHash, (next, previous) => this.leadUsers.updateOne({ _id: user._id, passwordHash: previous }, { $set: { passwordHash: next } }));

    const authUser = this.toAuthenticated(user);

    const payload: LeadTokenPayload = {
      sub: user._id.toString(),
      scope: "lead",
      role: user.role,
      tv: user.tokenVersion ?? 0,
    };

    return {
      token: this.jwt.sign(payload, {
        secret: this.config.jwtSecret,
        expiresIn: this.config.jwtExpiresIn as never,
        issuer: this.config.jwtIssuer,
        audience: this.config.jwtAudience,
      }),
      expiresIn: this.config.jwtExpiresIn,
      user: authUser,
    };
  }

  async resolveFromToken(token: string): Promise<AuthenticatedLeadUser> {
    let payload: LeadTokenPayload;
    try {
      payload = await this.jwt.verifyAsync<LeadTokenPayload>(token, {
        secret: this.config.jwtSecret,
        issuer: this.config.jwtIssuer,
        audience: this.config.jwtAudience,
      });
    } catch {
      throw new UnauthorizedException("Session expired. Please sign in again.");
    }
    if (payload.scope !== "lead")
      throw new UnauthorizedException("This token is not valid for lead access");

    const user = await this.leadUsers
      .findById(payload.sub)
      .lean<LeadUserRecord>();
    if (!user) throw new UnauthorizedException("Field agent account not found");
    if (!user.createdByAdminId?.trim() || !user.companyId?.trim())
      throw new UnauthorizedException("Field agent account is not authorised");
    if (!user.state?.trim() || !user.district?.trim())
      throw new UnauthorizedException("Field agent jurisdiction is not assigned");
    if (user.status !== "active")
      throw new UnauthorizedException("This field agent account is suspended");
    if ((payload.tv ?? 0) !== (user.tokenVersion ?? 0))
      throw new UnauthorizedException("Session expired. Please sign in again.");
    // Switching Field tracking off takes effect on the next request. The whole app is that module,
    // so the session is refused (401: the app signs out and sign-in shows why). It works again,
    // with the same token, once the module is back on.
    const company = await this.companies.findById(user.companyId).select("disabledModules industry").lean<any>();
    if (!enabledModules(company?.disabledModules, company?.industry).includes("field_tracking"))
      throw new UnauthorizedException({ message: moduleDisabledMessage(["field_tracking"]), code: MODULE_DISABLED_CODE });

    return this.toAuthenticated(user);
  }
}
