import { ForbiddenException } from "@nestjs/common";

/**
 * What a company does. The platform owner picks it once, when creating the company, and it
 * never changes: it decides which modules (and so which pages, API routes and roles) the
 * company can have. "marketing" is the original Eco Sor edition (distributors, purchase
 * requests, service); "pharma" is the pharmaceutical field-force edition (doctors, chemists,
 * stockists, DCR, tour plans). A company stored before industries existed is "marketing".
 */
export const INDUSTRIES = ["marketing", "pharma"] as const;
export type Industry = (typeof INDUSTRIES)[number];

export const INDUSTRY_NAMES: Record<Industry, string> = {
  marketing: "Marketing & distribution",
  pharma: "Pharmaceutical",
};

export const industryOf = (value: unknown): Industry => (value === "pharma" ? "pharma" : "marketing");

/**
 * The paid modules a company can have. The platform owner switches each one on
 * or off per company (companies.disabledModules); a module that is off is
 * refused on the server for everyone in that company, the Super Admin too.
 * Which modules exist for a company depends on its industry (INDUSTRY_MODULES).
 * Dashboard, employees, roles, reports, notifications and the audit log are
 * always on.
 */
export const COMPANY_MODULES = [
  "sales",
  "orders",
  "service",
  "hr",
  "field_tracking",
  // Pharma edition, one paid module each.
  "pharma_doctors",
  "pharma_trade",
  "pharma_products",
  "pharma_visits",
  "pharma_dcr",
  "pharma_tour_plans",
] as const;
export type CompanyModule = (typeof COMPANY_MODULES)[number];

export const COMPANY_MODULE_NAMES: Record<CompanyModule, string> = {
  sales: "Sales",
  orders: "Orders & payments",
  service: "Service",
  hr: "HR",
  field_tracking: "Field tracking",
  pharma_doctors: "Doctor CRM",
  pharma_trade: "Chemists & stockists",
  pharma_products: "Product master",
  pharma_visits: "Field visits (GPS)",
  pharma_dcr: "Daily Call Reports",
  pharma_tour_plans: "Monthly Tour Plans",
};

/** Every pharma module: the pharma home page and team list open with any one of them. */
export const PHARMA_MODULES: readonly CompanyModule[] = ["pharma_doctors", "pharma_trade", "pharma_products", "pharma_visits", "pharma_dcr", "pharma_tour_plans"];

/** The modules each industry can have. HR (attendance, route tracking, expenses, leave, payroll) is shared. */
export const INDUSTRY_MODULES: Record<Industry, readonly CompanyModule[]> = {
  marketing: ["sales", "orders", "service", "hr", "field_tracking"],
  pharma: [...PHARMA_MODULES, "hr"],
};

/**
 * A module that only works with others: it needs ANY ONE of the listed modules on. Visits and
 * tour plans are calls on doctors, chemists or stockists; a DCR is built from the day's visits.
 */
export const MODULE_REQUIRES: Partial<Record<CompanyModule, readonly CompanyModule[]>> = {
  pharma_visits: ["pharma_doctors", "pharma_trade"],
  pharma_tour_plans: ["pharma_doctors", "pharma_trade"],
  pharma_dcr: ["pharma_visits"],
};

/** Why this set of modules cannot be saved (a module without what it needs), or null. */
export function moduleDependencyProblem(enabled: readonly string[]): string | null {
  for (const [module, needs] of Object.entries(MODULE_REQUIRES) as [CompanyModule, readonly CompanyModule[]][]) {
    if (enabled.includes(module) && !needs.some((n) => enabled.includes(n)))
      return `${COMPANY_MODULE_NAMES[module]} needs ${needs.map((n) => COMPANY_MODULE_NAMES[n]).join(" or ")}`;
  }
  return null;
}

/** Before the pharma modules were split, one "pharma" module stood for all of them. */
const expandLegacy = (names: string[]): string[] => (names.includes("pharma") ? [...names, ...PHARMA_MODULES] : names);

/** The `code` of the 403 a request to a switched-off module gets. */
export const MODULE_DISABLED_CODE = "MODULE_DISABLED";

const isModule = (value: unknown): value is CompanyModule => COMPANY_MODULES.includes(value as CompanyModule);

/**
 * The modules a company has, from its stored `disabledModules` (null or missing = every
 * module of its industry) and its industry (missing = marketing).
 */
export function enabledModules(disabled: unknown, industry?: unknown): CompanyModule[] {
  const off = new Set(expandLegacy(Array.isArray(disabled) ? disabled.map(String) : []));
  return INDUSTRY_MODULES[industryOf(industry)].filter((m) => !off.has(m));
}

/**
 * What to store for a company of `industry` that should have exactly `enabled`. Unknown
 * names and modules of another industry are ignored.
 */
export function disabledModulesFor(enabled: readonly unknown[], industry?: unknown): CompanyModule[] {
  const on = new Set(expandLegacy(enabled.map(String)).filter(isModule));
  return INDUSTRY_MODULES[industryOf(industry)].filter((m) => !on.has(m));
}

export function moduleDisabledMessage(modules: readonly CompanyModule[]): string {
  const names = modules.map((m) => COMPANY_MODULE_NAMES[m] ?? m).join(" or ");
  return `The ${names} module is not enabled for your company. Contact the platform owner.`;
}

/** The 403 for a request to a module the caller's company does not have. */
export function moduleDisabled(...modules: CompanyModule[]): ForbiddenException {
  return new ForbiddenException({ message: moduleDisabledMessage(modules), code: MODULE_DISABLED_CODE });
}
