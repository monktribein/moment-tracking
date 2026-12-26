import { useState, type FormEvent } from "react";
import { BarChart3, CalendarCheck, Check, Clock, PhoneCall, PieChart, Plus, Store, Trophy, Users, X } from "lucide-react";
import { eco, type Row } from "../../eco/api";
import { can, hasMod } from "../../eco/access";
import { CategoryBars, Donut, ECO_COLORS, TrendChart } from "../../eco/charts";
import { inDate, inDateTime, todayIn, words } from "../../eco/format";
import { DataTable, StatusBadge, useAction, usePaged } from "../../eco/ui";
import { useViewer } from "../../eco/viewer";
import { Kpi, Panel } from "../../eco/widgets";
import { DashboardSkeleton } from "../../components/Skeleton";
import { Button, ErrorBox, Field, Modal, PageHeader, Tabs, useFeedback } from "../../components/ui";
import { changeRow, useAsync } from "../../hooks";

// ── Dashboards ─────────────────────────────────────────────────────────────────

export function TeamTable({ team }: { team: Row[] }) {
  return (
    <div className="card">
      <div className="card-head"><h2>Team performance</h2></div>
      {!team?.length ? (
        <p className="muted">No tele-sales or field-sales employees yet.</p>
      ) : (
        <div className="table-wrap">
          <table className="table">
            <thead><tr><th>Executive</th><th className="num">Distributors</th><th className="num">Visits (7 days)</th><th className="num">Overdue follow-ups</th></tr></thead>
            <tbody>
              {team.map((t) => (
                <tr key={t.employeeId}><td>{t.name}</td><td className="num">{t.distributors}</td><td className="num">{t.visitsLast7Days}</td><td className={`num${t.overdueFollowups ? " danger-text" : ""}`}>{t.overdueFollowups}</td></tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
}

const TEAM_PALETTE = [ECO_COLORS.blueBright, ECO_COLORS.green, ECO_COLORS.orange, ECO_COLORS.violet, ECO_COLORS.teal, ECO_COLORS.amber];

/** Team performance page with summary KPI cards, trend/distribution charts, and executive table. */
export function TeamPage() {
  const viewer = useViewer();
  const orders = hasMod(viewer, "orders");
  const d = useAsync(() => eco.dashboard("sales-manager"), []);
  const x = d.data;
  const team: Row[] = x?.team ?? [];
  const trend: Row[] = x?.trend ?? [];
  const totalVisits7d = team.reduce((sum, t) => sum + (Number(t.visitsLast7Days) || 0), 0);
  const activeReps = team.filter((t) => (Number(t.visitsLast7Days) || 0) > 0).length;
  const distributorParts = team
    .map((t, i) => ({
      key: String(t.employeeId),
      label: String(t.name),
      value: Number(t.distributors) || 0,
      color: TEAM_PALETTE[i % TEAM_PALETTE.length],
    }))
    .filter((p) => p.value > 0);
  const visitBars = team.slice(0, 8).map((t) => ({
    key: String(t.employeeId),
    label: String(t.name).split(" ")[0],
    value: Number(t.visitsLast7Days) || 0,
  }));

  return (
    <>
      <PageHeader title="Team performance" subtitle="Distributors, visits and follow-up discipline per executive." />
      {d.error ? (
        <ErrorBox error={d.error} onRetry={() => d.reload()} />
      ) : !x ? (
        <DashboardSkeleton panelHeight={331} />
      ) : (
        <>
          <div className="kpi-grid kpi-grid-4">
            <Kpi
              icon={<Users size={22} />}
              tone="blue"
              label="Sales executives"
              value={team.length}
              hint={`${activeReps} active on visits (7d)`}
            />
            <Kpi
              icon={<Store size={22} />}
              tone="violet"
              label="Assigned distributors"
              value={x.assignedDistributors ?? 0}
              hint={`${x.callsLast7Days ?? 0} team calls (7d)`}
              to="/distributors"
            />
            <Kpi
              icon={<CalendarCheck size={22} />}
              tone="green"
              label="Visits (7 days)"
              value={totalVisits7d}
              hint={`${x.visitsToday ?? 0} scheduled today`}
              to="/sales/visits"
            />
            <Kpi
              icon={<Clock size={22} />}
              tone="red"
              label="Overdue follow-ups"
              value={x.overdueFollowups ?? 0}
              hint={`${x.pendingFollowups ?? 0} pending`}
              to="/sales/followups"
            />
          </div>

          <div className="dash-grid">
            <Panel title={orders ? "Visit & order trend" : "Visit trend"} icon={<BarChart3 size={18} />}>
              <TrendChart
                data={trend}
                bar={{ key: "visits", label: "Field visits" }}
                line={orders ? { key: "requests", label: "Order requests" } : undefined}
              />
            </Panel>
            <Panel title="Visits by executive (7 days)" icon={<Trophy size={18} />}>
              <CategoryBars items={visitBars} />
            </Panel>
            <Panel title="Distributors by executive" icon={<PieChart size={18} />}>
              <Donut parts={distributorParts} centerLabel="Assigned" empty="No distributors assigned yet." />
            </Panel>
          </div>

          <TeamTable team={team} />
        </>
      )}
    </>
  );
}

// ── Follow-ups ──────────────────────────────────────────────────────────────────

export function Followups() {
  const viewer = useViewer();
  const [tab, setTab] = useState<"due" | "pending" | "done" | "cancelled">("due");
  const [creating, setCreating] = useState(false);
  const { confirm } = useFeedback();
  const { run } = useAction();
  const list = usePaged(
    (page) => eco.followups({ page, limit: 20, ...(tab === "due" ? { status: "pending", to: todayIn() } : { status: tab }), sort: "dueDate", order: tab === "done" ? "desc" : "asc" }),
    [tab],
  );
  const act = async (r: Row, action: "complete" | "cancel") => {
    if (action === "cancel" && !(await confirm({ title: "Cancel this follow-up?", message: r.distributorName, confirmLabel: "Cancel follow-up", danger: true }))) return;
    // It leaves the list at once, and comes back if the server refuses.
    await run(() => list.optimistic(changeRow(r.id, null), () => eco.followupAction(r.id, action)), action === "complete" ? "Follow-up done" : "Follow-up cancelled");
  };
  return (
    <>
      <PageHeader
        title="Follow-ups"
        subtitle={can(viewer, "visits.assign") ? "Your team's follow-ups. Overdue ones first." : "Your follow-ups. Overdue ones first."}
        actions={<Button variant="primary" icon={<Plus size={16} />} onClick={() => setCreating(true)}>New follow-up</Button>}
      />
      <div className="card">
        <div className="toolbar">
          <Tabs value={tab} onChange={(t) => (setTab(t), list.setPage(1))} items={[{ value: "due", label: "Due & overdue" }, { value: "pending", label: "All pending" }, { value: "done", label: "Done" }, { value: "cancelled", label: "Cancelled" }]} />
        </div>
        <DataTable
          state={list}
          empty={tab === "due" ? "Nothing due. Well done." : tab === "pending" ? "No follow-ups waiting" : `No ${tab} follow-ups`}
          emptyIcon={<CalendarCheck size={28} />}
          emptyAction={tab === "pending" && <Button icon={<Plus size={16} />} onClick={() => setCreating(true)}>New follow-up</Button>}
          columns={[
            { key: "dueDate", label: "Due", render: (r) => <span className={r.status === "pending" && r.dueDate < todayIn() ? "danger-text" : ""}>{inDate(r.dueDate)}</span> },
            { key: "distributorName", label: "Distributor" },
            { key: "employeeName", label: "Employee" },
            { key: "source", label: "From", render: (r) => words(r.source) },
            { key: "notes", label: "Notes", render: (r) => r.notes || "—" },
            { key: "status", label: "Status", render: (r) => <StatusBadge status={r.status} /> },
            {
              key: "actions",
              label: "",
              render: (r) =>
                r.status === "pending" && (
                  <div className="row-actions">
                    <Button size="sm" variant="success" icon={<Check size={14} />} onClick={() => act(r, "complete")}>Done</Button>
                    <Button size="sm" variant="ghost" icon={<X size={14} />} aria-label="Cancel" onClick={() => act(r, "cancel")} />
                  </div>
                ),
            },
          ]}
        />
      </div>
      {creating && <FollowupModal onClose={() => setCreating(false)} onSaved={() => (setCreating(false), list.reload(true))} />}
    </>
  );
}

function DistributorPicker({ value, onChange }: { value: string; onChange: (id: string) => void }) {
  const d = useAsync(() => eco.distributors({ limit: 100, active: true, sort: "firmName", order: "asc" }), []);
  return (
    <Field label="Distributor" required>
      {(id) => (
        <select id={id} value={value} onChange={(e) => onChange(e.target.value)}>
          <option value="">Choose…</option>
          {(d.data?.items ?? []).map((x) => <option key={x.id} value={x.id}>{x.firmName}</option>)}
        </select>
      )}
    </Field>
  );
}

function EmployeePicker({ value, onChange }: { value: string; onChange: (id: string) => void }) {
  const e = useAsync(() => eco.employees({ limit: 100, active: true, sort: "name", order: "asc" }), []);
  const staff = (e.data?.items ?? []).filter((x) => ["tele_sales", "field_sales", "sales_manager"].includes(x.role));
  return (
    <Field label="Employee" required>
      {(id) => (
        <select id={id} value={value} onChange={(ev) => onChange(ev.target.value)}>
          <option value="">Choose…</option>
          {staff.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
        </select>
      )}
    </Field>
  );
}

export function FollowupModal({ distributor, onClose, onSaved }: { distributor?: Row; onClose: () => void; onSaved: () => void }) {
  const viewer = useViewer();
  const needsEmployee = !viewer.employeeId;
  const [distributorId, setDistributorId] = useState(distributor?.id ?? "");
  const [employeeId, setEmployeeId] = useState(distributor?.assignedExecutiveId ?? "");
  const [dueDate, setDueDate] = useState(todayIn());
  const [notes, setNotes] = useState("");
  const [source, setSource] = useState<"call" | "visit">("call");
  const calls = useAsync(() => (distributorId ? eco.calls({ distributorId, limit: 5 }) : Promise.resolve(null)), [distributorId]);
  const visits = useAsync(() => (distributorId ? eco.visits({ distributorId, limit: 5 }) : Promise.resolve(null)), [distributorId]);
  const [linkId, setLinkId] = useState("");
  const { busy, run } = useAction();
  const links = source === "call" ? calls : visits;
  const options = links.data?.items ?? [];

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const link = linkId || options[0]?.id;
    await run(async () => {
      await eco.createFollowup({
        distributorId,
        dueDate,
        source,
        ...(needsEmployee ? { employeeId } : {}),
        ...(source === "call" ? { callLogId: link } : { visitId: link }),
        ...(notes.trim() ? { notes: notes.trim() } : {}),
      });
      onSaved();
    }, "Follow-up added");
  };

  return (
    <Modal title={distributor ? `Follow-up · ${distributor.firmName}` : "New follow-up"} onClose={onClose} footer={<><Button onClick={onClose}>Cancel</Button><Button variant="primary" type="submit" form="followup-form" busy={busy} disabled={!distributorId || (needsEmployee && !employeeId) || !options.length}>Save</Button></>}>
      <form id="followup-form" className="form" onSubmit={submit}>
        {!distributor && <DistributorPicker value={distributorId} onChange={(v) => (setDistributorId(v), setLinkId(""))} />}
        {needsEmployee && <EmployeePicker value={employeeId} onChange={setEmployeeId} />}
        <div className="grid-2">
          <Field label="Follows up on" required>
            {(id) => (
              <select id={id} value={source} onChange={(e) => (setSource(e.target.value as "call" | "visit"), setLinkId(""))}>
                <option value="call">A call</option>
                <option value="visit">A visit</option>
              </select>
            )}
          </Field>
          <Field label={source === "call" ? "Call" : "Visit"} required hint={distributorId && !links.loading && !options.length ? `No ${source} with this distributor yet. Log one first.` : undefined}>
            {(id) => (
              <select id={id} value={linkId} onChange={(e) => setLinkId(e.target.value)} disabled={!options.length}>
                {options.map((o) => <option key={o.id} value={o.id}>{source === "call" ? `${inDateTime(o.calledAt)} · ${o.outcome ?? words(o.direction)}` : `${inDate(o.visitDate)} · ${words(o.status)}`}</option>)}
              </select>
            )}
          </Field>
        </div>
        <Field label="Due date" required>{(id) => <input id={id} type="date" min={todayIn()} value={dueDate} onChange={(e) => setDueDate(e.target.value)} />}</Field>
        <Field label="Notes">{(id) => <textarea id={id} rows={2} maxLength={1000} value={notes} onChange={(e) => setNotes(e.target.value)} />}</Field>
      </form>
    </Modal>
  );
}

// ── Call log ────────────────────────────────────────────────────────────────────

export function CallLogs() {
  const [creating, setCreating] = useState(false);
  const [direction, setDirection] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const list = usePaged((page) => eco.calls({ page, limit: 20, direction, from, to }), [direction, from, to]);
  return (
    <>
      <PageHeader title="Call log" subtitle="Incoming and outgoing distributor calls. No recordings." actions={<Button variant="primary" icon={<PhoneCall size={16} />} onClick={() => setCreating(true)}>Log a call</Button>} />
      <div className="card">
        <div className="toolbar">
          <div className="filters">
            <select value={direction} onChange={(e) => (setDirection(e.target.value), list.setPage(1))} aria-label="Direction">
              <option value="">In and out</option>
              <option value="in">Incoming</option>
              <option value="out">Outgoing</option>
            </select>
            <input type="date" aria-label="From" value={from} onChange={(e) => (setFrom(e.target.value), list.setPage(1))} />
            <input type="date" aria-label="To" value={to} onChange={(e) => (setTo(e.target.value), list.setPage(1))} />
          </div>
        </div>
        <DataTable
          state={list}
          filtered={Boolean(direction || from || to)}
          empty="No calls logged yet"
          emptyIcon={<PhoneCall size={28} />}
          emptyAction={<Button icon={<PhoneCall size={16} />} onClick={() => setCreating(true)}>Log a call</Button>}
          columns={[
            { key: "calledAt", label: "When", render: (r) => inDateTime(r.calledAt) },
            { key: "distributorName", label: "Distributor" },
            { key: "employeeName", label: "Employee" },
            { key: "direction", label: "Direction", render: (r) => (r.direction === "in" ? "Incoming" : "Outgoing") },
            { key: "outcome", label: "Outcome", render: (r) => r.outcome || "—" },
            { key: "notes", label: "Notes", render: (r) => r.notes || "—" },
            { key: "nextFollowupDate", label: "Next follow-up", render: (r) => inDate(r.nextFollowupDate) },
          ]}
        />
      </div>
      {creating && <CallModal onClose={() => setCreating(false)} onSaved={() => (setCreating(false), list.reload(true))} />}
    </>
  );
}

export function CallModal({ distributor, onClose, onSaved }: { distributor?: Row; onClose: () => void; onSaved: () => void }) {
  const viewer = useViewer();
  const needsEmployee = !viewer.employeeId;
  const [f, setF] = useState({ distributorId: distributor?.id ?? "", employeeId: distributor?.assignedExecutiveId ?? "", direction: "out", outcome: "", notes: "", nextFollowupDate: "" });
  const { busy, run } = useAction();
  const set = (k: keyof typeof f, v: string) => setF((x) => ({ ...x, [k]: v }));
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const body = Object.fromEntries(Object.entries(f).filter(([k, v]) => (k !== "employeeId" || needsEmployee) && v.trim()));
    await run(async () => (await eco.createCall(body), onSaved()), "Call logged");
  };
  return (
    <Modal title={distributor ? `Call · ${distributor.firmName}` : "Log a call"} onClose={onClose} footer={<><Button onClick={onClose}>Cancel</Button><Button variant="primary" type="submit" form="call-form" busy={busy} disabled={!f.distributorId || (needsEmployee && !f.employeeId)}>Save</Button></>}>
      <form id="call-form" className="form" onSubmit={submit}>
        {!distributor && <DistributorPicker value={f.distributorId} onChange={(v) => set("distributorId", v)} />}
        {needsEmployee && <EmployeePicker value={f.employeeId} onChange={(v) => set("employeeId", v)} />}
        <div className="grid-2">
          <Field label="Direction" required>
            {(id) => (
              <select id={id} value={f.direction} onChange={(e) => set("direction", e.target.value)}>
                <option value="out">Outgoing</option>
                <option value="in">Incoming</option>
              </select>
            )}
          </Field>
          <Field label="Outcome">
            {(id) => (
              <select id={id} value={f.outcome} onChange={(e) => set("outcome", e.target.value)}>
                <option value="">—</option>
                {["Interested", "Order expected", "Call back later", "Not reachable", "Not interested", "Complaint"].map((o) => <option key={o}>{o}</option>)}
              </select>
            )}
          </Field>
        </div>
        <Field label="Discussion notes">{(id) => <textarea id={id} rows={3} maxLength={2000} value={f.notes} onChange={(e) => set("notes", e.target.value)} />}</Field>
        <Field label="Next follow-up" hint="Creates a follow-up for you on that day.">{(id) => <input id={id} type="date" min={todayIn()} value={f.nextFollowupDate} onChange={(e) => set("nextFollowupDate", e.target.value)} />}</Field>
      </form>
    </Modal>
  );
}
