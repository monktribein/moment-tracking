import type { ModuleKey } from "../modules";

/** Permissions grouped the way the Super Admin thinks of them: one block per module. */
export interface AccessGroup {
  key: string;
  label: string;
  hint: string;
  /** Shown when the company has ANY ONE of these on; left out = always. */
  modules?: ModuleKey[];
  codes: string[];
}

const GROUPS: AccessGroup[] = [
  { key: "basic", label: "Basic", hint: "What every employee needs", codes: ["dashboard.view", "notifications.view", "attendance.own", "expenses.submit", "leaves.apply"] },
  { key: "leads", label: "Leads & targets", hint: "Sales leads, monthly targets", modules: ["sales"], codes: ["leads.view", "leads.create", "leads.assign", "targets.view", "targets.manage"] },
  { key: "distributors", label: "Distributors", hint: "The distributor master", modules: ["sales", "orders"], codes: ["distributors.view", "distributors.manage", "distributors.import"] },
  { key: "visits", label: "Visits & calls", hint: "Field visits, follow-ups, call log", modules: ["sales"], codes: ["visits.view", "visits.assign", "visits.checkin", "visits.report", "followups.manage", "calls.log"] },
  { key: "orders", label: "Orders & payments", hint: "Purchase requests, payments, products", modules: ["orders"], codes: ["purchases.view", "purchases.create", "purchases.review", "purchases.approve", "purchases.process", "payments.verify", "products.view", "products.manage"] },
  { key: "logistics", label: "Logistics", hint: "Dispatch and delivery", modules: ["orders"], codes: ["logistics.view", "logistics.manage"] },
  { key: "service", label: "Service", hint: "Complaints and customers", modules: ["service"], codes: ["complaints.view", "complaints.raise", "complaints.assign", "complaints.service", "complaints.close", "customers.manage"] },
  { key: "pharma_doctors", label: "Doctor CRM", hint: "Doctors", modules: ["pharma_doctors"], codes: ["doctors.view", "doctors.manage"] },
  { key: "pharma_trade", label: "Chemists & stockists", hint: "Medical stores and their suppliers", modules: ["pharma_trade"], codes: ["chemists.view", "chemists.manage", "stockists.view", "stockists.manage"] },
  { key: "pharma_products", label: "Product master", hint: "Pharmaceutical products", modules: ["pharma_products"], codes: ["products.view", "pharma_products.manage"] },
  { key: "pharma_visits", label: "Field visits (GPS)", hint: "Doctor, chemist and stockist calls", modules: ["pharma_visits"], codes: ["pharma_visits.view", "pharma_visits.record"] },
  { key: "pharma_dcr", label: "Daily Call Reports", hint: "DCR", modules: ["pharma_dcr"], codes: ["dcr.submit", "dcr.approve"] },
  { key: "pharma_tour_plans", label: "Tour plans", hint: "Monthly plans", modules: ["pharma_tour_plans"], codes: ["tour_plans.submit", "tour_plans.approve"] },
  { key: "employees", label: "Employees", hint: "Everyone's records, salary included", codes: ["employees.manage"] },
  { key: "attendance", label: "Attendance & tracking", hint: "Of the people reporting to them", modules: ["hr"], codes: ["attendance.view", "attendance.correct"] },
  { key: "hr", label: "Expenses, leave & payroll", hint: "Approvals: own team. Payroll: everyone", modules: ["hr"], codes: ["expenses.approve", "leaves.approve", "holidays.manage", "payroll.manage", "settings.manage"] },
  { key: "reports", label: "Reports", hint: "Only for the modules ticked here", codes: ["reports.view", "reports.export"] },
];

/** Ticking these does nothing for a custom role: the server keeps them for the Super Admin, customers or built-in engineers. */
const NOT_FOR_CUSTOM = ["users.manage", "roles.manage", "audit.view", "purchases.approve", "complaints.service", "complaints.create", "customers.self"];

/** What a custom role can take over from another role. */
export const forCustomRole = (codes: readonly string[]): string[] => codes.filter((c) => !NOT_FOR_CUSTOM.includes(c));

/** A permission that is no use without another one (its page would not open). */
const NEEDS: Record<string, string> = {
  "leads.create": "leads.view",
  "leads.assign": "leads.view",
  "targets.manage": "targets.view",
  "distributors.manage": "distributors.view",
  "distributors.import": "distributors.view",
  "visits.assign": "visits.view",
  "visits.checkin": "visits.view",
  "visits.report": "visits.view",
  "purchases.create": "purchases.view",
  "purchases.review": "purchases.view",
  "purchases.approve": "purchases.view",
  "purchases.process": "purchases.view",
  "payments.verify": "purchases.view",
  "products.manage": "products.view",
  "logistics.manage": "logistics.view",
  "complaints.assign": "complaints.view",
  "complaints.service": "complaints.view",
  "complaints.close": "complaints.view",
  "doctors.manage": "doctors.view",
  "chemists.manage": "chemists.view",
  "stockists.manage": "stockists.view",
  "pharma_products.manage": "products.view",
  "pharma_visits.record": "pharma_visits.view",
  "attendance.correct": "attendance.view",
  "reports.export": "reports.view",
};

/** What a new role starts with (the server's CUSTOM_ROLE_BASE_GRANTS). */
export const BASIC_ACCESS = GROUPS[0].codes;

/**
 * The blocks to show: only the company's modules, each permission once. Whatever a role already
 * holds outside them stays visible under "Other", so nothing is held unseen.
 */
export function accessGroups(catalogue: Record<string, string>, modules: readonly string[], held: readonly string[], custom: boolean): AccessGroup[] {
  const seen = new Set<string>();
  const offered = (code: string) => code in catalogue && !seen.has(code) && (!custom || !NOT_FOR_CUSTOM.includes(code) || held.includes(code));
  const groups: AccessGroup[] = [];
  for (const g of GROUPS) {
    if (g.modules && !g.modules.some((m) => modules.includes(m))) continue;
    const codes = g.codes.filter(offered);
    codes.forEach((c) => seen.add(c));
    if (codes.length) groups.push({ ...g, codes });
  }
  const placed = new Set(GROUPS.flatMap((g) => g.codes));
  const rest = Object.keys(catalogue).filter((c) => offered(c) && (held.includes(c) || (!placed.has(c) && !NOT_FOR_CUSTOM.includes(c))));
  if (rest.length) groups.push({ key: "other", label: "Other", hint: "Administration, or modules that are off", codes: rest });
  return groups;
}

/** Ticks or unticks permissions, keeping them usable: "manage" brings "view" along, and dropping "view" drops what needs it. */
export function toggleAccess(current: readonly string[], codes: readonly string[], on: boolean): string[] {
  const next = new Set(current);
  for (const code of codes) {
    if (on) {
      next.add(code);
      if (NEEDS[code]) next.add(NEEDS[code]);
    } else {
      next.delete(code);
      for (const [other, needs] of Object.entries(NEEDS)) if (needs === code) next.delete(other);
    }
  }
  return [...next];
}
