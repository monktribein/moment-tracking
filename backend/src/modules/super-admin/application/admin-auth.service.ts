import {
  BadRequestException,
  Injectable,
  Logger,
  NotFoundException,
  type OnApplicationBootstrap,
  UnauthorizedException,
} from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { JwtService } from "@nestjs/jwt";
import { hashPassword, upgradePasswordHash, verifyNobody, verifyPassword } from "../../../common/auth/password";
import { InjectModel } from "../../../database/orm-nest";
import type { Model } from "../../../database/orm";
import { SqlService } from "../../../database/sql/sql.service";
import { LEAD_CONNECTION } from "../../lead-collection/domain/lead-collection.constants";
import { COMPANY_MODEL, COMPANY_SUSPENDED_MESSAGE } from "../../platform/domain/platform.constants";
import { enabledModules, industryOf } from "../../platform/domain/company-modules";
import {
  ADMIN_TOKEN_SCOPE,
  ADMIN_USER_MODEL,
  PLATFORM_OWNER_ROLE,
  SUPER_ADMIN_ROLE,
  adminCompanyIds,
  type AdminCompanyChoice,
  type AdminCompanyView,
  type AdminProfile,
  type AdminTokenPayload,
} from "../domain/super-admin.constants";
import type { AdminLoginDto, ChangeAdminPasswordDto } from "../presentation/dtos/admin-auth.dto";

export interface AdminSession {
  token: string;
  expiresIn: string;
  admin: AdminProfile;
}

@Injectable()
export class AdminAuthService implements OnApplicationBootstrap {
  private readonly logger = new Logger(AdminAuthService.name);

  constructor(
    @InjectModel(ADMIN_USER_MODEL, LEAD_CONNECTION)
    private readonly admins: Model<any>,
    @InjectModel(COMPANY_MODEL, LEAD_CONNECTION)
    private readonly companies: Model<any>,
    private readonly jwt: JwtService,
    private readonly config: ConfigService,
    private readonly sql: SqlService,
  ) {}

  static normaliseEmail(value: unknown): string {
    return String(value ?? "").trim().toLowerCase();
  }

  /** A company as a Super Admin's session sees it (null when it no longer exists). */
  private async companyById(companyId: string | null | undefined): Promise<AdminCompanyView | null> {
    if (!companyId) return null;
    const company = await this.companies.findById(companyId).select("name status disabledModules industry logo").lean<any>();
    return company
      ? { id: String(company._id), name: company.name, status: company.status, modules: enabledModules(company.disabledModules, company.industry), industry: industryOf(company.industry), logo: company.logo ?? "" }
      : null;
  }

  /** Every company the Super Admin may switch to, in the order they were given (home company first). */
  private async companiesOf(admin: any): Promise<AdminCompanyChoice[]> {
    if (admin?.role !== SUPER_ADMIN_ROLE) return [];
    const ids = adminCompanyIds(admin);
    if (!ids.length) return [];
    const rows = await this.companies.find({ _id: { $in: ids } }).select("name status industry logo").lean<any[]>();
    const byId = new Map(rows.map((r) => [String(r._id), r]));
    return ids
      .map((id) => byId.get(id))
      .filter(Boolean)
      .map((r) => ({ id: String(r._id), name: r.name, status: r.status, industry: industryOf(r.industry), logo: r.logo ?? "" }));
  }

  private async view(admin: any, company: AdminCompanyView | null): Promise<AdminProfile> {
    return {
      id: admin._id.toString(),
      name: admin.name,
      email: admin.email,
      role: admin.role,
      status: admin.status,
      companyId: company?.id ?? null,
      company,
      companies: await this.companiesOf(admin),
      lastLoginAt: admin.lastLoginAt ?? null,
      createdAt: admin.createdAt,
    };
  }

  private async session(admin: any, company: AdminCompanyView | null): Promise<AdminSession> {
    const payload: AdminTokenPayload = {
      sub: admin._id.toString(),
      scope: ADMIN_TOKEN_SCOPE,
      role: admin.role,
      tv: admin.tokenVersion ?? 0,
      ...(company ? { cid: company.id } : {}),
    };
    return {
      token: this.jwt.sign(payload),
      expiresIn: this.config.get<string>("jwtExpiresIn") ?? "12h",
      admin: await this.view(admin, company),
    };
  }

  /**
   * The company a Super Admin starts in: their home company, or (when it is suspended or gone)
   * the first other one that is active. Refused when none is.
   */
  private async startCompany(admin: any): Promise<AdminCompanyView> {
    const ids = adminCompanyIds(admin);
    if (!ids.length) throw new UnauthorizedException("This admin account is not linked to a company.");
    let suspended = false;
    for (const id of ids) {
      const company = await this.companyById(id);
      if (company?.status === "active") return company;
      if (company) suspended = true;
    }
    throw new UnauthorizedException(suspended ? COMPANY_SUSPENDED_MESSAGE : "This admin account is not linked to a company.");
  }

  /**
   * Creates the platform owner from PLATFORM_OWNER_EMAIL / PLATFORM_OWNER_PASSWORD
   * when no platform owner exists yet. It never changes an existing account, so
   * editing the .env afterwards does not reset anyone's password. Super Admins
   * are created by the platform owner, one company at a time.
   */
  async onApplicationBootstrap(): Promise<void> {
    try {
      if (await this.admins.exists({ role: PLATFORM_OWNER_ROLE })) return;
      const email = AdminAuthService.normaliseEmail(this.config.get<string>("platformOwnerEmail"));
      const password = this.config.get<string>("platformOwnerPassword") ?? "";
      if (!email || !password) {
        this.logger.warn(
          "No platform owner exists yet. Set PLATFORM_OWNER_EMAIL and PLATFORM_OWNER_PASSWORD in .env and restart to create one.",
        );
        return;
      }
      if (await this.admins.exists({ email })) {
        this.logger.error(
          `PLATFORM_OWNER_EMAIL (${email}) already belongs to a Super Admin account. Choose a different email for the platform owner.`,
        );
        return;
      }
      await this.admins.create({
        name: this.config.get<string>("platformOwnerName") || "Platform Owner",
        email,
        passwordHash: await hashPassword(password),
        role: PLATFORM_OWNER_ROLE,
        status: "active",
        companyId: null,
      });
      // warn, not log: local runs print only warnings and errors, and this must be seen.
      this.logger.warn(`First start: platform owner account created for ${email}.`);
    } catch (error) {
      // Another instance created it at the same moment.
      if ((error as { code?: number })?.code === 11000) return;
      this.logger.error(`Could not create the platform owner: ${(error as Error).message}`);
    }
  }

  async login(dto: AdminLoginDto): Promise<AdminSession> {
    const email = AdminAuthService.normaliseEmail(dto.email);
    const admin = await this.admins.findOne({ email }).select("+passwordHash").lean<any>();
    const invalid = new UnauthorizedException("Invalid email or password");
    if (!admin) {
      // Same work as a real check, so response time does not reveal which emails exist.
      await verifyNobody(dto.password);
      throw invalid;
    }
    if (!(await verifyPassword(dto.password, admin.passwordHash))) throw invalid;
    if (admin.status !== "active")
      throw new UnauthorizedException("This admin account is suspended.");

    const company = admin.role === SUPER_ADMIN_ROLE ? await this.startCompany(admin) : null;

    const lastLoginAt = new Date();
    await this.admins.updateOne({ _id: admin._id }, { $set: { lastLoginAt } });
    await upgradePasswordHash(dto.password, admin.passwordHash, (next, previous) => this.admins.updateOne({ _id: admin._id, passwordHash: previous }, { $set: { passwordHash: next } }));
    return this.session({ ...admin, lastLoginAt }, company);
  }

  /** `companyId`: the company the session works in (from the token); null for the platform owner. */
  async me(id: string, companyId: string | null): Promise<AdminProfile> {
    const admin = await this.admins.findById(id).lean<any>();
    if (!admin) throw new NotFoundException("Admin account not found");
    return this.view(admin, admin.role === SUPER_ADMIN_ROLE ? await this.companyById(companyId) : null);
  }

  /**
   * Moves a Super Admin's session to another of their companies: a new token for it, with that
   * company's modules and logo. The old token keeps working in the company it named.
   */
  async switchCompany(id: string, companyId: string): Promise<AdminSession> {
    const admin = await this.admins.findById(id).lean<any>();
    if (!admin || admin.role !== SUPER_ADMIN_ROLE) throw new BadRequestException("Only a Super Admin can switch company");
    if (!adminCompanyIds(admin).includes(companyId)) throw new NotFoundException("You do not have access to this company");
    const company = await this.companyById(companyId);
    if (!company) throw new NotFoundException("Company not found");
    if (company.status !== "active") throw new BadRequestException(COMPANY_SUSPENDED_MESSAGE);
    return this.session(admin, company);
  }

  /** Changes the password and signs out every other session (tokenVersion + 1). Returns a fresh session. */
  async changePassword(id: string, dto: ChangeAdminPasswordDto, companyId: string | null): Promise<AdminSession> {
    const admin = await this.admins.findById(id).select("+passwordHash").lean<any>();
    if (!admin) throw new UnauthorizedException("Admin account not found");
    if (!(await verifyPassword(dto.currentPassword, admin.passwordHash)))
      throw new BadRequestException("Current password is incorrect");
    if (dto.currentPassword === dto.newPassword)
      throw new BadRequestException("Choose a new password that is different from the current one");

    const updated = await this.admins
      .findOneAndUpdate(
        { _id: admin._id },
        { $set: { passwordHash: await hashPassword(dto.newPassword) }, $inc: { tokenVersion: 1 } },
        { new: true },
      )
      .lean<any>();
    if (!updated) throw new UnauthorizedException("Admin account not found");
    // Signed-out browsers must stop getting this account's pushes; this one registers again.
    await this.sql.exec(`DELETE FROM leads.push_devices WHERE user_id = $1`, [String(admin._id)]);
    return this.session(updated, updated.role === SUPER_ADMIN_ROLE ? await this.companyById(companyId) : null);
  }
}
