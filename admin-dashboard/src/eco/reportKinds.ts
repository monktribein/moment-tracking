import type { ModuleKey } from "../modules";
import { can, isCustomRole, type Viewer } from "./access";

export type ReportKind = "sales" | "purchases" | "service" | "hr";

/** Report areas, the role that owns each (admin sees all) and the module each belongs to. */
export const REPORT_KINDS: { kind: ReportKind; label: string; role: string; module: ModuleKey }[] = [
  { kind: "sales", label: "Sales", role: "sales_manager", module: "sales" },
  { kind: "purchases", label: "Purchases", role: "sales_manager", module: "orders" },
  { kind: "service", label: "Service", role: "support_manager", module: "service" },
  { kind: "hr", label: "HR", role: "hr", module: "hr" },
];

/** What a custom role needs, besides reports.view, for each report (the server checks the same). */
const SECTION_PERMISSION: Record<ReportKind, Record<string, string>> = {
  sales: { visits: "visits.view", calls: "calls.log", followups: "followups.manage", distributors: "distributors.view" },
  purchases: { requests: "purchases.view", payments: "payments.verify" },
  service: { complaints: "complaints.view", engineers: "complaints.assign" },
  hr: { attendance: "attendance.view", expenses: "expenses.approve", leaves: "leaves.approve", payroll: "payroll.manage" },
};

/** True when this viewer may open this report of an area. */
export const canOpenReport = (v: Viewer, kind: ReportKind, section: string): boolean =>
  can(v, "reports.view") && (!isCustomRole(v.role) || can(v, SECTION_PERMISSION[kind][section]));

/** True when a custom role may open at least one report of the area. */
export const customReports = (kind: ReportKind) => (v: Viewer): boolean => Object.keys(SECTION_PERMISSION[kind]).some((s) => canOpenReport(v, kind, s));

/** The report areas this viewer may open: their role's (admin: all) in the modules the company has. */
export const reportKindsFor = (v: Viewer) =>
  REPORT_KINDS.filter((k) => (v.role === "admin" || k.role === v.role || (isCustomRole(v.role) && customReports(k.kind)(v))) && v.modules.includes(k.module));
