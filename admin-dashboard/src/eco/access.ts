import type { EcoRole, EcoUser } from "./api";
import { ALL_MODULES, hasModule, type Industry, type ModuleKey } from "../modules";

/** Who is using the Eco Sor screens: an Eco user, or a company Super Admin (acts as `admin`). */
export interface Viewer {
  role: EcoRole;
  permissions: string[];
  /** The modules the company may use: pages of the others are hidden (the server refuses them too). */
  modules: string[];
  /** What the company does: decides which home, menus and roles the dashboard shows. */
  industry: Industry;
  name: string;
  employeeId: string | null;
  distributorId: string | null;
  isConsoleAdmin: boolean;
}

const industryOf = (value: unknown): Industry => (value === "pharma" ? "pharma" : "marketing");

export const viewerFromEco = (u: EcoUser): Viewer => ({
  role: u.role,
  permissions: u.permissions,
  modules: u.modules ?? ALL_MODULES,
  industry: industryOf(u.industry ?? u.company?.industry),
  name: u.name,
  employeeId: u.employeeId,
  distributorId: u.distributorId,
  isConsoleAdmin: false,
});

export const SUPER_ADMIN_VIEWER = (name: string, modules?: string[], industry?: string): Viewer => ({
  role: "admin",
  permissions: ["*"],
  modules: modules ?? ALL_MODULES,
  industry: industryOf(industry),
  name,
  employeeId: null,
  distributorId: null,
  isConsoleAdmin: true,
});

/** The company has ANY ONE of these modules switched on. */
export const hasMod = (v: Viewer, ...modules: ModuleKey[]): boolean => hasModule(v.modules, ...modules);

/** The same rule as the server: admin holds everything; otherwise the permission must be granted. */
export const can = (v: Viewer, ...permissions: string[]): boolean => v.permissions.includes("*") || permissions.some((p) => v.permissions.includes(p));

export const ROLE_NAMES: Record<EcoRole, string> = {
  admin: "Admin",
  sales_manager: "Sales Manager",
  tele_sales: "Tele-Sales",
  field_sales: "Field Sales",
  support_manager: "Support Manager",
  field_support: "Field Support Engineer",
  hr: "HR",
  logistics: "Logistics",
  distributor: "Distributor",
  customer: "Customer",
  nsm: "National Sales Manager",
  zsm: "Zonal Sales Manager",
  rsm: "Regional Sales Manager",
  asm: "Area Sales Manager",
  mr: "Medical Representative",
};

/** True for a role the Super Admin added: its permissions decide what it opens, not its name. */
export const isCustomRole = (code: string): boolean => !(code in ROLE_NAMES);

/** Roles a Super Admin creates as employee accounts, per industry (distributors get a portal login from their record). */
export const EMPLOYEE_ROLES_BY_INDUSTRY: Record<Industry, EcoRole[]> = {
  marketing: ["admin", "sales_manager", "tele_sales", "field_sales", "support_manager", "field_support", "hr", "logistics"],
  pharma: ["admin", "nsm", "zsm", "rsm", "asm", "mr", "hr"],
};

/** Marketing roles; kept for screens that do not know the industry. */
export const EMPLOYEE_ROLES: EcoRole[] = EMPLOYEE_ROLES_BY_INDUSTRY.marketing;

export const PHARMA_FIELD_ROLES: EcoRole[] = ["nsm", "zsm", "rsm", "asm", "mr"];

/** Where each role lands after signing in. */
export function homeFor(role: EcoRole, industry: Industry = "marketing"): string {
  if (industry === "pharma" && (role === "admin" || PHARMA_FIELD_ROLES.includes(role))) return "/pharma";
  switch (role) {
    case "admin":
      return "/eco";
    case "sales_manager":
      return "/sales";
    case "tele_sales":
    case "field_sales":
      return "/sales/my-distributors";
    case "support_manager":
    case "field_support":
      return "/support";
    case "hr":
      return "/hr";
    case "logistics":
      return "/logistics";
    case "distributor":
      return "/portal";
    default:
      return "/";
  }
}
