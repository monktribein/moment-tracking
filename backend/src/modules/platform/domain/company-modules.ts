import { ForbiddenException } from "@nestjs/common";

/**
 * The paid modules a company can have. The platform owner switches each one on
 * or off per company (companies.disabledModules); a module that is off is
 * refused on the server for everyone in that company, the Super Admin too.
 * Dashboard, employees, roles, reports, notifications and the audit log are
 * always on.
 */
export const COMPANY_MODULES = ["sales", "orders", "service", "hr", "field_tracking"] as const;
export type CompanyModule = (typeof COMPANY_MODULES)[number];

export const COMPANY_MODULE_NAMES: Record<CompanyModule, string> = {
  sales: "Sales",
  orders: "Orders & payments",
  service: "Service",
  hr: "HR",
  field_tracking: "Field tracking",
};

/** The `code` of the 403 a request to a switched-off module gets. */
export const MODULE_DISABLED_CODE = "MODULE_DISABLED";

const isModule = (value: unknown): value is CompanyModule => COMPANY_MODULES.includes(value as CompanyModule);

/** The modules a company has, from its stored `disabledModules` (null or missing = every module). */
export function enabledModules(disabled: unknown): CompanyModule[] {
  const off = new Set(Array.isArray(disabled) ? disabled.map(String) : []);
  return COMPANY_MODULES.filter((m) => !off.has(m));
}

/** What to store for a company that should have exactly `enabled` (unknown names are ignored). */
export function disabledModulesFor(enabled: readonly unknown[]): CompanyModule[] {
  const on = new Set(enabled.filter(isModule));
  return COMPANY_MODULES.filter((m) => !on.has(m));
}

export function moduleDisabledMessage(modules: readonly CompanyModule[]): string {
  const names = modules.map((m) => COMPANY_MODULE_NAMES[m] ?? m).join(" or ");
  return `The ${names} module is not enabled for your company. Contact the platform owner.`;
}

/** The 403 for a request to a module the caller's company does not have. */
export function moduleDisabled(...modules: CompanyModule[]): ForbiddenException {
  return new ForbiddenException({ message: moduleDisabledMessage(modules), code: MODULE_DISABLED_CODE });
}
