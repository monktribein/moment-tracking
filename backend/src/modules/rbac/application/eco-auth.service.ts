import { BadRequestException, ConflictException, Injectable, NotFoundException, UnauthorizedException } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { JwtService } from "@nestjs/jwt";
import { compare, hash } from "bcryptjs";
import { SqlService } from "../../../database/sql/sql.service";
import { AuditService } from "../../audit/application/audit.service";
import { ECO_TOKEN_SCOPE, type EcoTokenPayload, type Principal } from "../domain/principal";
import { inactiveReason, RbacService, type UserRow } from "./rbac.service";
import { MobileOtpService } from "./mobile-otp.service";
import { tenDigits, WhatsAppService } from "../../notifications/application/whatsapp.service";
import { industryOf, type Industry } from "../../platform/domain/company-modules";
import { domainProblem, normalizeDomain } from "../../platform/domain/company-domain";
import { activeAdminCompanyId } from "../../super-admin/domain/super-admin.constants";

const DUMMY_HASH = "$2b$10$CwTycUXWue0Thq9StjUM0uJ8.2LzvJFuG7cJ5SvQ2m5r7L1Z8d1mK";

/** The signed-in person's company as the apps show it: name, industry and logo (a data: URL, or ""). */
export interface EcoCompany {
  id: string;
  name: string;
  industry: Industry;
  logo: string;
}

export interface EcoSession {
  token: string;
  expiresIn: string;
  user: ReturnType<EcoAuthService["profile"]>;
}

@Injectable()
export class EcoAuthService {
  constructor(
    private readonly sql: SqlService,
    private readonly rbac: RbacService,
    private readonly jwt: JwtService,
    private readonly config: ConfigService,
    private readonly audit: AuditService,
    private readonly otp: MobileOtpService,
    private readonly whatsapp: WhatsAppService,
  ) {}

  private get rounds(): number {
    return Number(process.env.ECO_BCRYPT_ROUNDS) > 0 ? Number(process.env.ECO_BCRYPT_ROUNDS) : 10;
  }

  /** Session lifetime: ECO_JWT_EXPIRES_IN (default 8h). After it the token is refused and the user signs in again. */
  get expiresIn(): string {
    return process.env.ECO_JWT_EXPIRES_IN || "8h";
  }

  /** Extra parts of an app this server can do for this person right now. An app hides what is not listed. */
  private features(p: Principal): string[] {
    // The customer confirms the review of a field agent's visit with an OTP, so WhatsApp has to deliver.
    return p.role === "customer" && p.modules.includes("field_tracking") && this.whatsapp.delivers ? ["visit_reviews"] : [];
  }

  profile(p: Principal, company?: EcoCompany | null) {
    return {
      id: p.id,
      kind: p.kind,
      name: p.name,
      email: p.email,
      phone: p.phone,
      role: p.role,
      roleName: p.roleName ?? p.role,
      permissions: p.permissions,
      modules: p.modules,
      features: this.features(p),
      industry: p.industry,
      companyId: p.companyId,
      company: company ?? null,
      employeeId: p.employeeId,
      distributorId: p.distributorId,
      partnerType: p.partnerType ?? null,
      customerId: p.customerId,
    };
  }

  private async companyOf(p: Principal) {
    const row = await this.sql.one<{ id: string; name: string; industry: string | null; logo: string | null }>(`SELECT id, name, industry, logo FROM leads.companies WHERE id = $1`, [p.companyId]);
    return row ? { id: row.id, name: row.name, industry: industryOf(row.industry), logo: row.logo ?? "" } : null;
  }

  /** A company's name and logo for its own sign-in page, by web name (slug) or id. No other company data. */
  async brand(key: string): Promise<{ id: string; name: string; logo: string; slug: string; domain: string }> {
    const invalid = new NotFoundException("This sign-in link is not valid");
    const k = key.trim().toLowerCase();
    type Row = { id: string; name: string; logo: string | null; slug: string | null; domain: string | null };
    let row: Row | null = null;
    if (k.includes(".")) {
      // The company's own domain (the dashboard opened at https://indopride.com asks for "indopride.com").
      const domain = normalizeDomain(k);
      if (!domain || domainProblem(domain)) throw invalid;
      row = await this.sql.one<Row>(`SELECT id, name, logo, slug, custom_domain AS domain FROM leads.companies WHERE custom_domain = $1 LIMIT 1`, [domain]);
    } else {
      if (!/^[a-z0-9-]{1,60}$/.test(k)) throw invalid;
      row = await this.sql.one<Row>(`SELECT id, name, logo, slug, custom_domain AS domain FROM leads.companies WHERE slug = $1 OR id = $1 LIMIT 1`, [k]);
    }
    if (!row) throw invalid;
    return { id: row.id, name: row.name, logo: row.logo ?? "", slug: row.slug ?? "", domain: row.domain ?? "" };
  }

  private sign(user: { id: string; role: string; tokenVersion: number }): string {
    const payload: EcoTokenPayload = { sub: user.id, scope: ECO_TOKEN_SCOPE, role: user.role, tv: user.tokenVersion ?? 0 };
    return this.jwt.sign(payload, { expiresIn: this.expiresIn as never });
  }

  async login(identifier: string, password: string): Promise<EcoSession> {
    const invalid = new UnauthorizedException("Invalid email, mobile number or password");
    const matches = await this.rbac.userRowByLogin(identifier);
    if (matches.length > 1) throw new UnauthorizedException("More than one account uses this email. Sign in with your mobile number.");
    const user = matches[0];
    if (!user) {
      await compare(password, DUMMY_HASH);
      throw invalid;
    }
    if (!user.passwordHash || !(await compare(password, user.passwordHash))) throw invalid;
    const reason = inactiveReason(user);
    if (reason) throw new UnauthorizedException(reason);
    await this.sql.exec(`UPDATE leads.lead_users SET last_login_at = now() WHERE id = $1`, [user.id]);
    const principal = await this.rbac.principalFromRow(user);
    await this.audit.logQuietly(principal, "auth.login", "user", user.id, null, { role: principal.role });
    return { token: this.sign({ id: user.id, role: principal.role, tokenVersion: user.tokenVersion }), expiresIn: this.expiresIn, user: this.profile(principal, await this.companyOf(principal)) };
  }

  /** Resolves a bearer token to the caller. Console (Super Admin) tokens act as the company `admin`. */
  async verifyToken(token: string): Promise<Principal> {
    const expired = new UnauthorizedException("Session expired. Please sign in again.");
    let payload: { sub?: string; scope?: string; tv?: number };
    try {
      payload = await this.jwt.verifyAsync(token);
    } catch {
      throw expired;
    }
    if (!payload.sub) throw expired;
    if (payload.scope === ECO_TOKEN_SCOPE) {
      const user = await this.rbac.userRowById(payload.sub);
      if (!user) throw expired;
      if ((payload.tv ?? 0) !== (user.tokenVersion ?? 0)) throw expired;
      const reason = inactiveReason(user);
      if (reason) throw new UnauthorizedException(reason);
      return this.rbac.principalFromRow(user);
    }
    if (payload.scope === "admin") {
      // The token names the company the Super Admin works in (cid; missing on older tokens = their home company).
      const cid = typeof (payload as { cid?: unknown }).cid === "string" ? (payload as { cid: string }).cid : undefined;
      const admin = await this.sql.one<{ id: string; name: string; email: string; role: string; status: string; tokenVersion: number; companyId: string | null; extraCompanyIds: string[] | null }>(
        `SELECT id, name, email, role, status, token_version, company_id, extra_company_ids FROM leads.admin_users WHERE id = $1`,
        [payload.sub],
      );
      if (!admin || admin.role !== "super_admin" || !admin.companyId) throw new UnauthorizedException("This token cannot use this API");
      if ((payload.tv ?? 0) !== (admin.tokenVersion ?? 0)) throw expired;
      const companyId = activeAdminCompanyId(admin, cid);
      if (!companyId) throw expired;
      const company = await this.sql.one<{ status: string; disabledModules: string[] | null; industry: string | null }>(`SELECT status, disabled_modules, industry FROM leads.companies WHERE id = $1`, [companyId]);
      if (admin.status !== "active" || company?.status !== "active") throw new UnauthorizedException("This account is suspended.");
      return this.rbac.principalForAdmin({ id: admin.id, name: admin.name, email: admin.email, companyId, companyDisabledModules: company.disabledModules, companyIndustry: company.industry });
    }
    throw new UnauthorizedException("This token is not valid here");
  }

  async me(p: Principal) {
    return this.profile(p, await this.companyOf(p));
  }

  /** A fresh token for a still-valid session (sliding expiry). */
  async refresh(p: Principal): Promise<{ token: string; expiresIn: string }> {
    if (p.kind === "admin") throw new BadRequestException("Console sessions are renewed from the console sign-in.");
    const user = await this.rbac.userRowById(p.id);
    return { token: this.sign({ id: p.id, role: p.role, tokenVersion: user?.tokenVersion ?? 0 }), expiresIn: this.expiresIn };
  }

  /** Every session of the user ends, so no phone keeps getting their push notifications either. */
  private async forgetDevices(userId: string): Promise<void> {
    await this.sql.exec(`DELETE FROM leads.push_devices WHERE user_id = $1`, [userId]);
  }

  /** Ends every session of this user (token version + 1) and stops pushes to their phones. */
  async logout(p: Principal): Promise<void> {
    if (p.kind === "user") {
      await this.sql.exec(`UPDATE leads.lead_users SET token_version = token_version + 1 WHERE id = $1`, [p.id]);
      await this.forgetDevices(p.id);
    }
    await this.audit.logQuietly(p, "auth.logout", "user", p.id);
  }

  async changePassword(p: Principal, currentPassword: string, newPassword: string): Promise<{ token: string; expiresIn: string }> {
    if (p.kind === "admin") throw new BadRequestException("Change a Super Admin password from the console.");
    const user = await this.rbac.userRowById(p.id);
    if (!user?.passwordHash || !(await compare(currentPassword, user.passwordHash))) throw new BadRequestException("Current password is incorrect");
    const row = await this.sql.one<{ tokenVersion: number }>(`UPDATE leads.lead_users SET password_hash = $2, token_version = token_version + 1 WHERE id = $1 RETURNING token_version`, [p.id, await hash(newPassword, this.rounds)]);
    // Other sessions end; the phone that changed the password registers itself again with its new session.
    await this.forgetDevices(p.id);
    await this.audit.logQuietly(p, "auth.password_changed", "user", p.id);
    return { token: this.sign({ id: p.id, role: p.role, tokenVersion: row!.tokenVersion }), expiresIn: this.expiresIn };
  }

  /** Sends a reset code by WhatsApp. Always answers the same, so it cannot be used to find out who has an account. */
  async forgotPassword(identifier: string): Promise<void> {
    const users = (await this.rbac.userRowByLogin(identifier)).filter((u) => !inactiveReason(u));
    const user = users.length === 1 ? users[0] : null;
    const mobile = tenDigits(user?.phone);
    if (user && mobile) await this.otp.issue(user.companyId, mobile, "reset_password").catch(() => undefined);
  }

  async resetPassword(identifier: string, code: string, newPassword: string): Promise<void> {
    const users = (await this.rbac.userRowByLogin(identifier)).filter((u) => !inactiveReason(u));
    const user: UserRow | undefined = users.length === 1 ? users[0] : undefined;
    const mobile = tenDigits(user?.phone);
    if (!user || !mobile) throw new BadRequestException("The code is incorrect.");
    await this.otp.verify(mobile, "reset_password", code);
    const updated = await this.sql.exec(`UPDATE leads.lead_users SET password_hash = $2, token_version = token_version + 1 WHERE id = $1`, [user.id, await hash(newPassword, this.rounds)]);
    if (!updated) throw new ConflictException("Account not found");
    await this.forgetDevices(user.id);
    await this.audit.logQuietly({ id: user.id, role: user.roleCode, companyId: user.companyId }, "auth.password_reset", "user", user.id);
  }
}
