import type { ModuleKey } from "../modules";

/** Report areas, the role that owns each (admin sees all) and the module each belongs to. */
export const REPORT_KINDS: { kind: "sales" | "purchases" | "service" | "hr"; label: string; role: string; module: ModuleKey }[] = [
  { kind: "sales", label: "Sales", role: "sales_manager", module: "sales" },
  { kind: "purchases", label: "Purchases", role: "sales_manager", module: "orders" },
  { kind: "service", label: "Service", role: "support_manager", module: "service" },
  { kind: "hr", label: "HR", role: "hr", module: "hr" },
];

/** The report areas this viewer may open: their role's (admin: all) in the modules the company has. */
export const reportKindsFor = (v: { role: string; modules: readonly string[] }) =>
  REPORT_KINDS.filter((k) => (v.role === "admin" || k.role === v.role) && v.modules.includes(k.module));
