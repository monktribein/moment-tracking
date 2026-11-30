/**
 * The paid modules the platform owner switches on or off per company (the same
 * list as the backend's company-modules.ts). A module that is off is refused by
 * the server for everyone in the company, the Super Admin too; the dashboard
 * also hides its pages. Dashboard, employees, reports, audit log and account
 * pages are always there.
 */
export type ModuleKey = "sales" | "orders" | "service" | "hr" | "field_tracking";

export const MODULES: { key: ModuleKey; label: string; description: string }[] = [
  { key: "sales", label: "Sales", description: "Distributors, field visits with GPS check-in, follow-ups, call log and team performance." },
  { key: "orders", label: "Orders & payments", description: "Purchase requests, payment verification, products and the distributor portal." },
  { key: "service", label: "Service", description: "Complaints, engineers' service visits, customers and the customer app." },
  { key: "hr", label: "HR", description: "Attendance, live route tracking, expenses, leave and holidays, payroll." },
  { key: "field_tracking", label: "Field tracking", description: "Leads, field staff, their attendance, live tracking and regions, and the field-agent app." },
];

export const ALL_MODULES: ModuleKey[] = MODULES.map((m) => m.key);

export const moduleLabel = (key: string): string => MODULES.find((m) => m.key === key)?.label ?? key;

/** True when the company has ANY ONE of `keys`. A profile from an older server (no list) has every module. */
export const hasModule = (modules: readonly string[] | null | undefined, ...keys: ModuleKey[]): boolean =>
  !modules || keys.some((k) => modules.includes(k));
