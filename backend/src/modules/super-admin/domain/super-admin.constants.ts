export const ADMIN_USER_MODEL = "AdminUser";
export const ADMIN_USER_COLLECTION = "admin_users";

/**
 * The platform owner (the higher authority) creates companies and each
 * company's Super Admin accounts. It sees no company's staff, leads or tracking.
 */
export const PLATFORM_OWNER_ROLE = "platform_owner";
/** Runs one company: manages that company's staff, leads, attendance and tracking only. */
export const SUPER_ADMIN_ROLE = "super_admin";
export const ADMIN_ROLES = [PLATFORM_OWNER_ROLE, SUPER_ADMIN_ROLE] as const;
export const ADMIN_STATUSES = ["active", "suspended"] as const;

/** Admin tokens carry this scope; field-agent tokens carry "lead" and are refused here. */
export const ADMIN_TOKEN_SCOPE = "admin";

export interface AdminTokenPayload {
  sub: string;
  scope: typeof ADMIN_TOKEN_SCOPE;
  role: string;
  /** tokenVersion: bumping it (password change, suspension) signs out every existing session. */
  tv: number;
  /** The company this session works in (a Super Admin with more than one company). Missing = their home company. */
  cid?: string;
}

type AdminCompanies = { companyId?: string | null; extraCompanyIds?: string[] | null };

/** Every company a Super Admin may run: their home company first, then the ones added later. */
export function adminCompanyIds(admin: AdminCompanies): string[] {
  const ids = [admin.companyId, ...(admin.extraCompanyIds ?? [])].filter((id): id is string => Boolean(id));
  return [...new Set(ids)];
}

/**
 * The company a session works in: the token's `cid` when the admin still has that company,
 * their home company when the token names none, and null when the token names one they lost.
 */
export function activeAdminCompanyId(admin: AdminCompanies, cid: string | undefined): string | null {
  const ids = adminCompanyIds(admin);
  if (!cid) return ids[0] ?? null;
  return ids.includes(cid) ? cid : null;
}

/** One of the companies a Super Admin can switch to. */
export interface AdminCompanyChoice {
  id: string;
  name: string;
  status: string;
  industry: "marketing" | "pharma";
  logo: string;
}

export interface AdminCompanyView {
  id: string;
  name: string;
  status: string;
  /** The modules the company may use; the platform owner switches the rest off. */
  modules: string[];
  /** "marketing" or "pharma": decides which pages the dashboard shows. */
  industry: "marketing" | "pharma";
  /** The company logo as a data: URL, or "" for none. */
  logo: string;
}

export interface AdminProfile {
  id: string;
  name: string;
  email: string;
  role: string;
  status: string;
  /** The company this session works in; null for the platform owner. */
  companyId: string | null;
  company: AdminCompanyView | null;
  /** Every company this Super Admin may switch to (one entry for most); [] for the platform owner. */
  companies: AdminCompanyChoice[];
  lastLoginAt: Date | null;
  createdAt?: Date;
}
