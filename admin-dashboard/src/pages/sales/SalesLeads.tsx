import { useState, type FormEvent } from "react";
import { useNavigate, useSearchParams } from "react-router-dom";
import { BarChart3, CalendarCheck, CheckCircle2, ClipboardList, Clock, PieChart, Plus, UserCheck, UserPlus, Wrench } from "lucide-react";
import { eco, type Row } from "../../eco/api";
import { can, hasMod, ROLE_NAMES } from "../../eco/access";
import { CategoryBars, Donut, ECO_COLORS } from "../../eco/charts";
import { inDateTime, todayIn, words } from "../../eco/format";
import { DataTable, StatusBadge, useAction, usePaged } from "../../eco/ui";
import { useViewer } from "../../eco/viewer";
import { Kpi, Panel } from "../../eco/widgets";
import { Badge, Button, ErrorBox, Field, Modal, PageHeader, SearchBox } from "../../components/ui";
import { PincodeField } from "../../components/PincodeField";
import { useAsync } from "../../hooks";
import { fillAddress, fullAddress, pinOf, withPin } from "../../pincode";

const STATUSES = ["pending", "approved", "converted", "rejected"] as const;
const INTERESTS = ["Interested", "Follow-up Required", "Not Interested"] as const;
const SERVICE_CATEGORIES = [
  "inverter_not_working",
  "inverter_error_code",
  "inverter_power_or_charging",
  "battery_not_charging",
  "battery_low_backup",
  "battery_discharge_or_not_working",
  "other_inverter_battery",
] as const;

const STATUS_COLORS: Record<string, string> = {
  pending: ECO_COLORS.orange,
  approved: ECO_COLORS.blueBright,
  converted: ECO_COLORS.green,
  rejected: ECO_COLORS.red,
};

/** Sales & distributor leads: generate leads, assign to a sales agent, and escalate service requests to Support Manager. */
export default function SalesLeads() {
  const viewer = useViewer();
  const navigate = useNavigate();
  const [params, setParams] = useSearchParams();
  const canCreate = can(viewer, "leads.create");
  const canAssign = can(viewer, "leads.assign");
  const canRaiseService = can(viewer, "complaints.raise") && hasMod(viewer, "service");
  const canSeeComplaints = can(viewer, "complaints.view");

  const [status, setStatus] = useState("");
  const [interest, setInterest] = useState("");
  const [assignedAgentId, setAssignedAgentId] = useState("");
  const [term, setTerm] = useState("");
  const [creating, setCreating] = useState(Boolean(params.get("new")) && canCreate);
  const [assigning, setAssigning] = useState<Row | null>(null);
  const [servicing, setServicing] = useState<Row | null>(null);
  const [forwarding, setForwarding] = useState<Row | null>(null);
  const [statusModal, setStatusModal] = useState<Row | null>(null);
  const canForwardFollowup = can(viewer, "followups.manage");

  const agents = useAsync(() => eco.salesLeadAgents().catch(() => []), []);
  const list = usePaged(
    (page) => eco.salesLeads({ page, limit: 20, status, interest, assignedAgentId, search: term, sort: "createdAt", order: "desc" }),
    [status, interest, assignedAgentId, term],
  );

  const summary = (list.data?.summary as Row | undefined) ?? null;
  const total = Number(summary?.total ?? list.data?.meta?.total ?? 0);
  const assigned = Number(summary?.assigned ?? 0);
  const unassigned = Number(summary?.unassigned ?? 0);
  const pending = Number(summary?.pending ?? 0);
  const serviceRequested = Number(summary?.serviceRequested ?? 0);

  const statusParts = ((summary?.byStatus as Row[] | undefined) ?? []).map((s) => ({
    key: String(s.key),
    label: words(String(s.key)),
    value: Number(s.n) || 0,
    color: STATUS_COLORS[String(s.key)] ?? ECO_COLORS.gray,
  }));
  const interestBars = ((summary?.byInterest as Row[] | undefined) ?? []).map((i) => ({
    key: String(i.key),
    label: String(i.key),
    value: Number(i.n) || 0,
  }));

  return (
    <>
      <PageHeader
        title="Leads"
        subtitle="Generate distributor or prospect leads, assign a sales agent, and send service cases to the Support Manager to assign a field engineer."
        actions={
          canCreate && (
            <Button variant="primary" icon={<Plus size={16} />} onClick={() => setCreating(true)}>
              Generate lead
            </Button>
          )
        }
      />

      <div className="kpi-grid kpi-grid-4">
        <Kpi icon={<ClipboardList size={22} />} tone="blue" label="Total leads" value={list.data ? total : "—"} hint={summary ? `${summary.converted ?? 0} converted` : "\u00a0"} />
        <Kpi icon={<UserCheck size={22} />} tone="violet" label="Assigned to sales" value={list.data ? assigned : "—"} hint={summary ? `${unassigned} unassigned` : "\u00a0"} />
        <Kpi icon={<Clock size={22} />} tone="orange" label="Pending" value={list.data ? pending : "—"} />
        <Kpi icon={<Wrench size={22} />} tone="green" label="Service requests" value={list.data ? serviceRequested : "—"} hint="for Support Manager" />
      </div>

      <div className="dash-grid">
        <Panel title="Leads by status" icon={<PieChart size={18} />}>
          <Donut loading={!list.data} parts={statusParts} center={total} centerLabel="Leads" empty="No leads yet." />
        </Panel>
        <Panel title="Leads by interest" icon={<BarChart3 size={18} />}>
          <CategoryBars loading={!list.data} items={interestBars} />
        </Panel>
        <Panel title="Assignment coverage" icon={<UserPlus size={18} />}>
          <Donut
            loading={!list.data}
            center={total}
            centerLabel="Leads"
            empty="No leads yet."
            parts={[
              { key: "assigned", label: "Sales agent assigned", value: assigned, color: ECO_COLORS.green },
              { key: "unassigned", label: "Unassigned", value: unassigned, color: ECO_COLORS.gray },
            ]}
          />
        </Panel>
      </div>

      <div className="card">
        <div className="toolbar">
          <div className="filters">
            <SearchBox placeholder="Lead, distributor, phone, agent…" value={term} onSearch={(t) => (setTerm(t), list.setPage(1))} />
            <select value={status} onChange={(e) => (setStatus(e.target.value), list.setPage(1))} aria-label="Status">
              <option value="">All statuses</option>
              {STATUSES.map((s) => (
                <option key={s} value={s}>{words(s)}</option>
              ))}
            </select>
            <select value={interest} onChange={(e) => (setInterest(e.target.value), list.setPage(1))} aria-label="Interest">
              <option value="">All interests</option>
              {INTERESTS.map((i) => (
                <option key={i} value={i}>{i}</option>
              ))}
            </select>
            <select value={assignedAgentId} onChange={(e) => (setAssignedAgentId(e.target.value), list.setPage(1))} aria-label="Sales agent">
              <option value="">All sales agents</option>
              {(agents.data ?? []).map((a) => (
                <option key={a.id} value={a.id}>{a.name}</option>
              ))}
            </select>
          </div>
        </div>
        <DataTable
          state={list}
          filtered={Boolean(term || status || interest || assignedAgentId)}
          empty="No leads yet"
          emptyIcon={<ClipboardList size={28} />}
          emptyHint={canCreate ? "Create one and assign it to a sales agent." : "Leads assigned to you appear here."}
          emptyAction={canCreate && <Button variant="primary" icon={<Plus size={16} />} onClick={() => setCreating(true)}>Generate lead</Button>}
          columns={[
            {
              key: "name",
              label: "Lead",
              render: (r) => (
                <>
                  <div className="cell-title">{r.name}</div>
                  <div className="cell-sub">
                    {[r.contact?.personName, r.contact?.phone, r.location?.city].filter(Boolean).join(" · ") || inDateTime(r.createdAt)}
                  </div>
                </>
              ),
            },
            {
              key: "distributorName",
              label: "Distributor",
              render: (r) =>
                r.distributorName ? (
                  <>
                    <div>{r.distributorName}</div>
                    <div className="cell-sub mono">{r.distributorCode}</div>
                  </>
                ) : (
                  <span className="muted">Direct lead</span>
                ),
            },
            {
              key: "interest",
              label: "Interest & notes",
              render: (r) => (
                <>
                  <Badge tone={r.interest === "Interested" ? "green" : r.interest === "Not Interested" ? "red" : "amber"}>{r.interest || "Interested"}</Badge>
                  {r.notes && <div className="cell-sub">{r.notes}</div>}
                </>
              ),
            },
            {
              key: "assignedAgentName",
              label: "Sales agent",
              render: (r) =>
                r.assignedAgentName ? (
                  <>
                    <div>{r.assignedAgentName}</div>
                    <div className="cell-sub mono">{r.assignedAgentCode}</div>
                  </>
                ) : (
                  <Badge>Unassigned</Badge>
                ),
            },
            {
              key: "complaintNo",
              label: "Service & engineer",
              render: (r) =>
                r.complaintNo ? (
                  <div className="cell-sub">
                    {canSeeComplaints ? (
                      <Button size="sm" onClick={() => navigate(`/complaints/${r.complaintId}`)}>{r.complaintNo}</Button>
                    ) : (
                      <span className="mono">{r.complaintNo}</span>
                    )}
                    <div>{r.serviceEngineerName ? `Engineer: ${r.serviceEngineerName}` : "Awaiting Support Manager"}</div>
                  </div>
                ) : (
                  <span className="muted">—</span>
                ),
            },
            { key: "status", label: "Status", render: (r) => <StatusBadge status={r.status} /> },
            {
              key: "actions",
              label: "",
              render: (r) => (
                <div className="row-actions">
                  {canAssign && (
                    <Button size="sm" icon={<UserPlus size={14} />} onClick={() => setAssigning(r)}>
                      {r.assignedAgentId ? "Reassign" : "Assign agent"}
                    </Button>
                  )}
                  {canForwardFollowup && r.distributorId && (
                    <Button size="sm" icon={<CalendarCheck size={14} />} onClick={() => setForwarding(r)}>
                      Forward follow-up
                    </Button>
                  )}
                  {!r.complaintId && canRaiseService && (
                    <Button size="sm" icon={<Wrench size={14} />} onClick={() => setServicing(r)}>
                      Service request
                    </Button>
                  )}
                  <Button size="sm" icon={<CheckCircle2 size={14} />} onClick={() => setStatusModal(r)}>
                    Status
                  </Button>
                </div>
              ),
            },
          ]}
        />
      </div>

      {creating && (
        <GenerateLeadModal
          onClose={() => (setCreating(false), params.get("new") && setParams({}, { replace: true }))}
          onSaved={() => {
            setCreating(false);
            if (params.get("new")) setParams({}, { replace: true });
            list.reload(true);
          }}
        />
      )}
      {assigning && (
        <AssignLeadAgentModal
          lead={assigning}
          agents={agents.data ?? []}
          onClose={() => setAssigning(null)}
          onSaved={() => (setAssigning(null), list.reload(true))}
        />
      )}
      {servicing && (
        <RaiseServiceModal
          lead={servicing}
          onClose={() => setServicing(null)}
          onSaved={() => (setServicing(null), list.reload(true))}
        />
      )}
      {statusModal && (
        <LeadStatusModal
          lead={statusModal}
          onClose={() => setStatusModal(null)}
          onSaved={() => (setStatusModal(null), list.reload(true))}
        />
      )}
      {forwarding && (
        <ForwardFollowupModal
          lead={forwarding}
          agents={agents.data ?? []}
          onClose={() => setForwarding(null)}
          onSaved={() => (setForwarding(null), list.reload(true))}
        />
      )}
    </>
  );
}

/** Generate a new lead (optionally linked to a distributor) and assign it to a sales agent. */
export function GenerateLeadModal({
  distributor,
  onClose,
  onSaved,
}: {
  distributor?: Row;
  onClose: () => void;
  onSaved: (lead: Row) => void;
}) {
  const distributors = useAsync(() => (distributor ? Promise.resolve(null) : eco.distributors({ limit: 100, active: true, sort: "firmName", order: "asc" }).catch(() => null)), [distributor?.id]);
  const agents = useAsync(() => eco.salesLeadAgents().catch(() => []), []);
  const [f, setF] = useState({
    distributorId: distributor?.id ?? "",
    name: distributor?.firmName ?? "",
    contactPerson: distributor?.contactPerson ?? "",
    mobile: distributor?.mobile ?? "",
    city: distributor?.city ?? "",
    state: distributor?.state ?? "",
    pin: distributor?.pin ?? "",
    address: distributor?.address ?? "",
    interest: "Interested",
    assignedAgentId: distributor?.assignedExecutiveId ?? "",
    notes: "",
  });
  const [error, setError] = useState("");
  const { busy, run } = useAction();
  const set = (k: keyof typeof f, v: string) => setF((x) => ({ ...x, [k]: v }));

  const pickDistributor = (id: string) => {
    const picked = (distributors.data?.items ?? []).find((d) => d.id === id);
    if (!picked) return set("distributorId", "");
    setF((x) => ({
      ...x,
      distributorId: id,
      name: x.name || picked.firmName || "",
      contactPerson: picked.contactPerson || x.contactPerson,
      mobile: picked.mobile || x.mobile,
      city: picked.city || x.city,
      state: picked.state || x.state,
      pin: picked.pin || x.pin,
      address: picked.address || x.address,
      assignedAgentId: x.assignedAgentId || picked.assignedExecutiveId || "",
    }));
  };

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!f.distributorId && !f.name.trim()) return setError("Enter a lead name or choose a distributor.");
    if (f.mobile.trim() && !/^[6-9]\d{9}$/.test(f.mobile.replace(/\D/g, "").slice(-10))) return setError("Enter a valid 10-digit mobile number.");
    setError("");
    const address = withPin(f.address, f.pin);
    const body: Row = {
      ...(f.distributorId ? { distributorId: f.distributorId } : {}),
      ...(f.name.trim() ? { name: f.name.trim() } : {}),
      ...(f.contactPerson.trim() ? { contactPerson: f.contactPerson.trim() } : {}),
      ...(f.mobile.trim() ? { mobile: f.mobile.trim() } : {}),
      ...(f.city.trim() ? { city: f.city.trim() } : {}),
      ...(f.state.trim() ? { state: f.state.trim() } : {}),
      ...(address ? { address } : {}),
      interest: f.interest,
      ...(f.assignedAgentId ? { assignedAgentId: f.assignedAgentId } : {}),
      ...(f.notes.trim() ? { notes: f.notes.trim() } : {}),
    };
    await run(async () => onSaved(await eco.createSalesLead(body)), "Lead generated");
  };

  return (
    <Modal
      title={distributor ? `Generate lead · ${distributor.firmName}` : "Generate lead"}
      onClose={onClose}
      wide
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" type="submit" form="generate-lead-form" busy={busy}>Generate lead</Button>
        </>
      }
    >
      <form id="generate-lead-form" className="form" onSubmit={submit}>
        {!distributor && (
          <Field label="Distributor (optional)">
            {(id) => (
              <select id={id} value={f.distributorId} onChange={(e) => pickDistributor(e.target.value)}>
                <option value="">— Direct prospect / customer —</option>
                {(distributors.data?.items ?? []).map((d) => (
                  <option key={d.id} value={d.id}>{d.firmName}{d.city ? ` (${d.city})` : ""}</option>
                ))}
              </select>
            )}
          </Field>
        )}
        <div className="grid-2">
          <Field label="Lead / firm name" required={!f.distributorId}>
            {(id) => <input id={id} maxLength={160} value={f.name} onChange={(e) => set("name", e.target.value)} />}
          </Field>
          <Field label="Contact person">
            {(id) => <input id={id} maxLength={120} value={f.contactPerson} onChange={(e) => set("contactPerson", e.target.value)} />}
          </Field>
          <Field label="Mobile">
            {(id) => <input id={id} inputMode="numeric" value={f.mobile} onChange={(e) => set("mobile", e.target.value)} />}
          </Field>
          <Field label="Assign sales agent">
            {(id) => (
              <select id={id} value={f.assignedAgentId} onChange={(e) => set("assignedAgentId", e.target.value)}>
                <option value="">— Assign later —</option>
                {(agents.data ?? []).map((a) => (
                  <option key={a.id} value={a.id}>{a.name} ({ROLE_NAMES[a.role as keyof typeof ROLE_NAMES] ?? a.role})</option>
                ))}
              </select>
            )}
          </Field>
          <PincodeField
            className="span-2"
            value={f.pin}
            onChange={(v) => set("pin", v)}
            onPlace={(p, before) => setF((x) => ({ ...x, city: p.district, state: p.state, address: fillAddress(x.address, before ? fullAddress(before) : "", fullAddress(p)) }))}
          />
          <Field label="City">{(id) => <input id={id} maxLength={80} value={f.city} onChange={(e) => set("city", e.target.value)} />}</Field>
          <Field label="State">{(id) => <input id={id} maxLength={80} value={f.state} onChange={(e) => set("state", e.target.value)} />}</Field>
        </div>
        <Field label="Address">{(id) => <textarea id={id} rows={2} maxLength={300} value={f.address} onChange={(e) => set("address", e.target.value)} />}</Field>
        <Field label="Interest">
          {(id) => (
            <select id={id} value={f.interest} onChange={(e) => set("interest", e.target.value)}>
              {INTERESTS.map((i) => <option key={i} value={i}>{i}</option>)}
            </select>
          )}
        </Field>
        <Field label="Requirement / notes">
          {(id) => <textarea id={id} rows={2} maxLength={2000} placeholder="Requirement, visit/call follow-up or service notes…" value={f.notes} onChange={(e) => set("notes", e.target.value)} />}
        </Field>
        {error && <ErrorBox error={error} />}
      </form>
    </Modal>
  );
}

function AssignLeadAgentModal({ lead, agents, onClose, onSaved }: { lead: Row; agents: Row[]; onClose: () => void; onSaved: () => void }) {
  const [employeeId, setEmployeeId] = useState(lead.assignedAgentId ?? "");
  const [notes, setNotes] = useState("");
  const { busy, run } = useAction();
  return (
    <Modal
      title={`Assign sales agent · ${lead.name}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" busy={busy} disabled={!employeeId} onClick={() => run(async () => (await eco.assignSalesLead(lead.id, employeeId, notes.trim() || undefined), onSaved()), "Sales agent assigned")}>
            Assign agent
          </Button>
        </>
      }
    >
      <div className="form">
        <Field label="Sales agent" required>
          {(id) => (
            <select id={id} value={employeeId} onChange={(e) => setEmployeeId(e.target.value)}>
              <option value="">Choose sales agent…</option>
              {agents.map((a) => (
                <option key={a.id} value={a.id}>{a.name} ({ROLE_NAMES[a.role as keyof typeof ROLE_NAMES] ?? a.role})</option>
              ))}
            </select>
          )}
        </Field>
        <Field label="Assignment note">
          {(id) => <textarea id={id} rows={2} maxLength={500} value={notes} onChange={(e) => setNotes(e.target.value)} placeholder="Instructions for the sales agent…" />}
        </Field>
      </div>
    </Modal>
  );
}

function RaiseServiceModal({ lead, onClose, onSaved }: { lead: Row; onClose: () => void; onSaved: () => void }) {
  const [f, setF] = useState({
    customerName: String(lead.contact?.personName || lead.name || ""),
    mobile: String(lead.contact?.phone || ""),
    pin: pinOf(lead.location?.address),
    // The city and state are added only when the address does not name them already.
    serviceAddress: [lead.location?.city, lead.location?.state].reduce<string>(
      (text, part) => (part && !text.toLowerCase().includes(String(part).toLowerCase()) ? [text, part].filter(Boolean).join(", ") : text),
      String(lead.location?.address ?? ""),
    ),
    productCategory: "inverter" as "inverter" | "battery",
    model: "",
    serialNo: "",
    category: "other_inverter_battery",
    description: String(lead.notes || ""),
  });
  const [error, setError] = useState("");
  const { busy, run } = useAction();
  const set = (k: keyof typeof f, v: string) => setF((x) => ({ ...x, [k]: v }));

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!/^[6-9]\d{9}$/.test(f.mobile.replace(/\D/g, "").slice(-10))) return setError("Enter a valid 10-digit customer mobile number.");
    if (!f.serviceAddress.trim()) return setError("Service address is required.");
    if (!f.model.trim()) return setError("Product model is required.");
    if (!f.description.trim()) return setError("Issue description is required.");
    setError("");
    await run(async () => {
      const r = await eco.raiseLeadServiceComplaint(lead.id, {
        customerName: f.customerName.trim() || undefined,
        mobile: f.mobile.trim(),
        serviceAddress: withPin(f.serviceAddress, f.pin),
        productCategory: f.productCategory,
        model: f.model.trim(),
        ...(f.serialNo.trim() ? { serialNo: f.serialNo.trim() } : {}),
        category: f.category,
        description: f.description.trim(),
      });
      onSaved();
      return r;
    }, "Sent to Support Manager to assign Field Engineer");
  };

  return (
    <Modal
      title={`Send to Service · ${lead.name}`}
      onClose={onClose}
      wide
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" type="submit" form="raise-service-form" busy={busy}>Create complaint for Support</Button>
        </>
      }
    >
      <form id="raise-service-form" className="form" onSubmit={submit}>
        <p className="muted small">Creates an open ticket in Service → Complaints so the Support Manager can assign a Field Service Engineer.</p>
        <div className="grid-2">
          <Field label="Customer / contact name" required>{(id) => <input id={id} required value={f.customerName} onChange={(e) => set("customerName", e.target.value)} />}</Field>
          <Field label="Mobile" required>{(id) => <input id={id} required inputMode="numeric" value={f.mobile} onChange={(e) => set("mobile", e.target.value)} />}</Field>
          <Field label="Product category" required>
            {(id) => (
              <select id={id} value={f.productCategory} onChange={(e) => set("productCategory", e.target.value as "inverter" | "battery")}>
                <option value="inverter">Inverter</option>
                <option value="battery">Battery</option>
              </select>
            )}
          </Field>
          <Field label="Product model" required>{(id) => <input id={id} required maxLength={80} placeholder="e.g. Pure Sine 1100VA" value={f.model} onChange={(e) => set("model", e.target.value)} />}</Field>
          <Field label="Serial no. (optional)">{(id) => <input id={id} maxLength={80} placeholder="Auto-generated if blank" value={f.serialNo} onChange={(e) => set("serialNo", e.target.value)} />}</Field>
          <Field label="Issue category" required>
            {(id) => (
              <select id={id} value={f.category} onChange={(e) => set("category", e.target.value)}>
                {SERVICE_CATEGORIES.map((c) => <option key={c} value={c}>{words(c)}</option>)}
              </select>
            )}
          </Field>
        </div>
        <PincodeField
          value={f.pin}
          onChange={(v) => set("pin", v)}
          onPlace={(p, before) => setF((x) => ({ ...x, serviceAddress: fillAddress(x.serviceAddress, before ? fullAddress(before) : "", fullAddress(p)) }))}
        />
        <Field label="Service address" required>{(id) => <input id={id} required maxLength={300} value={f.serviceAddress} onChange={(e) => set("serviceAddress", e.target.value)} />}</Field>
        <Field label="Issue description" required>{(id) => <textarea id={id} required rows={2} maxLength={2000} value={f.description} onChange={(e) => set("description", e.target.value)} />}</Field>
        {error && <ErrorBox error={error} />}
      </form>
    </Modal>
  );
}

function LeadStatusModal({ lead, onClose, onSaved }: { lead: Row; onClose: () => void; onSaved: () => void }) {
  const [status, setStatus] = useState<string>(lead.status ?? "pending");
  const [notes, setNotes] = useState("");
  const { busy, run } = useAction();
  return (
    <Modal
      title={`Update lead status · ${lead.name}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" busy={busy} onClick={() => run(async () => (await eco.updateSalesLeadStatus(lead.id, status, notes.trim() || undefined), onSaved()), "Lead status updated")}>Save</Button>
        </>
      }
    >
      <div className="form">
        <Field label="Status">
          {(id) => (
            <select id={id} value={status} onChange={(e) => setStatus(e.target.value)}>
              {STATUSES.map((s) => <option key={s} value={s}>{words(s)}</option>)}
            </select>
          )}
        </Field>
        <Field label="Notes (optional)">{(id) => <textarea id={id} rows={2} maxLength={500} value={notes} onChange={(e) => setNotes(e.target.value)} />}</Field>
      </div>
    </Modal>
  );
}

function ForwardFollowupModal({ lead, agents, onClose, onSaved }: { lead: Row; agents: Row[]; onClose: () => void; onSaved: () => void }) {
  const manager = agents.find((a) => a.role === "sales_manager");
  const [employeeId, setEmployeeId] = useState<string>(manager?.id ?? lead.assignedAgentId ?? "");
  const [dueDate, setDueDate] = useState(todayIn());
  const [notes, setNotes] = useState(String(lead.notes || `Follow up on ${lead.name}`));
  const { busy, run } = useAction();

  return (
    <Modal
      title={`Forward for follow-up · ${lead.name}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button
            variant="primary"
            busy={busy}
            disabled={!dueDate}
            onClick={() =>
              run(async () => {
                await eco.createFollowup({
                  distributorId: lead.distributorId,
                  source: "lead",
                  leadId: lead.id,
                  dueDate,
                  ...(employeeId ? { employeeId } : {}),
                  ...(notes.trim() ? { notes: notes.trim() } : {}),
                });
                onSaved();
              }, "Forwarded for follow-up")
            }
          >
            Forward follow-up
          </Button>
        </>
      }
    >
      <div className="form">
        <Field label="Forward to (Sales Manager / Agent)">
          {(id) => (
            <select id={id} value={employeeId} onChange={(e) => setEmployeeId(e.target.value)}>
              <option value="">Myself</option>
              {agents.map((a) => (
                <option key={a.id} value={a.id}>
                  {a.name} ({ROLE_NAMES[a.role as keyof typeof ROLE_NAMES] ?? a.role})
                </option>
              ))}
            </select>
          )}
        </Field>
        <Field label="Follow-up date" required>
          {(id) => <input id={id} type="date" min={todayIn()} value={dueDate} onChange={(e) => setDueDate(e.target.value)} />}
        </Field>
        <Field label="Follow-up notes">
          {(id) => <textarea id={id} rows={2} maxLength={1000} value={notes} onChange={(e) => setNotes(e.target.value)} />}
        </Field>
      </div>
    </Modal>
  );
}
