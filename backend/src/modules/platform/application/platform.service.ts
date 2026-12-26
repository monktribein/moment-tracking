import {
  BadRequestException,
  ConflictException,
  Injectable,
  NotFoundException,
} from "@nestjs/common";
import { InjectModel } from "../../../database/orm-nest";
import { Types, type Model } from "../../../database/orm";
import { SqlService } from "../../../database/sql/sql.service";
import { hashPassword } from "../../../common/auth/password";
import { generateTemporaryPassword } from "../../../common/auth/temporary-password";
import { escapeRegex } from "../../../common/utils/escape-regex";
import {
  LEAD_CONNECTION,
  LEAD_USER_MODEL,
} from "../../lead-collection/domain/lead-collection.constants";
import { ADMIN_USER_MODEL, SUPER_ADMIN_ROLE, adminCompanyIds } from "../../super-admin/domain/super-admin.constants";
import { COMPANY_MODEL } from "../domain/platform.constants";
import { slugFromName, slugProblem } from "../domain/company-slug";
import { domainProblem, normalizeDomain } from "../domain/company-domain";
import { COMPANY_MODULE_NAMES, INDUSTRY_MODULES, disabledModulesFor, enabledModules, industryOf, moduleDependencyProblem, type CompanyModule, type Industry } from "../domain/company-modules";
import type {
  CompanyQueryDto,
  CreateCompanyAdminDto,
  CreateCompanyDto,
  ResetCompanyAdminPasswordDto,
  UpdateCompanyAdminDto,
  UpdateCompanyDto,
} from "../presentation/dtos/platform.dto";

export interface PlatformActor {
  id: string;
  name: string;
}

export interface CompanyCounts {
  superAdmins: number;
  staff: number;
  activeStaff: number;
  leads: number;
}

export interface CompanyView {
  id: string;
  name: string;
  status: string;
  contactPerson: string;
  contactEmail: string;
  contactPhone: string;
  notes: string;
  /** The modules this company may use; the rest are switched off for everyone in it. */
  modules: CompanyModule[];
  /** What the company does; fixed at creation. Decides which modules and roles exist. */
  industry: Industry;
  /** The logo as a data: URL, or "" for none. */
  logo: string;
  /** The web name: the company's own sign-in page is the dashboard address + /<slug>. "" = none yet. */
  slug: string;
  /** The company's own domain (e.g. indopride.com), or "" for none. */
  customDomain: string;
  createdByAdminName: string;
  createdAt?: Date;
  updatedAt?: Date;
  counts: CompanyCounts;
}

/** Numbers over every company of the platform. */
export interface PlatformTotals {
  companies: number;
  active: number;
  staff: number;
  leads: number;
}

export interface CompanyAdminView {
  id: string;
  name: string;
  email: string;
  role: string;
  status: string;
  /** Their home company (the one they were created for). */
  companyId: string;
  /** Every company they run: the home company first, then the ones the platform owner added. */
  companyIds: string[];
  lastLoginAt: Date | null;
  createdAt?: Date;
}

/** A Super Admin as the "existing Super Admin" picker shows them, with the names of their companies. */
export interface SuperAdminChoice extends CompanyAdminView {
  companies: { id: string; name: string }[];
}

/**
 * The platform owner's work: companies and each company's Super Admin
 * accounts. It never returns a company's staff, leads or tracking, only counts.
 */
@Injectable()
export class PlatformService {
  constructor(
    @InjectModel(COMPANY_MODEL, LEAD_CONNECTION)
    private readonly companies: Model<any>,
    @InjectModel(ADMIN_USER_MODEL, LEAD_CONNECTION)
    private readonly admins: Model<any>,
    @InjectModel(LEAD_USER_MODEL, LEAD_CONNECTION)
    private readonly staff: Model<any>,
    private readonly sql: SqlService,
  ) {}

  private static email(value: unknown): string {
    return String(value ?? "").trim().toLowerCase();
  }

  private objectId(id: string, what: string): Types.ObjectId {
    if (!Types.ObjectId.isValid(id)) throw new NotFoundException(`${what} not found`);
    return new Types.ObjectId(id);
  }

  /** The counts of any number of companies in one query. */
  private async counts(companyIds: string[]): Promise<Map<string, CompanyCounts>> {
    const rows = await this.sql.all<CompanyCounts & { id: string }>(
      `SELECT c.id, coalesce(a.n, 0) AS super_admins, coalesce(s.n, 0) AS staff, coalesce(s.active, 0) AS active_staff, coalesce(l.n, 0) AS leads
         FROM unnest($1::text[]) AS c(id)
         LEFT JOIN (SELECT m.id, count(*)::int AS n FROM unnest($1::text[]) AS m(id)
                      JOIN leads.admin_users u ON u.role = $2 AND (u.company_id = m.id OR m.id = ANY(u.extra_company_ids)) GROUP BY m.id) a ON a.id = c.id
         LEFT JOIN (SELECT company_id, count(*)::int AS n, count(*) FILTER (WHERE status = 'active')::int AS active
                      FROM leads.lead_users WHERE company_id = ANY($1::text[]) GROUP BY company_id) s ON s.company_id = c.id
         LEFT JOIN (SELECT company_id, count(*)::int AS n FROM leads.leads WHERE company_id = ANY($1::text[]) GROUP BY company_id) l ON l.company_id = c.id`,
      [companyIds, SUPER_ADMIN_ROLE],
    );
    return new Map(rows.map(({ id, ...counts }) => [id, counts]));
  }

  private async companyViews(rows: any[]): Promise<CompanyView[]> {
    if (!rows.length) return [];
    const counts = await this.counts(rows.map((row) => String(row._id)));
    return rows.map((row) => this.companyView(row, counts.get(String(row._id))!));
  }

  private companyView(row: any, counts: CompanyCounts): CompanyView {
    const id = String(row._id);
    return {
      id,
      name: row.name,
      status: row.status,
      contactPerson: row.contactPerson ?? "",
      contactEmail: row.contactEmail ?? "",
      contactPhone: row.contactPhone ?? "",
      notes: row.notes ?? "",
      modules: enabledModules(row.disabledModules, row.industry),
      industry: industryOf(row.industry),
      logo: row.logo ?? "",
      slug: row.slug ?? "",
      customDomain: row.customDomain ?? "",
      createdByAdminName: row.createdByAdminName ?? "",
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      counts,
    };
  }

  private adminView(row: any): CompanyAdminView {
    return {
      id: String(row._id),
      name: row.name,
      email: row.email,
      role: row.role,
      status: row.status,
      companyId: String(row.companyId ?? ""),
      companyIds: adminCompanyIds(row),
      lastLoginAt: row.lastLoginAt ?? null,
      createdAt: row.createdAt,
    };
  }

  private async companyRow(id: string): Promise<any> {
    const row = await this.companies.findById(this.objectId(id, "Company")).lean<any>();
    if (!row) throw new NotFoundException("Company not found");
    return row;
  }

  /** A Super Admin account (never the platform owner's own). */
  private async adminRow(id: string): Promise<any> {
    const row = await this.admins
      .findOne({ _id: this.objectId(id, "Super Admin"), role: SUPER_ADMIN_ROLE })
      .lean<any>();
    if (!row) throw new NotFoundException("Super Admin not found");
    return row;
  }

  private async assertNameFree(name: string, exceptId?: Types.ObjectId): Promise<void> {
    const filter: Record<string, unknown> = { name: new RegExp(`^${escapeRegex(name.trim())}$`, "i") };
    if (exceptId) filter._id = { $ne: exceptId };
    if (await this.companies.exists(filter))
      throw new ConflictException("A company with this name already exists");
  }

  /** A usable web name: checked when the platform owner typed it, made free with -2, -3 ... when generated. */
  private async pickSlug(wanted: string | undefined, name: string, exceptId?: Types.ObjectId): Promise<string> {
    const taken = async (slug: string) => {
      const filter: Record<string, unknown> = { slug };
      if (exceptId) filter._id = { $ne: exceptId };
      return Boolean(await this.companies.exists(filter));
    };
    if (wanted !== undefined) {
      const problem = slugProblem(wanted);
      if (problem) throw new BadRequestException(problem);
      if (await taken(wanted)) throw new ConflictException("Another company already uses this web name");
      return wanted;
    }
    const base = slugFromName(name);
    for (let n = 1; n < 1000; n++) {
      const slug = n === 1 ? base : `${base.slice(0, 55)}-${n}`;
      if (!(await taken(slug))) return slug;
    }
    throw new ConflictException("Could not make a free web name; type one");
  }

  /** A company's own domain, normalized ("" clears it); refused when another company has it. */
  private async pickDomain(value: string, exceptId?: Types.ObjectId): Promise<string> {
    const domain = normalizeDomain(value);
    if (!domain) return "";
    const problem = domainProblem(domain);
    if (problem) throw new BadRequestException(problem);
    const filter: Record<string, unknown> = { customDomain: domain };
    if (exceptId) filter._id = { $ne: exceptId };
    if (await this.companies.exists(filter)) throw new ConflictException("Another company already uses this domain");
    return domain;
  }

  private async assertEmailFree(email: string, exceptId?: Types.ObjectId): Promise<void> {
    const filter: Record<string, unknown> = { email };
    if (exceptId) filter._id = { $ne: exceptId };
    if (await this.admins.exists(filter))
      throw new ConflictException("An admin account with this email already exists");
  }

  /** A 400 when `modules` names one the company's industry does not have (e.g. Sales for a pharma company). */
  private static assertModulesFit(modules: readonly string[] | undefined, industry: Industry): void {
    const foreign = (modules ?? []).filter((m) => !INDUSTRY_MODULES[industry].includes(m as CompanyModule));
    if (foreign.length)
      throw new BadRequestException(
        `${foreign.map((m) => COMPANY_MODULE_NAMES[m as CompanyModule] ?? m).join(", ")} ${foreign.length > 1 ? "are" : "is"} not available for a ${industry} company`,
      );
    // A module that needs another (a DCR needs visits, visits need doctors or chemists).
    const problem = modules ? moduleDependencyProblem(modules) : null;
    if (problem) throw new BadRequestException(problem);
  }

  /** The filter for every Super Admin who runs a company: it is their home company or one added later. */
  private static adminsOf(companyId: string): Record<string, unknown> {
    return { role: SUPER_ADMIN_ROLE, $or: [{ companyId }, { extraCompanyIds: companyId }] };
  }

  /** Signs out every Super Admin and staff member of a company (their tokenVersion + 1). */
  private async signOutCompany(companyId: string): Promise<void> {
    await Promise.all([
      this.admins.updateMany({ companyId }, { $inc: { tokenVersion: 1 } }),
      this.admins.updateMany({ extraCompanyIds: companyId }, { $inc: { tokenVersion: 1 } }),
      this.staff.updateMany({ companyId }, { $inc: { tokenVersion: 1 } }),
    ]);
  }

  // ── Companies ─────────────────────────────────────────────────────────────

  /** Newest first: every company, or one page when the query asks for one. `total` counts all that match. */
  async listCompanies(query: CompanyQueryDto): Promise<{ items: CompanyView[]; total: number; totals?: PlatformTotals }> {
    const filter: Record<string, unknown> = {};
    if (query.status) filter.status = query.status;
    if (query.industry === "pharma") filter.industry = "pharma";
    else if (query.industry === "marketing") filter.industry = { $ne: "pharma" };
    if (query.search?.trim()) {
      const term = new RegExp(escapeRegex(query.search.trim()), "i");
      filter.$or = [{ name: term }, { contactPerson: term }, { contactEmail: term }, { contactPhone: term }];
    }
    const found = this.companies.find(filter).sort({ createdAt: -1, _id: -1 });
    if (!query.page && !query.limit) {
      const items = await this.companyViews(await found.lean<any[]>());
      return { items, total: items.length };
    }
    const limit = query.limit ?? 20;
    const [rows, total, totals] = await Promise.all([
      found
        .skip(((query.page ?? 1) - 1) * limit)
        .limit(limit)
        .lean<any[]>(),
      this.companies.countDocuments(filter),
      this.totals(),
    ]);
    return { items: await this.companyViews(rows), total, totals };
  }

  /** Every company together, whatever the search: a page alone cannot tell. */
  private async totals(): Promise<PlatformTotals> {
    const [row] = await this.sql.all<PlatformTotals>(
      `SELECT count(*)::int AS companies, count(*) FILTER (WHERE status = 'active')::int AS active,
              (SELECT count(*)::int FROM leads.lead_users WHERE company_id IN (SELECT id FROM leads.companies)) AS staff,
              (SELECT count(*)::int FROM leads.leads WHERE company_id IN (SELECT id FROM leads.companies)) AS leads
         FROM leads.companies`,
    );
    return row;
  }

  async getCompany(id: string): Promise<CompanyView & { admins: CompanyAdminView[] }> {
    let row = await this.companyRow(id);
    // A company from before web names existed gets one the first time it is opened.
    if (!row.slug) {
      const slug = await this.pickSlug(undefined, row.name, row._id);
      row = (await this.companies.findOneAndUpdate({ _id: row._id }, { $set: { slug } }, { new: true }).lean<any>()) ?? row;
    }
    const admins = await this.admins
      .find(PlatformService.adminsOf(String(row._id)))
      .sort({ createdAt: 1 })
      .lean<any[]>();
    return { ...(await this.companyViews([row]))[0], admins: admins.map((a) => this.adminView(a)) };
  }

  /** Creates a company and its first Super Admin. A generated password is returned once. */
  async createCompany(
    dto: CreateCompanyDto,
    actor: PlatformActor,
  ): Promise<{ company: CompanyView; admin: CompanyAdminView; temporaryPassword?: string }> {
    const existingAdmin = dto.existingAdminId ? await this.adminRow(dto.existingAdminId) : null;
    const adminEmail = PlatformService.email(dto.adminEmail);
    const industry = industryOf(dto.industry);
    PlatformService.assertModulesFit(dto.modules, industry);
    await this.assertNameFree(dto.name);
    if (!existingAdmin) await this.assertEmailFree(adminEmail);
    const slug = await this.pickSlug(dto.slug || undefined, dto.name);
    const customDomain = dto.customDomain ? await this.pickDomain(dto.customDomain) : "";

    const temporaryPassword = existingAdmin || dto.adminPassword ? undefined : generateTemporaryPassword();
    const passwordHash = existingAdmin ? "" : await hashPassword(dto.adminPassword ?? temporaryPassword!);

    const company = await this.companies.create({
      name: dto.name.trim(),
      status: "active",
      contactPerson: dto.contactPerson ?? "",
      contactEmail: dto.contactEmail ?? "",
      contactPhone: dto.contactPhone ?? "",
      notes: dto.notes ?? "",
      disabledModules: dto.modules ? disabledModulesFor(dto.modules, industry) : [],
      industry,
      logo: dto.logo ?? "",
      slug,
      customDomain,
      createdByAdminId: actor.id,
      createdByAdminName: actor.name,
    });
    if (existingAdmin) {
      // The Super Admin keeps their sign-in and gets this company in their company switcher.
      const admin = await this.admins
        .findOneAndUpdate({ _id: existingAdmin._id, role: SUPER_ADMIN_ROLE }, { $addToSet: { extraCompanyIds: String(company._id) } }, { new: true })
        .lean<any>();
      if (!admin) {
        await this.companies.deleteOne({ _id: company._id }).catch(() => undefined);
        throw new NotFoundException("Super Admin not found");
      }
      return { company: (await this.companyViews([company.toObject ? company.toObject() : company]))[0], admin: this.adminView(admin) };
    }

    let admin: any;
    try {
      admin = await this.admins.create({
        name: String(dto.adminName ?? "").trim(),
        email: adminEmail,
        passwordHash,
        role: SUPER_ADMIN_ROLE,
        status: "active",
        companyId: String(company._id),
      });
    } catch (error) {
      // No company without a Super Admin: undo, then report.
      await this.companies.deleteOne({ _id: company._id }).catch(() => undefined);
      if ((error as { code?: number })?.code === 11000)
        throw new ConflictException("An admin account with this email already exists");
      throw error;
    }

    return {
      company: (await this.companyViews([company.toObject ? company.toObject() : company]))[0],
      admin: this.adminView(admin.toObject ? admin.toObject() : admin),
      ...(temporaryPassword ? { temporaryPassword } : {}),
    };
  }

  /**
   * Renames or edits a company; suspending it signs out its Super Admins and staff at once.
   * `modules` is the full list the company may use: a module left out is refused from the
   * next request on, for its Super Admins and staff alike. Nothing is deleted, so switching
   * it back on brings everything back.
   */
  async updateCompany(id: string, dto: UpdateCompanyDto): Promise<CompanyView> {
    const existing = await this.companyRow(id);
    const set: Record<string, unknown> = {};
    if (dto.name !== undefined) {
      if (dto.name.trim().toLowerCase() !== String(existing.name).trim().toLowerCase())
        await this.assertNameFree(dto.name, existing._id);
      set.name = dto.name.trim();
    }
    for (const key of ["contactPerson", "contactEmail", "contactPhone", "notes"] as const)
      if (dto[key] !== undefined) set[key] = dto[key];
    if (dto.status !== undefined) set.status = dto.status;
    if (dto.modules !== undefined) {
      const industry = industryOf(existing.industry);
      PlatformService.assertModulesFit(dto.modules, industry);
      set.disabledModules = disabledModulesFor(dto.modules, industry);
    }
    if (dto.logo !== undefined) set.logo = dto.logo;
    if (dto.slug !== undefined && dto.slug !== (existing.slug ?? "")) set.slug = await this.pickSlug(dto.slug, existing.name, existing._id);
    if (dto.customDomain !== undefined && normalizeDomain(dto.customDomain) !== (existing.customDomain ?? ""))
      set.customDomain = await this.pickDomain(dto.customDomain, existing._id);
    if (!Object.keys(set).length) throw new BadRequestException("Nothing to update");

    const row = await this.companies
      .findOneAndUpdate({ _id: existing._id }, { $set: set }, { new: true })
      .lean<any>();
    if (!row) throw new NotFoundException("Company not found");
    if (dto.status === "suspended" && existing.status !== "suspended")
      await this.signOutCompany(String(row._id));
    return (await this.companyViews([row]))[0];
  }

  // ── A company's Super Admins ─────────────────────────────────────────────

  /** Every Super Admin, with their companies' names: for "give this company to an existing Super Admin". */
  async listSuperAdmins(): Promise<SuperAdminChoice[]> {
    const [rows, companies] = await Promise.all([
      this.admins.find({ role: SUPER_ADMIN_ROLE }).sort({ name: 1 }).lean<any[]>(),
      this.companies.find({}).select("name").lean<any[]>(),
    ]);
    const names = new Map(companies.map((c) => [String(c._id), String(c.name)]));
    return rows.map((row) => {
      const view = this.adminView(row);
      return { ...view, companies: view.companyIds.filter((id) => names.has(id)).map((id) => ({ id, name: names.get(id)! })) };
    });
  }

  /** Gives an existing Super Admin (of another company) this company too; they switch to it from their dashboard. */
  async linkAdmin(companyId: string, adminId: string): Promise<CompanyAdminView> {
    const company = await this.companyRow(companyId);
    const existing = await this.adminRow(adminId);
    if (adminCompanyIds(existing).includes(String(company._id)))
      throw new ConflictException("This Super Admin already runs this company");
    const row = await this.admins
      .findOneAndUpdate({ _id: existing._id, role: SUPER_ADMIN_ROLE }, { $addToSet: { extraCompanyIds: String(company._id) } }, { new: true })
      .lean<any>();
    if (!row) throw new NotFoundException("Super Admin not found");
    return this.adminView(row);
  }

  /**
   * Takes a company added later away from a Super Admin (never their home company). Their
   * sessions end, so no open dashboard keeps working in it.
   */
  async unlinkAdmin(companyId: string, adminId: string): Promise<CompanyAdminView> {
    const existing = await this.adminRow(adminId);
    if (String(existing.companyId ?? "") === companyId)
      throw new BadRequestException("This is the Super Admin's own company. Suspend the account instead.");
    if (!(existing.extraCompanyIds ?? []).includes(companyId))
      throw new NotFoundException("This Super Admin does not run this company");
    const row = await this.admins
      .findOneAndUpdate(
        { _id: existing._id, role: SUPER_ADMIN_ROLE },
        { $pull: { extraCompanyIds: companyId }, $inc: { tokenVersion: 1 } },
        { new: true },
      )
      .lean<any>();
    if (!row) throw new NotFoundException("Super Admin not found");
    return this.adminView(row);
  }

  async addAdmin(
    companyId: string,
    dto: CreateCompanyAdminDto,
  ): Promise<{ admin: CompanyAdminView; temporaryPassword?: string }> {
    const company = await this.companyRow(companyId);
    const email = PlatformService.email(dto.email);
    await this.assertEmailFree(email);
    const temporaryPassword = dto.password ? undefined : generateTemporaryPassword();
    let admin: any;
    try {
      admin = await this.admins.create({
        name: dto.name.trim(),
        email,
        passwordHash: await hashPassword(dto.password ?? temporaryPassword!),
        role: SUPER_ADMIN_ROLE,
        status: "active",
        companyId: String(company._id),
      });
    } catch (error) {
      if ((error as { code?: number })?.code === 11000)
        throw new ConflictException("An admin account with this email already exists");
      throw error;
    }
    return {
      admin: this.adminView(admin.toObject ? admin.toObject() : admin),
      ...(temporaryPassword ? { temporaryPassword } : {}),
    };
  }

  async updateAdmin(adminId: string, dto: UpdateCompanyAdminDto): Promise<CompanyAdminView> {
    const existing = await this.adminRow(adminId);
    const set: Record<string, unknown> = {};
    const inc: Record<string, number> = {};
    if (dto.name !== undefined) set.name = dto.name.trim();
    if (dto.email !== undefined) {
      const email = PlatformService.email(dto.email);
      if (email !== existing.email) {
        await this.assertEmailFree(email, existing._id);
        set.email = email;
      }
    }
    if (dto.status !== undefined) {
      set.status = dto.status;
      if (dto.status === "suspended") inc.tokenVersion = 1;
    }
    if (!Object.keys(set).length) return this.adminView(existing);

    const row = await this.admins
      .findOneAndUpdate(
        { _id: existing._id, role: SUPER_ADMIN_ROLE },
        Object.keys(inc).length ? { $set: set, $inc: inc } : { $set: set },
        { new: true },
      )
      .lean<any>();
    if (!row) throw new NotFoundException("Super Admin not found");
    return this.adminView(row);
  }

  /** New password for a Super Admin; signs out their sessions. A generated password is returned once. */
  async resetAdminPassword(
    adminId: string,
    dto: ResetCompanyAdminPasswordDto,
  ): Promise<{ id: string; temporaryPassword?: string }> {
    const existing = await this.adminRow(adminId);
    const temporaryPassword = dto.password ? undefined : generateTemporaryPassword();
    await this.admins.updateOne(
      { _id: existing._id, role: SUPER_ADMIN_ROLE },
      {
        $set: { passwordHash: await hashPassword(dto.password ?? temporaryPassword!) },
        $inc: { tokenVersion: 1 },
      },
    );
    return { id: String(existing._id), ...(temporaryPassword ? { temporaryPassword } : {}) };
  }
}
