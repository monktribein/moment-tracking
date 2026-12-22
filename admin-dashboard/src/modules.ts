/**
 * The paid modules the platform owner switches on or off per company (the same
 * list as the backend's company-modules.ts). A module that is off is refused by
 * the server for everyone in the company, the Super Admin too; the dashboard
 * also hides its pages. Dashboard, employees, reports, audit log and account
 * pages are always there.
 *
 * Which modules a company can have depends on its industry, chosen once when the
 * platform owner creates it: a pharma company never has Sales or Service, and a
 * marketing company never has the pharma field force.
 */
export type ModuleKey =
  | "sales"
  | "orders"
  | "service"
  | "hr"
  | "field_tracking"
  // Pharma edition
  | "pharma_doctors"
  | "pharma_trade"
  | "pharma_products"
  | "pharma_visits"
  | "pharma_dcr"
  | "pharma_tour_plans";

/** Every pharma module: the pharma home page opens with any one of them. */
export const PHARMA_MODULES: ModuleKey[] = ["pharma_doctors", "pharma_trade", "pharma_products", "pharma_visits", "pharma_dcr", "pharma_tour_plans"];
export type Industry = "marketing" | "pharma";

export const INDUSTRIES: { key: Industry; label: string; description: string }[] = [
  { key: "marketing", label: "Marketing & distribution", description: "Distributors, sales visits, purchase requests and payments, service complaints and field tracking." },
  { key: "pharma", label: "Pharmaceutical", description: "Medical representatives and their managers: doctors, chemists, stockists, GPS visits, Daily Call Reports and tour plans." },
];

export const industryLabel = (key: string | null | undefined): string => INDUSTRIES.find((i) => i.key === key)?.label ?? INDUSTRIES[0].label;

export const MODULES: { key: ModuleKey; label: string; description: string; industries: Industry[]; /** Needs ANY ONE of these on (the server checks it too). */ requires?: ModuleKey[] }[] = [
  { key: "sales", label: "Sales", description: "Distributors, field visits with GPS check-in, follow-ups, call log and team performance.", industries: ["marketing"] },
  { key: "orders", label: "Orders & payments", description: "Purchase requests, payment verification, products and the distributor portal.", industries: ["marketing"] },
  { key: "service", label: "Service", description: "Complaints, engineers' service visits, customers and the customer app.", industries: ["marketing"] },
  { key: "pharma_doctors", label: "Doctor CRM", description: "Doctors as professional contacts: specialization, clinic, class, planned visits per month.", industries: ["pharma"] },
  { key: "pharma_trade", label: "Chemists & stockists", description: "Medical stores, and the stockists and distributors that supply them.", industries: ["pharma"] },
  { key: "pharma_products", label: "Product master", description: "Brands with composition, strength, dosage form, pack, MRP and PTR.", industries: ["pharma"] },
  { key: "pharma_visits", label: "Field visits (GPS)", description: "MRs record each call on the spot with GPS: products detailed, samples, joint working. Needs Doctor CRM or Chemists & stockists.", industries: ["pharma"], requires: ["pharma_doctors", "pharma_trade"] },
  { key: "pharma_dcr", label: "Daily Call Reports", description: "The day's report built from the visits, approved by the manager. Needs Field visits.", industries: ["pharma"], requires: ["pharma_visits"] },
  { key: "pharma_tour_plans", label: "Monthly Tour Plans", description: "Each MR plans the month, the manager approves it, then plan is compared with actual visits. Needs Doctor CRM or Chemists & stockists.", industries: ["pharma"], requires: ["pharma_doctors", "pharma_trade"] },
  { key: "hr", label: "HR", description: "Attendance, live route tracking, expenses, leave and holidays, payroll.", industries: ["marketing", "pharma"] },
  { key: "field_tracking", label: "Field tracking", description: "Leads, field staff, their attendance, live tracking and regions, and the field-agent app.", industries: ["marketing"] },
];

/** The modules a company of `industry` can have, in display order. */
export const modulesFor = (industry: Industry | string | null | undefined) => MODULES.filter((m) => m.industries.includes(industry === "pharma" ? "pharma" : "marketing"));

export const ALL_MODULES: ModuleKey[] = modulesFor("marketing").map((m) => m.key);

/**
 * The module list after ticking or unticking `key`, keeping dependencies valid: ticking a module
 * also ticks the first of what it needs when none is on; unticking one also unticks the modules
 * that would be left without what they need (e.g. Visits off takes Daily Call Reports with it).
 */
export function toggleModules(current: readonly ModuleKey[], key: ModuleKey, on: boolean, industry: Industry | string | undefined): ModuleKey[] {
  const allowed = modulesFor(industry).map((m) => m.key);
  const next = new Set<ModuleKey>(current.filter((m) => m !== key));
  // Modules being switched on now: what they need is switched on with them (DCR -> Visits -> Doctor CRM).
  const adding = new Set<ModuleKey>(on ? [key] : []);
  if (on) next.add(key);
  for (let changed = true; changed; ) {
    changed = false;
    for (const m of MODULES) {
      if (!m.requires || !next.has(m.key) || m.requires.some((r) => next.has(r))) continue;
      if (adding.has(m.key)) {
        next.add(m.requires[0]);
        adding.add(m.requires[0]);
      } else next.delete(m.key);
      changed = true;
    }
  }
  return allowed.filter((m) => next.has(m));
}

export const moduleLabel =(key: string): string => MODULES.find((m) => m.key === key)?.label ?? key;

/** True when the company has ANY ONE of `keys`. A profile from an older server (no list) has every module. */
export const hasModule = (modules: readonly string[] | null | undefined, ...keys: ModuleKey[]): boolean =>
  !modules || keys.some((k) => modules.includes(k));
