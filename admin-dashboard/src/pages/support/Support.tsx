import { useState, type FormEvent } from "react";
import { useNavigate, useParams, useSearchParams } from "react-router-dom";
import { ArrowLeft, BarChart3, CheckCircle2, Clock, Headset, MapPin, Package, PieChart, RefreshCw, RotateCcw, UserCheck, UserRoundCog, Users, Wrench } from "lucide-react";
import { eco, type Row } from "../../eco/api";
import { can } from "../../eco/access";
import { CategoryBars, Donut, ECO_COLORS, TrendChart, changePct } from "../../eco/charts";
import { ClosurePanel } from "../../eco/ComplaintClosure";
import { inDate, inDateTime, todayIn, words } from "../../eco/format";
import { Stars } from "../../eco/Stars";
import { DataTable, KV, ReasonModal, StatusBadge, Timeline, useAction, usePaged } from "../../eco/ui";
import { useViewer } from "../../eco/viewer";
import { Kpi, Panel, sumOf } from "../../eco/widgets";
import { RecordSkeleton } from "../../components/Skeleton";
import { Badge, Button, ErrorBox, Field, Modal, PageHeader, SearchBox, useFeedback } from "../../components/ui";
import { useAsync } from "../../hooks";

const STATUSES = ["open", "assigned", "in_progress", "pending", "resolved", "closed", "reopened", "cancelled"];
const CATEGORIES = ["inverter_not_working", "inverter_error_code", "inverter_power_or_charging", "battery_not_charging", "battery_low_backup", "battery_discharge_or_not_working", "other_inverter_battery"];
const CHART_PALETTE = [ECO_COLORS.blueBright, ECO_COLORS.green, ECO_COLORS.orange, ECO_COLORS.violet, ECO_COLORS.teal, ECO_COLORS.amber, ECO_COLORS.gray];

/** The numbers of the support manager's dashboard; null for people who may not see them. */
function useSupportNumbers(): Row | null | undefined {
  const viewer = useViewer();
  const allowed = ["admin", "support_manager"].includes(viewer.role) && can(viewer, "dashboard.view");
  const numbers = useAsync(() => (allowed ? eco.dashboard("support-manager").catch(() => null) : Promise.resolve(null)), [allowed]);
  return allowed ? numbers.data : null;
}

export function Complaints() {
  const navigate = useNavigate();
  const [params, setParams] = useSearchParams();
  const status = params.get("status") ?? "";
  const [category, setCategory] = useState("");
  const [engineerId, setEngineerId] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [term, setTerm] = useState("");
  const engineers = useEngineers();
  const x = useSupportNumbers();
  const list = usePaged((page) => eco.complaints({ page, limit: 20, status, category, engineerId, from, to, search: term }), [status, category, engineerId, from, to, term]);

  const c = (x?.complaints ?? {}) as Record<string, number>;
  const trend: Row[] = x?.trend ?? [];
  const resolved = (c.resolved ?? 0) + (c.closed ?? 0);
  const inProgress = (c.assigned ?? 0) + (c.in_progress ?? 0) + (c.pending ?? 0);
  const open = (c.open ?? 0) + (c.reopened ?? 0);
  const totalComplaints = sumOf(c);
  const engBars = ((x?.engineers as Row[] | undefined) ?? []).slice(0, 8).map((e) => ({
    key: String(e.engineerId),
    label: String(e.name).split(" ")[0],
    value: Number(e.activeJobs) || 0,
  }));

  return (
    <>
      <PageHeader title="Complaints" subtitle="Raised by customers, distributors and dealers. Assign an engineer; a complaint closes with the customer's rating and OTP (after the rating, by itself in 2 days if no OTP is given)." />
      {x !== null && (
        <>
          <div className="kpi-grid kpi-grid-4">
            <Kpi icon={<Headset size={22} />} tone="blue" label="Total complaints" value={x ? totalComplaints : "—"} delta={changePct(trend, "received")} goodWhenDown hint="received vs last month" />
            <Kpi icon={<Clock size={22} />} tone="orange" label="Open / awaiting engineer" value={x ? open : "—"} hint={x ? `${x.awaitingAssignment ?? 0} unassigned` : "\u00a0"} />
            <Kpi icon={<RefreshCw size={22} />} tone="violet" label="In progress" value={x ? inProgress : "—"} hint={x ? `${x.reopenedEver ?? 0} reopened ever` : "\u00a0"} />
            <Kpi icon={<CheckCircle2 size={22} />} tone="green" label="Resolved / closed" value={x ? resolved : "—"} delta={changePct(trend, "closed")} hint={x?.avgHoursToClose != null ? `Avg ${x.avgHoursToClose}h to close` : "\u00a0"} />
          </div>
          <div className="dash-grid">
            <Panel title="Complaint trend" icon={<BarChart3 size={18} />}>
              <TrendChart loading={!x} data={trend} bar={{ key: "received", label: "Complaints received" }} line={{ key: "closed", label: "Closed" }} />
            </Panel>
            <Panel title="Complaints by status" icon={<PieChart size={18} />}>
              <Donut
                loading={!x}
                center={totalComplaints}
                centerLabel="Complaints"
                empty="No complaints yet."
                parts={[
                  { key: "resolved", label: "Resolved / closed", value: resolved, color: ECO_COLORS.green },
                  { key: "progress", label: "In progress", value: inProgress, color: ECO_COLORS.blueBright },
                  { key: "open", label: "Open", value: open, color: ECO_COLORS.orange },
                  { key: "cancelled", label: "Cancelled", value: c.cancelled ?? 0, color: ECO_COLORS.gray },
                ]}
              />
            </Panel>
            <Panel title="Active jobs by engineer" icon={<Wrench size={18} />} action={{ label: "Engineers", to: "/service/engineers" }}>
              <CategoryBars loading={!x} items={engBars} />
            </Panel>
          </div>
        </>
      )}
      <div className="card">
        <div className="toolbar">
          <div className="filters">
            <SearchBox placeholder="Complaint no., customer, serial…" value={term} onSearch={(t) => (setTerm(t), list.setPage(1))} />
            <select value={status} onChange={(e) => (setParams(e.target.value ? { status: e.target.value } : {}, { replace: true }), list.setPage(1))} aria-label="Status">
              <option value="">All statuses</option>
              {STATUSES.map((s) => <option key={s} value={s}>{words(s)}</option>)}
            </select>
            <select value={category} onChange={(e) => (setCategory(e.target.value), list.setPage(1))} aria-label="Category">
              <option value="">All issues</option>
              {CATEGORIES.map((c) => <option key={c} value={c}>{words(c)}</option>)}
            </select>
            <select value={engineerId} onChange={(e) => (setEngineerId(e.target.value), list.setPage(1))} aria-label="Engineer">
              <option value="">Any engineer</option>
              {engineers.map((e) => <option key={e.id} value={e.id}>{e.name}</option>)}
            </select>
            <input type="date" aria-label="From" value={from} onChange={(e) => (setFrom(e.target.value), list.setPage(1))} />
            <input type="date" aria-label="To" value={to} onChange={(e) => (setTo(e.target.value), list.setPage(1))} />
          </div>
        </div>
        <DataTable
          state={list}
          filtered={Boolean(term || status || category || engineerId || from || to)}
          empty="No complaints yet"
          emptyIcon={<Headset size={28} />}
          emptyHint="Customers raise them in the customer app, distributors and dealers in their portal."
          onRow={(r) => navigate(`/complaints/${r.id}`)}
          columns={[
            { key: "complaintNo", label: "Complaint", render: (r) => (<><div className="cell-title mono">{r.complaintNo}</div><div className="cell-sub">{inDateTime(r.createdAt)}</div></>) },
            { key: "customerName", label: "Customer", render: (r) => (<><div>{r.customerName}</div>{r.distributorName && <div className="cell-sub">via {words(r.distributorType)} {r.distributorName}</div>}</>) },
            { key: "product", label: "Product", render: (r) => (<><div>{r.model}</div><div className="cell-sub mono">{r.serialNo}</div></>) },
            { key: "category", label: "Issue", render: (r) => words(r.category) },
            { key: "engineerName", label: "Engineer", render: (r) => r.engineerName || "—" },
            { key: "status", label: "Status", render: (r) => <StatusBadge status={r.status} /> },
            { key: "feedbackRating", label: "Review", render: (r) => (r.feedbackRating ? <Stars value={Number(r.feedbackRating)} size={14} /> : <span className="muted">—</span>) },
          ]}
        />
      </div>
    </>
  );
}

function useEngineers(): Row[] {
  const e = useAsync(() => eco.employees({ limit: 100, active: true, role: "field_support", sort: "name", order: "asc" }), []);
  return e.data?.items ?? [];
}

/** Field support engineers: workload KPI cards, distribution graphs, and performance table. */
export function Engineers() {
  const [term, setTerm] = useState("");
  const numbers = useSupportNumbers();
  const report = usePaged((page) => eco.report("service", { section: "engineers", search: term, page, limit: 20 }), [term]);

  const rows = report.data?.items ?? [];
  const summary = (report.data?.summary as Row | undefined) ?? null;
  const engDash: Row[] = numbers?.engineers ?? [];
  const totalEngineers = Number(summary?.total ?? engDash.length ?? rows.length);
  const totalAssigned = Number(summary?.assignedTotal ?? rows.reduce((s, r) => s + (Number(r.assignedTotal) || 0), 0));
  const totalActive = Number(summary?.activeJobs ?? engDash.reduce((s, e) => s + (Number(e.activeJobs) || 0), 0));
  const totalVisits = Number(summary?.visitsCompleted ?? rows.reduce((s, r) => s + (Number(r.visitsCompleted) || 0), 0));
  const totalReports = rows.reduce((s, r) => s + (Number(r.reportsFiled) || 0), 0);

  const activeBars = rows.slice(0, 8).map((r) => ({ key: String(r.employeeCode || r.engineer), label: String(r.engineer).split(" ")[0], value: Number(r.activeJobs) || 0 }));
  const visitsBars = rows.slice(0, 8).map((r) => ({ key: String(r.employeeCode || r.engineer), label: String(r.engineer).split(" ")[0], value: Number(r.visitsCompleted) || 0 }));
  const workloadParts = rows
    .map((r, i) => ({ key: String(r.employeeCode || r.engineer), label: String(r.engineer), value: Number(r.assignedTotal) || 0, color: CHART_PALETTE[i % CHART_PALETTE.length] }))
    .filter((p) => p.value > 0);

  return (
    <>
      <PageHeader title="Engineers" subtitle="Field support engineers: active jobs, visits completed, and resolution speed." />
      <div className="kpi-grid kpi-grid-4">
        <Kpi icon={<Users size={22} />} tone="blue" label="Field engineers" value={report.data ? totalEngineers : "—"} />
        <Kpi icon={<Wrench size={22} />} tone="orange" label="Active jobs" value={report.data ? totalActive : "—"} hint={report.data ? `${totalAssigned} assigned total` : "\u00a0"} />
        <Kpi icon={<CheckCircle2 size={22} />} tone="green" label="Visits completed" value={report.data ? totalVisits : "—"} />
        <Kpi icon={<Clock size={22} />} tone="violet" label="Reports filed" value={report.data ? totalReports : "—"} hint={numbers?.avgHoursToClose != null ? `Avg close ${numbers.avgHoursToClose}h` : "\u00a0"} />
      </div>
      <div className="dash-grid">
        <Panel title="Active jobs by engineer" icon={<Wrench size={18} />}>
          <CategoryBars loading={!report.data} items={activeBars} />
        </Panel>
        <Panel title="Assigned workload share" icon={<PieChart size={18} />}>
          <Donut loading={!report.data} parts={workloadParts} center={totalAssigned} centerLabel="Assigned" empty="No jobs assigned yet." />
        </Panel>
        <Panel title="Completed visits by engineer" icon={<BarChart3 size={18} />}>
          <CategoryBars loading={!report.data} items={visitsBars} />
        </Panel>
      </div>
      <div className="card">
        <div className="toolbar">
          <div className="filters">
            <SearchBox placeholder="Engineer name, code…" value={term} onSearch={(t) => (setTerm(t), report.setPage(1))} />
          </div>
        </div>
        <DataTable
          state={report}
          filtered={Boolean(term)}
          empty="No field support engineers yet"
          emptyIcon={<Wrench size={28} />}
          emptyHint="The Super Admin adds them under Employees with the role Field Support Engineer."
          rowKey={(r, i) => String(r.employeeCode || i)}
          columns={[
            { key: "engineer", label: "Engineer", render: (r) => (<><div className="cell-title">{r.engineer}</div><div className="cell-sub mono">{r.employeeCode}</div></>) },
            { key: "assignedTotal", label: "Assigned", className: "num" },
            { key: "activeJobs", label: "Active jobs", className: "num", render: (r) => <Badge tone={r.activeJobs ? "amber" : "green"}>{r.activeJobs ?? 0}</Badge> },
            { key: "reportsFiled", label: "Reports filed", className: "num" },
            { key: "visitsCompleted", label: "Visits completed", className: "num" },
            { key: "avgHoursToClose", label: "Avg. hours to close", className: "num", render: (r) => (r.avgHoursToClose != null ? `${r.avgHoursToClose} h` : "—") },
          ]}
        />
      </div>
    </>
  );
}

/** Registered customers: KPI cards, city/verification/complaint charts, and customer directory. */
export function Customers() {
  const { toast } = useFeedback();
  const [term, setTerm] = useState("");
  const list = usePaged((page) => eco.customers({ page, limit: 20, search: term, sort: "createdAt", order: "desc" }), [term]);
  const [showAdd, setShowAdd] = useState(false);
  const [custName, setCustName] = useState("");
  const [custMobile, setCustMobile] = useState("");
  const [custCity, setCustCity] = useState("");
  const [custAddress, setCustAddress] = useState("");

  async function onCreateCustomer(e: FormEvent) {
    e.preventDefault();
    try {
      await eco.createCustomer({
        name: custName.trim(),
        mobile: custMobile.trim(),
        ...(custCity.trim() ? { city: custCity.trim() } : {}),
        ...(custAddress.trim() ? { address: custAddress.trim() } : {}),
      });
      toast("Customer created.");
      setShowAdd(false);
      setCustName("");
      setCustMobile("");
      setCustCity("");
      setCustAddress("");
      list.reload();
    } catch (err) {
      toast(err instanceof Error ? err.message : "Failed to create customer", "error");
    }
  }

  const summary = (list.data?.summary as Row | undefined) ?? null;
  const total = Number(summary?.total ?? list.data?.meta?.total ?? 0);
  const verified = Number(summary?.verified ?? 0);
  const withProducts = Number(summary?.withProducts ?? 0);
  const withComplaints = Number(summary?.withComplaints ?? 0);
  const cityBars = ((summary?.byCity as Row[] | undefined) ?? []).map((c) => ({ key: String(c.key), label: String(c.key), value: Number(c.n) || 0 }));

  return (
    <>
      <PageHeader
        title="Customers"
        subtitle="Registered customers, mobile verification, products, and complaint history."
        actions={<Button variant="primary" onClick={() => setShowAdd(true)}>Add customer</Button>}
      />
      {showAdd && (
        <Modal title="Add customer" onClose={() => setShowAdd(false)}>
          <form onSubmit={onCreateCustomer}>
            <Field label="Name" required>{(id) => <input id={id} className="input" required value={custName} onChange={(e) => setCustName(e.target.value)} />}</Field>
            <Field label="Mobile" required>{(id) => <input id={id} className="input" required value={custMobile} onChange={(e) => setCustMobile(e.target.value)} placeholder="10-digit mobile" />}</Field>
            <Field label="City">{(id) => <input id={id} className="input" value={custCity} onChange={(e) => setCustCity(e.target.value)} />}</Field>
            <Field label="Address">{(id) => <input id={id} className="input" value={custAddress} onChange={(e) => setCustAddress(e.target.value)} />}</Field>
            <div className="modal-actions">
              <Button variant="secondary" type="button" onClick={() => setShowAdd(false)}>Cancel</Button>
              <Button variant="primary" type="submit">Create customer</Button>
            </div>
          </form>
        </Modal>
      )}
      <div className="kpi-grid kpi-grid-4">
        <Kpi icon={<Users size={22} />} tone="blue" label="Total customers" value={list.data ? total : "—"} />
        <Kpi icon={<UserCheck size={22} />} tone="green" label="Mobile verified" value={list.data ? verified : "—"} hint={total ? `${Math.round((verified / total) * 100)}% verified` : "\u00a0"} />
        <Kpi icon={<Package size={22} />} tone="violet" label="With products" value={list.data ? withProducts : "—"} />
        <Kpi icon={<Headset size={22} />} tone="orange" label="With complaints" value={list.data ? withComplaints : "—"} />
      </div>
      <div className="dash-grid">
        <Panel title="Customers by city" icon={<MapPin size={18} />}>
          <CategoryBars loading={!list.data} items={cityBars} />
        </Panel>
        <Panel title="Mobile verification" icon={<UserCheck size={18} />}>
          <Donut
            loading={!list.data}
            center={total ? `${Math.round((verified / total) * 100)}%` : "0%"}
            centerLabel="Verified"
            empty="No customers yet."
            parts={[
              { key: "verified", label: "Verified", value: verified, color: ECO_COLORS.green },
              { key: "unverified", label: "Unverified", value: Math.max(0, total - verified), color: ECO_COLORS.gray },
            ]}
          />
        </Panel>
        <Panel title="Complaint activity" icon={<PieChart size={18} />}>
          <Donut
            loading={!list.data}
            center={total}
            centerLabel="Customers"
            empty="No customers yet."
            parts={[
              { key: "with", label: "Raised complaints", value: withComplaints, color: ECO_COLORS.orange },
              { key: "without", label: "No complaints", value: Math.max(0, total - withComplaints), color: ECO_COLORS.blueBright },
            ]}
          />
        </Panel>
      </div>
      <div className="card">
        <div className="toolbar">
          <div className="filters">
            <SearchBox placeholder="Name, mobile, email…" value={term} onSearch={(t) => (setTerm(t), list.setPage(1))} />
          </div>
        </div>
        <DataTable
          state={list}
          filtered={Boolean(term)}
          empty="No customers yet"
          emptyIcon={<Users size={28} />}
          emptyHint="They register themselves in the customer app."
          columns={[
            { key: "name", label: "Customer", render: (r) => (<><div className="cell-title">{r.name}</div><div className="cell-sub">{r.email || "—"}</div></>) },
            { key: "mobile", label: "Mobile" },
            { key: "city", label: "Location", render: (r) => [r.city, r.state].filter(Boolean).join(", ") || "—" },
            { key: "productCount", label: "Products", className: "num" },
            { key: "complaintCount", label: "Complaints", className: "num" },
            { key: "mobileVerified", label: "Verification", render: (r) => (r.mobileVerified ? <Badge tone="green">Verified</Badge> : <Badge tone="amber">Pending</Badge>) },
            { key: "createdAt", label: "Joined", render: (r) => inDate(r.createdAt) },
          ]}
        />
      </div>
    </>
  );
}

export function ComplaintDetail() {
  const { id = "" } = useParams();
  const navigate = useNavigate();
  const viewer = useViewer();
  const manage = can(viewer, "complaints.assign");
  const c = useAsync(() => eco.complaint(id), [id]);
  const engineers = useEngineers();
  const [dialog, setDialog] = useState<"assign" | "reopen" | null>(null);

  if (c.error) return <ErrorBox error={c.error} onRetry={() => c.reload()} />;
  if (!c.data) return <RecordSkeleton heading />;
  const x = c.data;
  const canAssign = manage && ["open", "reopened"].includes(x.status);
  const canReassign = manage && ["assigned", "in_progress", "pending"].includes(x.status);

  return (
    <>
      <PageHeader
        title={x.complaintNo}
        subtitle={<>{words(x.category)} · raised {inDateTime(x.createdAt)} · <StatusBadge status={x.status} /></>}
        actions={
          <>
            <Button icon={<ArrowLeft size={16} />} onClick={() => navigate(-1)}>Back</Button>
            {(canAssign || canReassign) && <Button variant="primary" icon={<UserRoundCog size={16} />} onClick={() => setDialog("assign")}>{canAssign ? "Assign engineer" : "Reassign"}</Button>}
            {manage && ["resolved", "closed"].includes(x.status) && <Button icon={<RotateCcw size={16} />} onClick={() => setDialog("reopen")}>Reopen</Button>}
          </>
        }
      />
      {can(viewer, "complaints.assign", "complaints.close") && <ClosurePanel complaint={x} onChange={(n) => c.setData(n)} />}
      <div className="two-col">
        <div className="card">
          <div className="card-head"><h2>Customer and product</h2></div>
          <KV
            items={[
              ["Customer", x.customerName],
              ["Mobile", <a href={`tel:${x.customerMobile}`}>{x.customerMobile}</a>],
              ["Raised by", x.distributorName ? `${words(x.distributorType)} ${x.distributorName}` : "Customer"],
              ["Contact for visit", x.contact],
              ["Service address", x.serviceAddress],
              ["Product", `${words(x.productCategory)} · ${x.model}`],
              ["Serial number", <span className="mono">{x.serialNo}</span>],
              ["Warranty", <StatusBadge status={x.warrantyStatus} />],
              ["Engineer", x.engineerName ? `${x.engineerName} (${x.engineerMobile})` : "Not assigned"],
              ["Reopened", x.reopenCount ? `${x.reopenCount} time(s)` : "Never"],
            ]}
          />
          <div className="section-title">Description</div>
          <p style={{ whiteSpace: "pre-wrap" }}>{x.description}</p>
          <div className="button-row">
            {(x.photos ?? []).map((key: string, i: number) => <Button key={key} size="sm" onClick={() => eco.fileUrl(key).then((u) => window.open(u.url, "_blank", "noopener"))}>Photo {i + 1}</Button>)}
            {x.warrantyProofKey && <Button size="sm" onClick={() => eco.fileUrl(x.warrantyProofKey).then((u) => window.open(u.url, "_blank", "noopener"))}>Warranty proof</Button>}
          </div>
        </div>
        <div className="card">
          <div className="card-head"><h2>Timeline</h2></div>
          <Timeline
            format={inDateTime}
            items={(x.timeline ?? []).map((t: Row) => ({
              at: t.at,
              status: t.to ?? (t.type === "service_report" ? "resolved" : t.type === "assigned" ? "assigned" : "in_progress"),
              title: t.type === "status" ? (t.from ? `${words(t.from)} → ${words(t.to)}` : words(t.to)) : t.type === "assigned" ? `Assigned to ${t.engineer}` : t.type === "engineer_check_in" ? `${t.engineer} checked in on site` : `Service report by ${t.engineer}`,
              sub: t.reason ?? t.diagnosis ?? (t.scheduledDate ? `visit ${inDate(t.scheduledDate)}` : t.by),
            }))}
          />
        </div>
      </div>
      {x.status === "closed" || x.feedbackRating ? (
        <div className="card">
          <div className="card-head"><h2>Customer review</h2>{x.feedbackAt && <span className="muted small">{inDateTime(x.feedbackAt)}</span>}</div>
          {x.feedbackRating ? (
            <div className="review">
              <p className="review-text">{x.feedbackComment || <span className="muted">The customer gave a rating without writing a review.</span>}</p>
              <div className="inline-gap">
                <Stars value={Number(x.feedbackRating)} />
                <strong>{Number(x.feedbackRating)} / 5</strong>
              </div>
            </div>
          ) : (
            <p className="muted">This complaint was closed without a review, before ratings became mandatory.</p>
          )}
        </div>
      ) : null}
      <div className="card">
        <div className="card-head"><h2>Service reports</h2></div>
        {!x.reports?.length ? (
          <p className="muted">No reports yet. The engineer files them from the mobile app after checking in.</p>
        ) : (
          x.reports.map((r: Row) => (
            <div key={r.id} className="form-section">
              <div className="cell-sub">{inDateTime(r.submittedAt)} · {r.engineerName}</div>
              <KV items={[["Diagnosis", r.diagnosis], ["Action taken", r.actionTaken], ["Notes", r.notes], ["Further action", r.furtherAction]]} />
              <div className="button-row">
                {(r.photos ?? []).map((key: string, i: number) => <Button key={key} size="sm" onClick={() => eco.fileUrl(key).then((u) => window.open(u.url, "_blank", "noopener"))}>Photo {i + 1}</Button>)}
              </div>
            </div>
          ))
        )}
      </div>
      {dialog === "assign" && <AssignEngineerModal reassign={canReassign} engineers={engineers} current={x.engineerId} onClose={() => setDialog(null)} onSave={async (body) => c.setData(await eco.complaintAction(id, canReassign ? "reassign" : "assign", body))} />}
      {dialog === "reopen" && <ReasonModal title={`Reopen ${x.complaintNo}?`} confirmLabel="Reopen" message="The current engineer is unassigned; assign one again." onClose={() => setDialog(null)} onSubmit={async (reason) => c.setData(await eco.complaintAction(id, "reopen", { reason }))} />}
    </>
  );
}

function AssignEngineerModal({ reassign, engineers, current, onClose, onSave }: { reassign: boolean; engineers: Row[]; current: string | null; onClose: () => void; onSave: (body: Row) => Promise<void> }) {
  const [engineerId, setEngineerId] = useState("");
  const [scheduledDate, setScheduledDate] = useState(todayIn());
  const [reason, setReason] = useState("");
  const { busy, run } = useAction();
  const valid = engineerId && engineerId !== current && (!reassign || reason.trim());
  return (
    <Modal
      title={reassign ? "Reassign engineer" : "Assign engineer"}
      onClose={onClose}
      footer={<><Button onClick={onClose}>Cancel</Button><Button variant="primary" busy={busy} disabled={!valid} onClick={async () => (await run(() => onSave({ engineerId, scheduledDate, ...(reassign ? { reason: reason.trim() } : {}) }), "Engineer assigned")) && onClose()}>Assign and schedule</Button></>}
    >
      <div className="form">
        <Field label="Engineer" required>
          {(id) => (
            <select id={id} value={engineerId} onChange={(e) => setEngineerId(e.target.value)}>
              <option value="">Choose…</option>
              {engineers.filter((e) => e.id !== current).map((e) => <option key={e.id} value={e.id}>{e.name}</option>)}
            </select>
          )}
        </Field>
        <Field label="Visit date" required>{(id) => <input id={id} type="date" min={todayIn()} value={scheduledDate} onChange={(e) => setScheduledDate(e.target.value)} />}</Field>
        {reassign && <Field label="Reason" required>{(id) => <input id={id} maxLength={300} value={reason} onChange={(e) => setReason(e.target.value)} />}</Field>}
      </div>
    </Modal>
  );
}
