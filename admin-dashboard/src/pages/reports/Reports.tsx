import { useState, type ReactNode } from "react";
import { useParams } from "react-router-dom";
import {
  CalendarCheck,
  CalendarDays,
  CheckCircle2,
  ClipboardList,
  Clock,
  CreditCard,
  Download,
  FileClock,
  Headset,
  ListChecks,
  Package,
  PhoneCall,
  PhoneIncoming,
  PhoneOutgoing,
  Receipt,
  RefreshCw,
  ShoppingCart,
  Store,
  UserCheck,
  Users,
  Wallet,
  Wrench,
  XCircle,
} from "lucide-react";
import { eco } from "../../eco/api";
import { can } from "../../eco/access";
import { inDate, inDateTime, inr, words } from "../../eco/format";
import { DataTable, ModuleOff, NoAccess, StatusBadge, usePaged } from "../../eco/ui";
import { useViewer } from "../../eco/viewer";
import { Kpi, type KpiTone } from "../../eco/widgets";
import { Button, PageHeader, Tabs, useFeedback } from "../../components/ui";
import { useAsync } from "../../hooks";
import { REPORT_KINDS, canOpenReport } from "../../eco/reportKinds";

type Kind = "sales" | "purchases" | "service" | "hr";

const SECTIONS: Record<Kind, { value: string; label: string; statuses?: string[] }[]> = {
  sales: [
    { value: "visits", label: "Visits", statuses: ["scheduled", "checked_in", "report_submitted", "completed", "cancelled", "rescheduled"] },
    { value: "calls", label: "Call logs" },
    { value: "followups", label: "Follow-ups", statuses: ["pending", "done", "cancelled"] },
    { value: "distributors", label: "Distributor master" },
  ],
  purchases: [
    { value: "requests", label: "Requests", statuses: ["draft", "submitted", "under_review", "correction_required", "approved", "processed", "rejected", "cancelled"] },
    { value: "payments", label: "Payment verification", statuses: ["pending", "verified", "rejected"] },
  ],
  service: [
    { value: "complaints", label: "Complaints", statuses: ["open", "assigned", "in_progress", "pending", "resolved", "closed", "reopened", "cancelled"] },
    { value: "engineers", label: "Engineer performance" },
  ],
  hr: [
    { value: "attendance", label: "Attendance", statuses: ["checked_in", "checked_out", "present", "half_day", "absent"] },
    { value: "expenses", label: "Expenses", statuses: ["submitted", "approved", "rejected", "reimbursed"] },
    { value: "leaves", label: "Leave", statuses: ["pending", "approved", "rejected", "cancelled"] },
    { value: "payroll", label: "Payroll", statuses: ["draft", "approved", "finalized"] },
  ],
};


const MONEY = /amount|salary|netPayable|adjustments/i;
const DATE_ONLY = /^(visitDate|dueDate|expenseDate|fromDate|toDate|paymentDate|date|nextFollowupDate)$/;
const DATE_TIME = /(At|Time)$/;

interface SummaryCardDef {
  label: string;
  tone: KpiTone;
  icon: ReactNode;
  value: (s: Record<string, number>) => ReactNode;
}

const fmtHours = (minutes: number) => {
  const m = Math.max(0, Math.round(minutes || 0));
  const h = Math.floor(m / 60);
  const rem = m % 60;
  return h ? `${h}h ${rem}m` : `${rem}m`;
};

const SUMMARY_CARDS: Record<string, SummaryCardDef[]> = {
  "sales.visits": [
    { label: "Total visits", tone: "blue", icon: <CalendarCheck size={22} />, value: (s) => s.total ?? 0 },
    { label: "Completed / report in", tone: "green", icon: <CheckCircle2 size={22} />, value: (s) => s.completedOrReported ?? 0 },
    { label: "Scheduled / checked in", tone: "orange", icon: <Clock size={22} />, value: (s) => s.active ?? 0 },
    { label: "Cancelled / rescheduled", tone: "red", icon: <XCircle size={22} />, value: (s) => s.closed ?? 0 },
  ],
  "sales.calls": [
    { label: "Total calls", tone: "blue", icon: <PhoneCall size={22} />, value: (s) => s.total ?? 0 },
    { label: "Outgoing", tone: "green", icon: <PhoneOutgoing size={22} />, value: (s) => s.outgoing ?? 0 },
    { label: "Incoming", tone: "violet", icon: <PhoneIncoming size={22} />, value: (s) => s.incoming ?? 0 },
    { label: "With follow-up", tone: "orange", icon: <CalendarCheck size={22} />, value: (s) => s.withFollowup ?? 0 },
  ],
  "sales.followups": [
    { label: "Total follow-ups", tone: "blue", icon: <ListChecks size={22} />, value: (s) => s.total ?? 0 },
    { label: "Pending", tone: "orange", icon: <Clock size={22} />, value: (s) => s.pending ?? 0 },
    { label: "Done", tone: "green", icon: <CheckCircle2 size={22} />, value: (s) => s.done ?? 0 },
    { label: "Cancelled", tone: "red", icon: <XCircle size={22} />, value: (s) => s.cancelled ?? 0 },
  ],
  "sales.distributors": [
    { label: "Total distributors", tone: "blue", icon: <Store size={22} />, value: (s) => s.total ?? 0 },
    { label: "Active", tone: "green", icon: <UserCheck size={22} />, value: (s) => s.active ?? 0 },
    { label: "Portal enabled", tone: "violet", icon: <CheckCircle2 size={22} />, value: (s) => s.portalOn ?? 0 },
    { label: "Purchase requests", tone: "orange", icon: <ShoppingCart size={22} />, value: (s) => s.totalRequests ?? 0 },
  ],
  "purchases.requests": [
    { label: "Total requests", tone: "blue", icon: <ClipboardList size={22} />, value: (s) => s.total ?? 0 },
    { label: "Approved / processed", tone: "green", icon: <CheckCircle2 size={22} />, value: (s) => s.approvedOrProcessed ?? 0 },
    { label: "Pending review", tone: "orange", icon: <Clock size={22} />, value: (s) => s.inReview ?? 0 },
    { label: "Total units", tone: "violet", icon: <Package size={22} />, value: (s) => s.totalUnits ?? 0 },
  ],
  "purchases.payments": [
    { label: "Total payments", tone: "blue", icon: <CreditCard size={22} />, value: (s) => s.total ?? 0 },
    { label: "Verified", tone: "green", icon: <CheckCircle2 size={22} />, value: (s) => s.verified ?? 0 },
    { label: "Pending verification", tone: "orange", icon: <Clock size={22} />, value: (s) => s.pending ?? 0 },
    { label: "Total amount", tone: "teal", icon: <Wallet size={22} />, value: (s) => inr(s.totalAmount ?? 0) },
  ],
  "service.complaints": [
    { label: "Total complaints", tone: "blue", icon: <Headset size={22} />, value: (s) => s.total ?? 0 },
    { label: "Open / pending", tone: "orange", icon: <Clock size={22} />, value: (s) => s.open ?? 0 },
    { label: "In progress", tone: "violet", icon: <RefreshCw size={22} />, value: (s) => s.inProgress ?? 0 },
    { label: "Resolved / closed", tone: "green", icon: <CheckCircle2 size={22} />, value: (s) => s.resolved ?? 0 },
  ],
  "service.engineers": [
    { label: "Field engineers", tone: "blue", icon: <Users size={22} />, value: (s) => s.total ?? 0 },
    { label: "Assigned jobs", tone: "violet", icon: <Wrench size={22} />, value: (s) => s.assignedTotal ?? 0 },
    { label: "Active jobs", tone: "orange", icon: <Clock size={22} />, value: (s) => s.activeJobs ?? 0 },
    { label: "Visits completed", tone: "green", icon: <CheckCircle2 size={22} />, value: (s) => s.visitsCompleted ?? 0 },
  ],
  "hr.attendance": [
    { label: "Total records", tone: "blue", icon: <CalendarDays size={22} />, value: (s) => s.total ?? 0 },
    { label: "Present / checked in", tone: "green", icon: <UserCheck size={22} />, value: (s) => s.present ?? 0 },
    { label: "Half day / absent", tone: "orange", icon: <Clock size={22} />, value: (s) => s.halfOrAbsent ?? 0 },
    { label: "Working hours", tone: "violet", icon: <CalendarCheck size={22} />, value: (s) => fmtHours(s.totalMinutes ?? 0) },
  ],
  "hr.expenses": [
    { label: "Total claims", tone: "blue", icon: <Receipt size={22} />, value: (s) => s.total ?? 0 },
    { label: "Approved / reimbursed", tone: "green", icon: <CheckCircle2 size={22} />, value: (s) => s.approved ?? 0 },
    { label: "Awaiting approval", tone: "orange", icon: <Clock size={22} />, value: (s) => s.submitted ?? 0 },
    { label: "Total amount", tone: "teal", icon: <Wallet size={22} />, value: (s) => inr(s.totalAmount ?? 0) },
  ],
  "hr.leaves": [
    { label: "Total requests", tone: "blue", icon: <FileClock size={22} />, value: (s) => s.total ?? 0 },
    { label: "Approved", tone: "green", icon: <CheckCircle2 size={22} />, value: (s) => s.approved ?? 0 },
    { label: "Pending", tone: "orange", icon: <Clock size={22} />, value: (s) => s.pending ?? 0 },
    { label: "Rejected / cancelled", tone: "red", icon: <XCircle size={22} />, value: (s) => s.rejected ?? 0 },
  ],
  "hr.payroll": [
    { label: "Payroll records", tone: "blue", icon: <Users size={22} />, value: (s) => s.total ?? 0 },
    { label: "Finalized", tone: "green", icon: <CheckCircle2 size={22} />, value: (s) => s.finalized ?? 0 },
    { label: "Draft / approved", tone: "orange", icon: <Clock size={22} />, value: (s) => s.pending ?? 0 },
    { label: "Net payable", tone: "teal", icon: <Wallet size={22} />, value: (s) => inr(s.totalNetPayable ?? 0) },
  ],
};

const cell = (key: string, v: unknown) => {
  if (v === null || v === undefined || v === "") return "—";
  if (key === "status" || key === "paymentStatus") return <StatusBadge status={v} />;
  if (typeof v === "boolean") return v ? "Yes" : "No";
  if (MONEY.test(key) && typeof v === "number") return inr(v);
  if (DATE_ONLY.test(key)) return inDate(v);
  if (DATE_TIME.test(key)) return inDateTime(v);
  return String(v);
};

/** Module-scoped operational reports: filter, preview page by page, export CSV. */
export default function Reports({ fixedKind }: { fixedKind?: Kind }) {
  const { kind = "sales" } = useParams();
  const raw = fixedKind ?? kind;
  const k = (raw in SECTIONS ? raw : "sales") as Kind;
  const viewer = useViewer();
  // A report area belongs to a module; the platform owner may have switched it off.
  const area = REPORT_KINDS.find((r) => r.kind === k)!;
  if (!viewer.modules.includes(area.module)) return <ModuleOff modules={[area.module]} />;
  const sections = SECTIONS[k].filter((s) => canOpenReport(viewer, k, s.value));
  if (!sections.length) return <NoAccess />;
  return <ReportsView key={k} k={k} sections={sections} />;
}

function ReportsView({ k, sections }: { k: Kind; sections: (typeof SECTIONS)[Kind] }) {
  const viewer = useViewer();
  const { toast } = useFeedback();
  const [section, setSection] = useState(sections[0].value);
  const current = sections.find((s) => s.value === section) ?? sections[0];
  const [f, setF] = useState({ from: "", to: "", status: "", employeeId: "", distributorId: "" });
  const [exporting, setExporting] = useState(false);
  const employees = useAsync(() => eco.employees({ limit: 100, sort: "name", order: "asc" }).catch(() => ({ items: [], meta: { page: 1, limit: 0, total: 0, pages: 1 } })), []);
  const distributors = useAsync(() => (["sales", "purchases"].includes(k) ? eco.distributors({ limit: 100, sort: "firmName", order: "asc" }).catch(() => null) : Promise.resolve(null)), [k]);
  const query = { section: current.value, ...f };
  const list = usePaged(
    async (page) => ({ ...(await eco.report(k, { ...query, page, limit: 25 })), section: current.value }),
    [k, current.value, f.from, f.to, f.status, f.employeeId, f.distributorId],
  );
  // After changing the section, the rows on hand still belong to the one before.
  const report = list.data?.section === current.value ? list.data : undefined;
  // The server names the columns, so until then the table has blank ones.
  const columns = ((report?.columns as string[]) ?? Array<string>(6).fill("")).map((c) => ({ key: c, label: words(c.replace(/([A-Z])/g, " $1").toLowerCase()), render: (r: Record<string, unknown>) => cell(c, r[c]) }));
  const set = (key: keyof typeof f, v: string) => (setF((x) => ({ ...x, [key]: v })), list.setPage(1));

  const exportCsv = async () => {
    setExporting(true);
    try {
      await eco.reportCsv(k, query);
    } catch (err) {
      toast(err instanceof Error ? err.message : String(err), "error");
    } finally {
      setExporting(false);
    }
  };

  const cards = SUMMARY_CARDS[`${k}.${current.value}`] ?? [];
  const summary = (report?.summary as Record<string, number> | undefined) ?? { total: report?.meta.total ?? 0 };

  return (
    <>
      <PageHeader
        title={`${REPORT_KINDS.find((r) => r.kind === k)?.label} reports`}
        subtitle="Operational reports, not audited financial statements."
        actions={can(viewer, "reports.export") && <Button variant="primary" icon={<Download size={16} />} busy={exporting} onClick={exportCsv}>Export CSV</Button>}
      />
      {cards.length > 0 && (
        <div className="kpi-grid kpi-grid-4">
          {cards.map((c) => (
            <Kpi key={c.label} tone={c.tone} icon={c.icon} label={c.label} value={report ? c.value(summary) : "—"} />
          ))}
        </div>
      )}
      <div className="card">
        <div className="toolbar">
          <Tabs value={current.value} onChange={(s) => (setSection(s), setF((x) => ({ ...x, status: "" })), list.setPage(1))} items={sections.map((s) => ({ value: s.value, label: s.label }))} />
          <div className="filters">
            <input type="date" aria-label="From" value={f.from} onChange={(e) => set("from", e.target.value)} />
            <input type="date" aria-label="To" value={f.to} onChange={(e) => set("to", e.target.value)} />
            {current.statuses && (
              <select value={f.status} onChange={(e) => set("status", e.target.value)} aria-label="Status">
                <option value="">All statuses</option>
                {current.statuses.map((s) => <option key={s} value={s}>{words(s)}</option>)}
              </select>
            )}
            {current.value !== "distributors" && current.value !== "payments" && (
              <select value={f.employeeId} onChange={(e) => set("employeeId", e.target.value)} aria-label="Employee">
                <option value="">All employees</option>
                {(employees.data?.items ?? []).map((e) => <option key={e.id} value={e.id}>{e.name}</option>)}
              </select>
            )}
            {["sales", "purchases"].includes(k) && distributors.data !== null && (
              <select value={f.distributorId} onChange={(e) => set("distributorId", e.target.value)} aria-label="Distributor">
                <option value="">All distributors</option>
                {(distributors.data?.items ?? []).map((d) => <option key={d.id} value={d.id}>{d.firmName}</option>)}
              </select>
            )}
          </div>
        </div>
        <DataTable state={{ ...list, data: report }} columns={columns} filtered={Object.values(f).some(Boolean)} empty="No records yet" emptyIcon={<ClipboardList size={28} />} rowKey={(_, i) => String(i)} />
      </div>
    </>
  );
}
