import { useState, type FormEvent } from "react";
import { Activity, Ban, CheckCircle2, Download, PhoneCall, Plus, RefreshCw, ShieldAlert, TrendingUp, Upload, Users } from "lucide-react";
import { apiDownload } from "../../api";
import { eco, type Row } from "../../eco/api";
import { can } from "../../eco/access";
import { inDateTime, words } from "../../eco/format";
import { DataTable, StatusBadge, usePaged } from "../../eco/ui";
import { useViewer } from "../../eco/viewer";
import { Kpi } from "../../eco/widgets";
import { Button, ErrorBox, Field, Modal, PageHeader, Spinner, useFeedback } from "../../components/ui";
import { useAsync } from "../../hooks";

function formatDuration(sec: unknown): string {
  const s = Number(sec) || 0;
  if (s <= 0) return "—";
  const m = Math.floor(s / 60);
  const rem = s % 60;
  return m > 0 ? `${m}m ${rem}s` : `${rem}s`;
}

export default function Dialer() {
  const viewer = useViewer();
  const canManage = can(viewer, "dialer.manage");
  const { toast } = useFeedback();
  const [tab, setTab] = useState<"campaigns" | "leads" | "calls" | "pipeline" | "presence" | "dnc">("campaigns");

  const summary = useAsync(() => eco.dialerSummary(), []);
  const campaigns = useAsync(() => eco.dialerCampaigns(), []);
  const dnc = useAsync(() => (canManage ? eco.dialerDnc() : Promise.resolve([])), [canManage]);
  const presence = useAsync(() => (canManage ? eco.dialerPresence() : Promise.resolve([])), [canManage]);
  const pipelines = useAsync(() => eco.dialerPipelines(), []);
  const opportunities = useAsync(() => eco.dialerOpportunities(), []);
  const agents = useAsync(() => (canManage ? eco.salesLeadAgents() : Promise.resolve([])), [canManage]);

  const [campaignFilter, setCampaignFilter] = useState("");
  const [statusFilter, setStatusFilter] = useState("");
  const leads = usePaged(
    (page) => eco.dialerLeads({ page, campaignId: campaignFilter || undefined, status: statusFilter || undefined }),
    [campaignFilter, statusFilter],
  );
  const calls = usePaged((page) => eco.dialerCalls({ page, campaignId: campaignFilter || undefined }), [campaignFilter]);

  const [selectedLeadIds, setSelectedLeadIds] = useState<string[]>([]);
  const [showNewCampaign, setShowNewCampaign] = useState(false);
  const [showImport, setShowImport] = useState(false);
  const [showAssign, setShowAssign] = useState(false);
  const [showAddDnc, setShowAddDnc] = useState(false);

  // New campaign state
  const [campName, setCampName] = useState("");
  const [campPurpose, setCampPurpose] = useState("sales");
  const [campStart, setCampStart] = useState("09:00");
  const [campEnd, setCampEnd] = useState("20:00");
  const [campMask, setCampMask] = useState(true);
  const [campSeq, setCampSeq] = useState(false);
  const [campRec, setCampRec] = useState(false);
  const [showNewOpp, setShowNewOpp] = useState(false);
  const [oppTitle, setOppTitle] = useState("");
  const [oppAmount, setOppAmount] = useState("0");

  // Import state (CSV lines: name,phone,city,category)
  const [importCampId, setImportCampId] = useState("");
  const [importText, setImportText] = useState("");

  // Assign state
  const [assignMode, setAssignMode] = useState<"round_robin" | "manual">("round_robin");
  const [assignEmpIds, setAssignEmpIds] = useState<string[]>([]);

  // DNC state
  const [dncPhone, setDncPhone] = useState("");
  const [dncReason, setDncReason] = useState("");

  const reloadAll = () => {
    summary.reload();
    campaigns.reload();
    leads.reload();
    calls.reload();
    opportunities.reload();
    if (canManage) {
      dnc.reload();
      presence.reload();
    }
  };

  async function onExportCsv() {
    try {
      await apiDownload("/v1/dialer/calls/export", { campaignId: campaignFilter || undefined }, "dialer-calls.csv");
    } catch (err) {
      toast(err instanceof Error ? err.message : "Export failed", "error");
    }
  }

  async function onCreateOpportunity(e: FormEvent) {
    e.preventDefault();
    const pipelineId = pipelines.data?.[0]?.id;
    if (!pipelineId) return toast("No pipeline found", "error");
    try {
      await eco.createDialerOpportunity({
        pipelineId,
        title: oppTitle.trim(),
        amount: Number(oppAmount) || 0,
      });
      toast("Opportunity added.");
      setShowNewOpp(false);
      setOppTitle("");
      setOppAmount("0");
      opportunities.reload();
    } catch (err) {
      toast(err instanceof Error ? err.message : "Failed to create opportunity", "error");
    }
  }

  async function onCreateCampaign(e: FormEvent) {
    e.preventDefault();
    try {
      await eco.createDialerCampaign({
        name: campName.trim(),
        purpose: campPurpose,
        callWindowStart: campStart,
        callWindowEnd: campEnd,
        maskNumbers: campMask,
        enableSequentialDial: campSeq,
        enableRecording: campRec,
      });
      toast("Campaign created.");
      setShowNewCampaign(false);
      setCampName("");
      reloadAll();
    } catch (err) {
      toast(err instanceof Error ? err.message : "Failed to create campaign", "error");
    }
  }

  async function onToggleCampaign(c: Row) {
    const next = c.status === "active" ? "paused" : "active";
    try {
      await eco.updateDialerCampaign(String(c.id), { status: next });
      toast(`Campaign ${next}.`);
      reloadAll();
    } catch (err) {
      toast(err instanceof Error ? err.message : "Failed to update campaign", "error");
    }
  }

  async function onImportLeads(e: FormEvent) {
    e.preventDefault();
    const targetCamp = importCampId || (campaigns.data?.[0]?.id ? String(campaigns.data[0].id) : "");
    if (!targetCamp) return toast("Select a campaign first", "error");
    const rows = importText
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter(Boolean)
      .map((line) => {
        const [name, phone, city, category] = line.split(",").map((s) => s?.trim() ?? "");
        return { name, phone, ...(city ? { city } : {}), ...(category ? { category } : {}) };
      })
      .filter((r) => r.name && r.phone);

    if (!rows.length) return toast("Paste at least one valid row: Name, Phone", "error");
    try {
      const res = (await eco.importDialerLeads({ campaignId: targetCamp, leads: rows })) as Row;
      toast(`Imported ${res.inserted} leads (${res.skipped} duplicates skipped).`);
      setShowImport(false);
      setImportText("");
      reloadAll();
    } catch (err) {
      toast(err instanceof Error ? err.message : "Import failed", "error");
    }
  }

  async function onAssignLeads(e: FormEvent) {
    e.preventDefault();
    if (!selectedLeadIds.length || !assignEmpIds.length) {
      return toast("Select leads and at least one executive", "error");
    }
    try {
      const res = (await eco.assignDialerLeads({
        leadIds: selectedLeadIds,
        mode: assignMode,
        employeeIds: assignEmpIds,
      })) as Row;
      toast(`Assigned ${res.assigned} leads.`);
      setSelectedLeadIds([]);
      setShowAssign(false);
      reloadAll();
    } catch (err) {
      toast(err instanceof Error ? err.message : "Assignment failed", "error");
    }
  }

  async function onAddDnc(e: FormEvent) {
    e.preventDefault();
    try {
      await eco.addDialerDnc({ phone: dncPhone.trim(), reason: dncReason.trim() || undefined });
      toast("Number added to DNC list.");
      setShowAddDnc(false);
      setDncPhone("");
      setDncReason("");
      reloadAll();
    } catch (err) {
      toast(err instanceof Error ? err.message : "Failed to add DNC", "error");
    }
  }

  const s = summary.data ?? {};

  return (
    <>
      <PageHeader
        title="Sales Dialer"
        subtitle="Manage calling campaigns, lead queues, DNC suppression and call attempt logs."
        actions={
          <div style={{ display: "flex", gap: 8 }}>
            <Button variant="secondary" onClick={reloadAll}><RefreshCw size={15} /> Refresh</Button>
            {canManage && <Button variant="secondary" onClick={() => setShowImport(true)}><Upload size={15} /> Import leads</Button>}
            {canManage && <Button variant="primary" onClick={() => setShowNewCampaign(true)}><Plus size={15} /> New campaign</Button>}
          </div>
        }
      />

      {summary.error && <ErrorBox error={summary.error} onRetry={summary.reload} />}

      <div className="kpi-grid kpi-grid-4">
        <Kpi icon={<PhoneCall size={22} />} tone="blue" label="Total calls" value={s.totalCalls ?? 0} hint={`${s.todayCalls ?? 0} today`} />
        <Kpi icon={<CheckCircle2 size={22} />} tone="green" label="Connected rate" value={`${s.connectionRate ?? 0}%`} hint={`${s.connectedCalls ?? 0} connected`} />
        <Kpi icon={<Users size={22} />} tone="violet" label="Active campaigns" value={s.activeCampaigns ?? 0} hint={`${formatDuration(s.talkTimeSec)} talk time`} />
        <Kpi icon={<ShieldAlert size={22} />} tone="red" label="DNC suppressed" value={s.dncCount ?? 0} hint={`${s.unknownCalls ?? 0} unknown outcome`} />
      </div>

      <div style={{ display: "flex", gap: 8, marginBottom: 14, flexWrap: "wrap" }}>
        <Button variant={tab === "campaigns" ? "primary" : "secondary"} onClick={() => setTab("campaigns")}>Campaigns</Button>
        <Button variant={tab === "leads" ? "primary" : "secondary"} onClick={() => setTab("leads")}>Dialer Leads</Button>
        <Button variant={tab === "calls" ? "primary" : "secondary"} onClick={() => setTab("calls")}>Call Attempts</Button>
        <Button variant={tab === "pipeline" ? "primary" : "secondary"} onClick={() => setTab("pipeline")}><TrendingUp size={15} /> Pipeline</Button>
        {canManage && <Button variant={tab === "presence" ? "primary" : "secondary"} onClick={() => setTab("presence")}><Activity size={15} /> Live Presence</Button>}
        {canManage && <Button variant={tab === "dnc" ? "primary" : "secondary"} onClick={() => setTab("dnc")}>DNC List</Button>}
      </div>

      {tab === "campaigns" && (
        <div className="card">
          {!campaigns.data ? (
            <Spinner />
          ) : !campaigns.data.length ? (
            <p className="muted">No dialer campaigns yet. Create one to start importing and assigning leads.</p>
          ) : (
            <div className="table-wrap">
              <table className="table">
                <thead>
                  <tr>
                    <th>Campaign</th>
                    <th>Purpose</th>
                    <th>Window (IST)</th>
                    <th>Masking</th>
                    <th className="num">Leads</th>
                    <th className="num">Calls</th>
                    <th>Status</th>
                    {canManage && <th />}
                  </tr>
                </thead>
                <tbody>
                  {campaigns.data.map((c) => (
                    <tr key={String(c.id)}>
                      <td><strong>{String(c.name)}</strong></td>
                      <td>{words(String(c.purpose))}</td>
                      <td>{String(c.callWindowStart)} – {String(c.callWindowEnd)}</td>
                      <td>{c.maskNumbers ? "Masked" : "Visible"}</td>
                      <td className="num">{Number(c.leadCount ?? 0)}</td>
                      <td className="num">{Number(c.callCount ?? 0)}</td>
                      <td><StatusBadge status={c.status} /></td>
                      {canManage && (
                        <td className="num">
                          <Button variant="secondary" size="sm" onClick={() => onToggleCampaign(c)}>
                            {c.status === "active" ? "Pause" : "Resume"}
                          </Button>
                        </td>
                      )}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      )}

      {tab === "leads" && (
        <div className="card">
          <div style={{ display: "flex", gap: 10, flexWrap: "wrap", marginBottom: 12, alignItems: "center" }}>
            <select className="input" style={{ width: 220 }} value={campaignFilter} onChange={(e) => setCampaignFilter(e.target.value)}>
              <option value="">All campaigns</option>
              {(campaigns.data ?? []).map((c) => (
                <option key={String(c.id)} value={String(c.id)}>{String(c.name)}</option>
              ))}
            </select>
            <select className="input" style={{ width: 180 }} value={statusFilter} onChange={(e) => setStatusFilter(e.target.value)}>
              <option value="">All statuses</option>
              {["new", "queued", "attempted", "connected", "followup", "converted", "dnc", "closed"].map((st) => (
                <option key={st} value={st}>{words(st)}</option>
              ))}
            </select>
            {canManage && selectedLeadIds.length > 0 && (
              <Button variant="primary" onClick={() => setShowAssign(true)}>Assign {selectedLeadIds.length} selected</Button>
            )}
          </div>
          <DataTable
            state={leads}
            empty="No dialer leads found."
            columns={[
              ...(canManage
                ? [
                    {
                      key: "sel",
                      label: "",
                      render: (r: Row) => (
                        <input
                          type="checkbox"
                          checked={selectedLeadIds.includes(String(r.id))}
                          onChange={(e) =>
                            setSelectedLeadIds((prev) =>
                              e.target.checked ? [...prev, String(r.id)] : prev.filter((x) => x !== String(r.id)),
                            )
                          }
                        />
                      ),
                    },
                  ]
                : []),
              { key: "name", label: "Lead", render: (r) => <><strong>{String(r.name)}</strong><div className="muted">{String(r.phoneMasked)}</div></> },
              { key: "campaignName", label: "Campaign", render: (r) => String(r.campaignName ?? "—") },
              { key: "assignedEmployeeName", label: "Assigned to", render: (r) => String(r.assignedEmployeeName ?? "Unassigned") },
              { key: "attemptCount", label: "Attempts", className: "num", render: (r) => Number(r.attemptCount ?? 0) },
              { key: "status", label: "Status", render: (r) => <StatusBadge status={r.status} /> },
              { key: "lastDisposition", label: "Last disposition", render: (r) => (r.lastDisposition ? words(String(r.lastDisposition)) : "—") },
            ]}
          />
        </div>
      )}

      {tab === "calls" && (
        <div className="card">
          {canManage && (
            <div style={{ display: "flex", justifyContent: "flex-end", marginBottom: 10 }}>
              <Button variant="secondary" onClick={onExportCsv}><Download size={15} /> Export CSV</Button>
            </div>
          )}
          <DataTable
            state={calls}
            empty="No dialer call attempts recorded yet."
            columns={[
              { key: "startedAt", label: "Time", render: (r) => inDateTime(String(r.startedAt)) },
              { key: "employeeName", label: "Agent", render: (r) => String(r.employeeName ?? "—") },
              { key: "leadName", label: "Lead / Number", render: (r) => <><strong>{String(r.leadName ?? "Manual dial")}</strong><div className="muted">{String(r.phoneMasked)}</div></> },
              { key: "technicalResult", label: "Tech result", render: (r) => (r.technicalResult ? words(String(r.technicalResult)) : "—") },
              { key: "dispositionCode", label: "Disposition", render: (r) => (r.dispositionCode ? <StatusBadge status={r.dispositionCode} /> : "Pending") },
              { key: "durationSec", label: "Duration", className: "num", render: (r) => formatDuration(r.durationSec) },
              { key: "notes", label: "Notes", render: (r) => String(r.notes ?? "—") },
            ]}
          />
        </div>
      )}

      {tab === "pipeline" && (
        <div className="card">
          <div style={{ display: "flex", justifyContent: "space-between", marginBottom: 12 }}>
            <p className="muted">Track qualified opportunities from dialer calls across stages.</p>
            <Button variant="primary" onClick={() => setShowNewOpp(true)}><Plus size={15} /> New opportunity</Button>
          </div>
          {!opportunities.data ? (
            <Spinner />
          ) : !opportunities.data.length ? (
            <p className="muted">No opportunities yet.</p>
          ) : (
            <div className="table-wrap">
              <table className="table">
                <thead><tr><th>Opportunity</th><th>Stage</th><th className="num">Amount</th><th>Owner</th><th>Status</th><th /></tr></thead>
                <tbody>
                  {opportunities.data.map((o) => (
                    <tr key={String(o.id)}>
                      <td><strong>{String(o.title)}</strong>{o.leadName ? <div className="muted">{String(o.leadName)}</div> : null}</td>
                      <td>{words(String(o.stageCode))}</td>
                      <td className="num">{String(o.currency ?? "INR")} {Number(o.amount ?? 0).toLocaleString()}</td>
                      <td>{String(o.ownerName ?? "—")}</td>
                      <td><StatusBadge status={o.status} /></td>
                      <td className="num">
                        {o.status === "open" && (
                          <div style={{ display: "flex", gap: 6, justifyContent: "flex-end" }}>
                            <Button size="sm" variant="secondary" onClick={async () => { await eco.updateDialerOpportunityStage(String(o.id), { stageCode: "won", status: "won" }); toast("Marked Won"); opportunities.reload(); }}>Won</Button>
                            <Button size="sm" variant="secondary" onClick={async () => { await eco.updateDialerOpportunityStage(String(o.id), { stageCode: "lost", status: "lost" }); toast("Marked Lost"); opportunities.reload(); }}>Lost</Button>
                          </div>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      )}

      {tab === "presence" && canManage && (
        <div className="card">
          {!presence.data ? (
            <Spinner />
          ) : !presence.data.length ? (
            <p className="muted">No agent heartbeats recorded yet.</p>
          ) : (
            <div className="table-wrap">
              <table className="table">
                <thead><tr><th>Executive</th><th>Status</th><th>Last heartbeat</th></tr></thead>
                <tbody>
                  {presence.data.map((p) => (
                    <tr key={String(p.employeeId)}>
                      <td><strong>{String(p.employeeName)}</strong></td>
                      <td><StatusBadge status={p.isStale ? "offline" : p.status} /></td>
                      <td>{inDateTime(String(p.lastHeartbeatAt))}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      )}

      {tab === "dnc" && canManage && (
        <div className="card">
          <div style={{ display: "flex", justifyContent: "space-between", marginBottom: 12 }}>
            <p className="muted">Suppressed numbers cannot be authorized for outbound calls.</p>
            <Button variant="primary" onClick={() => setShowAddDnc(true)}><Ban size={15} /> Add DNC number</Button>
          </div>
          {!dnc.data ? (
            <Spinner />
          ) : !dnc.data.length ? (
            <p className="muted">No numbers in DNC list.</p>
          ) : (
            <div className="table-wrap">
              <table className="table">
                <thead><tr><th>Phone</th><th>Reason</th><th>Source</th><th>Added</th><th /></tr></thead>
                <tbody>
                  {dnc.data.map((row) => (
                    <tr key={String(row.id)}>
                      <td><strong>{String(row.phone)}</strong></td>
                      <td>{String(row.reason ?? "—")}</td>
                      <td>{words(String(row.source))}</td>
                      <td>{inDateTime(String(row.createdAt))}</td>
                      <td className="num">
                        <Button
                          variant="secondary"
                          size="sm"
                          onClick={async () => {
                            await eco.removeDialerDnc(String(row.id));
                            toast("Removed from DNC.");
                            reloadAll();
                          }}
                        >
                          Remove
                        </Button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      )}

      {showNewCampaign && (
        <Modal title="New dialer campaign" onClose={() => setShowNewCampaign(false)}>
          <form onSubmit={onCreateCampaign}>
            <Field label="Campaign name" required>{(id) => <input id={id} className="input" required value={campName} onChange={(e) => setCampName(e.target.value)} placeholder="e.g. Solar Q1 Follow-up" />}</Field>
            <Field label="Purpose">
              {(id) => (
                <select id={id} className="input" value={campPurpose} onChange={(e) => setCampPurpose(e.target.value)}>
                  <option value="sales">Sales</option>
                  <option value="followup">Follow-up</option>
                  <option value="service">Service</option>
                  <option value="survey">Survey</option>
                </select>
              )}
            </Field>
            <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
              <Field label="Window start (IST)">{(id) => <input id={id} className="input" value={campStart} onChange={(e) => setCampStart(e.target.value)} />}</Field>
              <Field label="Window end (IST)">{(id) => <input id={id} className="input" value={campEnd} onChange={(e) => setCampEnd(e.target.value)} />}</Field>
            </div>
            <label style={{ display: "flex", gap: 8, alignItems: "center", margin: "8px 0 8px" }}>
              <input type="checkbox" checked={campMask} onChange={(e) => setCampMask(e.target.checked)} />
              <span>Mask phone numbers in agent UI</span>
            </label>
            <label style={{ display: "flex", gap: 8, alignItems: "center", margin: "4px 0 8px" }}>
              <input type="checkbox" checked={campSeq} onChange={(e) => setCampSeq(e.target.checked)} />
              <span>Enable sequential auto-dial (4s countdown)</span>
            </label>
            <label style={{ display: "flex", gap: 8, alignItems: "center", margin: "4px 0 16px" }}>
              <input type="checkbox" checked={campRec} onChange={(e) => setCampRec(e.target.checked)} />
              <span>Enable consent-gated recording</span>
            </label>
            <div className="modal-actions">
              <Button variant="secondary" type="button" onClick={() => setShowNewCampaign(false)}>Cancel</Button>
              <Button variant="primary" type="submit">Create campaign</Button>
            </div>
          </form>
        </Modal>
      )}

      {showImport && (
        <Modal title="Import dialer leads" onClose={() => setShowImport(false)}>
          <form onSubmit={onImportLeads}>
            <Field label="Campaign">
              {(id) => (
                <select id={id} className="input" value={importCampId || (campaigns.data?.[0]?.id ? String(campaigns.data[0].id) : "")} onChange={(e) => setImportCampId(e.target.value)}>
                  {(campaigns.data ?? []).map((c) => (
                    <option key={String(c.id)} value={String(c.id)}>{String(c.name)}</option>
                  ))}
                </select>
              )}
            </Field>
            <Field label="Paste CSV lines (Name, Phone, City, Category)">
              {(id) => <textarea id={id} className="input" rows={6} value={importText} onChange={(e) => setImportText(e.target.value)} placeholder={"Rajesh Kumar, 9876543210, Noida, Solar\nAnita Sharma, 9811122233, Delhi, Inverter"} />}
            </Field>
            <div className="modal-actions">
              <Button variant="secondary" type="button" onClick={() => setShowImport(false)}>Cancel</Button>
              <Button variant="primary" type="submit">Import leads</Button>
            </div>
          </form>
        </Modal>
      )}

      {showAssign && (
        <Modal title={`Assign ${selectedLeadIds.length} leads`} onClose={() => setShowAssign(false)}>
          <form onSubmit={onAssignLeads}>
            <Field label="Assignment mode">
              {(id) => (
                <select id={id} className="input" value={assignMode} onChange={(e) => setAssignMode(e.target.value as "round_robin" | "manual")}>
                  <option value="round_robin">Round-robin across selected agents</option>
                  <option value="manual">Assign all to first selected agent</option>
                </select>
              )}
            </Field>
            <Field label="Select executives">
              {(id) => (
                <div id={id} style={{ maxHeight: 180, overflowY: "auto", border: "1px solid var(--border)", borderRadius: 8, padding: 8 }}>
                  {(agents.data ?? []).map((a) => (
                    <label key={String(a.id)} style={{ display: "flex", gap: 8, padding: "4px 0" }}>
                      <input
                        type="checkbox"
                        checked={assignEmpIds.includes(String(a.id))}
                        onChange={(e) =>
                          setAssignEmpIds((prev) =>
                            e.target.checked ? [...prev, String(a.id)] : prev.filter((x) => x !== String(a.id)),
                          )
                        }
                      />
                      <span>{String(a.name)} ({words(String(a.role ?? ""))})</span>
                    </label>
                  ))}
                </div>
              )}
            </Field>
            <div className="modal-actions">
              <Button variant="secondary" type="button" onClick={() => setShowAssign(false)}>Cancel</Button>
              <Button variant="primary" type="submit">Assign leads</Button>
            </div>
          </form>
        </Modal>
      )}

      {showAddDnc && (
        <Modal title="Add Do-Not-Contact number" onClose={() => setShowAddDnc(false)}>
          <form onSubmit={onAddDnc}>
            <Field label="Phone number" required>{(id) => <input id={id} className="input" required value={dncPhone} onChange={(e) => setDncPhone(e.target.value)} placeholder="9876543210" />}</Field>
            <Field label="Reason">{(id) => <input id={id} className="input" value={dncReason} onChange={(e) => setDncReason(e.target.value)} placeholder="Customer opted out" />}</Field>
            <div className="modal-actions">
              <Button variant="secondary" type="button" onClick={() => setShowAddDnc(false)}>Cancel</Button>
              <Button variant="primary" type="submit">Add to DNC</Button>
            </div>
          </form>
        </Modal>
      )}

      {showNewOpp && (
        <Modal title="New opportunity" onClose={() => setShowNewOpp(false)}>
          <form onSubmit={onCreateOpportunity}>
            <Field label="Title" required>{(id) => <input id={id} className="input" required value={oppTitle} onChange={(e) => setOppTitle(e.target.value)} placeholder="e.g. 5kW Solar Inverter Deal" />}</Field>
            <Field label="Amount (INR)" required>{(id) => <input id={id} className="input" type="number" min="0" required value={oppAmount} onChange={(e) => setOppAmount(e.target.value)} />}</Field>
            <div className="modal-actions">
              <Button variant="secondary" type="button" onClick={() => setShowNewOpp(false)}>Cancel</Button>
              <Button variant="primary" type="submit">Create opportunity</Button>
            </div>
          </form>
        </Modal>
      )}
    </>
  );
}
