import { useState, type FormEvent } from "react";
import { Link, useNavigate, useParams } from "react-router-dom";
import { ArrowLeft, ArrowRightLeft, Ban, CheckCircle2, Clock, PackageX, Pencil, PieChart, RotateCcw, Search, Send, TrendingUp, Truck } from "lucide-react";
import { eco, type Row } from "../../eco/api";
import { can } from "../../eco/access";
import { Donut, ECO_COLORS, TrendChart } from "../../eco/charts";
import { inDate, inDateTime, todayIn } from "../../eco/format";
import { DataTable, KV, ReasonModal, StatusBadge, Timeline, useAction, usePaged } from "../../eco/ui";
import { useViewer } from "../../eco/viewer";
import { Kpi, Panel } from "../../eco/widgets";
import { Button, ErrorBox, Field, Modal, PageHeader, Spinner, Tabs } from "../../components/ui";
import { useAsync, useDebounced } from "../../hooks";

type StatusTab = "" | "pending" | "dispatched" | "delivered" | "rejected" | "cancelled";

export const SHIPMENT_LABEL: Record<string, string> = { pending: "Pending dispatch", dispatched: "Dispatched", delivered: "Delivered", rejected: "Rejected", cancelled: "Cancelled" };
const shipmentBadge = (status: unknown) => <StatusBadge status={status} label={SHIPMENT_LABEL[String(status)]} />;

const ACTION_TEXT: Record<string, string> = { created: "Sent to logistics", dispatched: "Dispatched", updated: "Dispatch details updated", delivered: "Delivered", rejected: "Rejected", redispatch: "Sent for dispatch again", transferred: "Transferred", cancelled: "Cancelled" };

/** Last 14 days, one point a day (days without dispatches are 0). */
function last14(trend: Row[]) {
  const by = new Map(trend.map((t) => [String(t.day), Number(t.dispatched) || 0]));
  const out: Row[] = [];
  const now = new Date();
  for (let i = 13; i >= 0; i--) {
    const d = new Date(now.getTime() - i * 86_400_000).toLocaleDateString("en-CA", { timeZone: "Asia/Kolkata" });
    out.push({ label: d.slice(8) + "/" + d.slice(5, 7), dispatched: by.get(d) ?? 0 });
  }
  return out;
}

/**
 * The logistics dashboard: every approved order is a shipment here. The team sees how many are
 * pending, dispatched, delivered, rejected or cancelled, and opens one to act on it.
 */
export default function Logistics() {
  const viewer = useViewer();
  const navigate = useNavigate();
  const isAdmin = viewer.role === "admin";
  const [status, setStatus] = useState<StatusTab>("");
  const [search, setSearch] = useState("");
  const [assignedTo, setAssignedTo] = useState("");
  const [mine, setMine] = useState(false);
  const term = useDebounced(search.trim());
  const summary = useAsync(() => eco.logisticsSummary(), []);
  const staff = useAsync(() => eco.logisticsStaff(), []);
  const awaiting = useAsync(() => (isAdmin ? eco.logisticsAwaiting() : Promise.resolve([] as Row[])), [isAdmin]);
  const list = usePaged((page) => eco.shipments({ page, limit: 20, status, search: term, assignedTo, mine: mine || undefined, sort: "createdAt", order: "desc" }), [status, term, assignedTo, mine]);
  const { busy, run } = useAction();
  const c = summary.data?.counts ?? {};
  const n = (k: string) => (summary.data ? (c[k] ?? 0) : "—");
  const reloadAll = () => (summary.reload(true), list.reload(true), awaiting.reload(true));

  return (
    <>
      <PageHeader title="Logistics" subtitle="Orders approved by the Super Admin arrive here. Dispatch them, record delivery or rejection, transfer to a colleague or cancel." />
      {summary.error && <ErrorBox error={summary.error} onRetry={() => summary.reload()} />}
      <div className="kpi-grid kpi-grid-4">
        <Kpi icon={<Clock size={22} />} tone="amber" label="Pending dispatch" value={n("pending")} hint={summary.data && c.mineOpen ? `${c.mineOpen} open with you` : "waiting to be sent"} />
        <Kpi icon={<Truck size={22} />} tone="blue" label="Dispatched" value={n("dispatched")} hint={summary.data ? `${c.overdue ?? 0} overdue · ${c.dispatchedToday ?? 0} sent today` : undefined} />
        <Kpi icon={<CheckCircle2 size={22} />} tone="green" label="Delivered" value={n("delivered")} hint={summary.data ? `${c.deliveredToday ?? 0} today` : undefined} />
        <Kpi icon={<PackageX size={22} />} tone="red" label="Rejected" value={n("rejected")} hint={summary.data ? `${c.cancelled ?? 0} cancelled` : undefined} />
      </div>
      <div className="dash-grid">
        <Panel title="Shipments by status" icon={<PieChart size={18} />}>
          <Donut
            centerLabel="Shipments"
            center={c.total ?? 0}
            parts={[
              { key: "pending", label: "Pending", value: c.pending ?? 0, color: ECO_COLORS.amber },
              { key: "dispatched", label: "Dispatched", value: c.dispatched ?? 0, color: ECO_COLORS.blueBright },
              { key: "delivered", label: "Delivered", value: c.delivered ?? 0, color: ECO_COLORS.green },
              { key: "rejected", label: "Rejected", value: c.rejected ?? 0, color: ECO_COLORS.red },
              { key: "cancelled", label: "Cancelled", value: c.cancelled ?? 0, color: ECO_COLORS.gray },
            ]}
            empty="No shipments yet."
          />
        </Panel>
        <Panel title="Dispatched, last 14 days" icon={<TrendingUp size={18} />} className="span-2">
          <TrendChart data={last14(summary.data?.trend ?? [])} bar={{ key: "dispatched", label: "Dispatched" }} />
        </Panel>
      </div>

      {isAdmin && (awaiting.data?.length ?? 0) > 0 && (
        <div className="card">
          <div className="card-head">
            <h2>Approved orders not in logistics</h2>
            <span className="muted small">Their last shipment was cancelled</span>
          </div>
          <div className="table-wrap">
            <table className="table">
              <thead>
                <tr><th>Order</th><th>Distributor</th><th>Approved</th><th /></tr>
              </thead>
              <tbody>
                {awaiting.data!.map((r) => (
                  <tr key={r.id}>
                    <td><Link to={`/purchase-requests/${r.id}`} className="mono">{r.requestNo}</Link></td>
                    <td>{r.distributorName}</td>
                    <td>{inDate(r.approvedAt)}</td>
                    <td className="num">
                      <Button size="sm" icon={<Send size={14} />} busy={busy} onClick={() => run(() => eco.createShipment(r.id).then(reloadAll), `${r.requestNo} sent to logistics`)}>
                        Send to logistics
                      </Button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}

      <div className="card">
        <Tabs
          value={status}
          onChange={(v) => (setStatus(v), list.setPage(1))}
          items={[
            { value: "", label: "All", count: summary.data ? c.total : undefined },
            { value: "pending", label: "Pending", count: summary.data ? c.pending : undefined },
            { value: "dispatched", label: "Dispatched", count: summary.data ? c.dispatched : undefined },
            { value: "delivered", label: "Delivered", count: summary.data ? c.delivered : undefined },
            { value: "rejected", label: "Rejected", count: summary.data ? c.rejected : undefined },
            { value: "cancelled", label: "Cancelled", count: summary.data ? c.cancelled : undefined },
          ]}
        />
        <div className="toolbar">
          <div className="filters">
            <div className="search">
              <Search size={16} />
              <input placeholder="Shipment, order, distributor, LR, vehicle…" value={search} onChange={(e) => (setSearch(e.target.value), list.setPage(1))} />
            </div>
            <select value={assignedTo} onChange={(e) => (setAssignedTo(e.target.value), list.setPage(1))} aria-label="Assigned to">
              <option value="">Everyone</option>
              {(staff.data ?? []).map((s) => (
                <option key={s.id} value={s.id}>{s.name}</option>
              ))}
            </select>
            {viewer.employeeId && (
              <label className="check">
                <input type="checkbox" checked={mine} onChange={(e) => (setMine(e.target.checked), list.setPage(1))} /> Only mine
              </label>
            )}
          </div>
        </div>
        <DataTable
          state={list}
          onRow={(r) => navigate(`/logistics/shipments/${r.id}`)}
          empty={term || status || assignedTo || mine ? "No shipments match" : "No shipments yet"}
          emptyHint={!term && !status ? "When the Super Admin approves an order, it appears here as pending dispatch." : undefined}
          columns={[
            { key: "shipmentNo", label: "Shipment", render: (r) => (<><div className="cell-title mono">{r.shipmentNo}</div><div className="cell-sub">Order {r.requestNo} · {inDate(r.createdAt)}</div></>) },
            { key: "distributorName", label: "Distributor", render: (r) => (<><div>{r.distributorName}</div><div className="cell-sub">{r.distributorCity || ""}</div></>) },
            { key: "totalQuantity", label: "Qty", className: "num", render: (r) => (<><div>{r.totalQuantity}</div><div className="cell-sub">{r.itemCount} item(s)</div></>) },
            { key: "assignedName", label: "Assigned", render: (r) => r.assignedName || <span className="muted">Not taken</span> },
            { key: "transport", label: "Transport", render: (r) => (r.vehicleNo || r.trackingNo ? (<><div>{r.vehicleNo || r.transporter || "—"}</div><div className="cell-sub">{r.trackingNo ? `LR ${r.trackingNo}` : ""}</div></>) : "—") },
            {
              key: "expectedDate",
              label: "Expected",
              render: (r) => (r.status === "delivered" ? <span className="cell-sub">Delivered {inDate(r.deliveredAt)}</span> : r.expectedDate ? <span className={r.status === "dispatched" && r.expectedDate < todayIn() ? "text-red" : undefined}>{inDate(r.expectedDate)}</span> : "—"),
            },
            { key: "status", label: "Status", render: (r) => shipmentBadge(r.status) },
          ]}
        />
      </div>
    </>
  );
}

/** One shipment: order, items, transport, history, and the actions its status allows. */
export function ShipmentDetail() {
  const { id = "" } = useParams();
  const viewer = useViewer();
  const shipment = useAsync(() => eco.shipment(id), [id]);
  const [dialog, setDialog] = useState<"dispatch" | "edit" | "deliver" | "reject" | "redispatch" | "transfer" | "cancel" | null>(null);
  const manage = can(viewer, "logistics.manage");
  const refresh = () => shipment.reload(true);

  if (shipment.error) return <ErrorBox error={shipment.error} onRetry={() => shipment.reload()} />;
  if (!shipment.data) return <Spinner />;
  const s = shipment.data;
  const open = ["pending", "dispatched", "rejected"].includes(s.status);
  const timeline = (s.logs as Row[]).map((l) => {
    const d = (l.details ?? {}) as Row;
    const extra =
      l.action === "transferred" ? `${d.fromName ?? "Nobody"} → ${d.toName}` : l.action === "dispatched" ? [d.transporter, d.vehicleNo, d.trackingNo && `LR ${d.trackingNo}`].filter(Boolean).join(" · ") : l.action === "delivered" ? `Received by ${d.receivedBy}` : "";
    return { at: l.at, status: l.toStatus, title: ACTION_TEXT[l.action] ?? l.action, sub: [l.actorName, extra, l.note].filter(Boolean).join(" · ") };
  });

  return (
    <>
      <Link to="/logistics" className="back-link"><ArrowLeft size={15} /> Logistics</Link>
      <div className="card">
        <div className="card-head">
          <div>
            <h2 className="mono">{s.shipmentNo}</h2>
            <div className="cell-sub">
              Order <Link to={`/purchase-requests/${s.requestId}`} className="mono">{s.requestNo}</Link> · approved {inDateTime(s.approvedAt)}{s.approvedByName ? ` by ${s.approvedByName}` : ""}
            </div>
          </div>
          {shipmentBadge(s.status)}
        </div>
        {manage && open && (
          <div className="row-actions wrap">
            {s.status === "pending" && <Button variant="primary" icon={<Truck size={15} />} onClick={() => setDialog("dispatch")}>Dispatch</Button>}
            {s.status === "dispatched" && <Button variant="success" icon={<CheckCircle2 size={15} />} onClick={() => setDialog("deliver")}>Mark delivered</Button>}
            {s.status === "dispatched" && <Button icon={<Pencil size={15} />} onClick={() => setDialog("edit")}>Edit dispatch details</Button>}
            {s.status === "rejected" && <Button variant="primary" icon={<RotateCcw size={15} />} onClick={() => setDialog("redispatch")}>Send again</Button>}
            <Button icon={<ArrowRightLeft size={15} />} onClick={() => setDialog("transfer")}>Transfer</Button>
            {s.status !== "rejected" && <Button variant="danger" icon={<PackageX size={15} />} onClick={() => setDialog("reject")}>Reject</Button>}
            <Button variant="ghost" icon={<Ban size={15} />} onClick={() => setDialog("cancel")}>Cancel shipment</Button>
          </div>
        )}
        {s.status === "rejected" && <p className="text-red">Rejected: {s.rejectionReason}</p>}
        {s.status === "cancelled" && <p className="muted">Cancelled {inDateTime(s.cancelledAt)}: {s.cancelReason}</p>}
      </div>

      <div className="two-col">
        <div className="card">
          <div className="card-head"><h2>Deliver to</h2></div>
          <KV
            items={[
              ["Distributor", <b>{s.distributorName}</b>],
              ["Code", s.distributorCode],
              ["Contact", s.distributorContact],
              ["Mobile", s.distributorMobile ? <a href={`tel:${s.distributorMobile}`}>{s.distributorMobile}</a> : null],
              ["Address", [s.distributorAddress, s.distributorCity, s.distributorState, s.distributorPin].filter(Boolean).join(", ")],
              ["Assigned to", s.assignedName ? `${s.assignedName}${s.assignedMobile ? ` · ${s.assignedMobile}` : ""}` : "Not taken yet"],
            ]}
          />
        </div>
        <div className="card">
          <div className="card-head"><h2>Transport</h2></div>
          <KV
            items={[
              ["Transporter", s.transporter],
              ["Vehicle", s.vehicleNo],
              ["Driver", [s.driverName, s.driverPhone].filter(Boolean).join(" · ")],
              ["LR / AWB", s.trackingNo ? <span className="mono">{s.trackingNo}</span> : null],
              ["Expected delivery", s.expectedDate ? inDate(s.expectedDate) : null],
              ["Dispatched", s.dispatchedAt ? inDateTime(s.dispatchedAt) : null],
              ["Delivered", s.deliveredAt ? `${inDateTime(s.deliveredAt)}${s.receivedBy ? ` · received by ${s.receivedBy}` : ""}` : null],
              ["Note", [s.dispatchNote, s.deliveryNote].filter(Boolean).join(" · ")],
            ]}
          />
        </div>
      </div>

      <div className="two-col">
        <div className="card">
          <div className="card-head"><h2>Items</h2></div>
          <div className="table-wrap">
            <table className="table">
              <thead><tr><th>Product</th><th>Model</th><th>SKU</th><th className="num">Qty</th></tr></thead>
              <tbody>
                {(s.items as Row[]).map((i) => (
                  <tr key={i.id}><td>{i.productSnapshot?.name}</td><td>{i.productSnapshot?.model}</td><td className="mono">{i.productSnapshot?.sku}</td><td className="num">{i.quantity}</td></tr>
                ))}
              </tbody>
            </table>
          </div>
          {s.requestRemarks && <p className="muted">Order remarks: {s.requestRemarks}</p>}
        </div>
        <div className="card">
          <div className="card-head"><h2>History</h2></div>
          <Timeline items={timeline} format={inDateTime} />
        </div>
      </div>

      {(dialog === "dispatch" || dialog === "edit") && <DispatchModal shipment={s} edit={dialog === "edit"} onClose={() => setDialog(null)} onDone={refresh} />}
      {dialog === "deliver" && <DeliverModal shipment={s} onClose={() => setDialog(null)} onDone={refresh} />}
      {dialog === "transfer" && <TransferModal shipment={s} onClose={() => setDialog(null)} onDone={refresh} />}
      {dialog === "reject" && (
        <ReasonModal
          title={`Reject ${s.shipmentNo}?`}
          message="For example: refused by the distributor, damaged in transit, wrong address. It can be sent again later."
          danger
          confirmLabel="Reject"
          onClose={() => setDialog(null)}
          onSubmit={(reason) => eco.shipmentAction(s.id, "reject", { reason }).then(refresh)}
        />
      )}
      {dialog === "cancel" && (
        <ReasonModal
          title={`Cancel ${s.shipmentNo}?`}
          message="The shipment stops here. The Super Admin can send the order to logistics again later."
          danger
          confirmLabel="Cancel shipment"
          onClose={() => setDialog(null)}
          onSubmit={(reason) => eco.shipmentAction(s.id, "cancel", { reason }).then(refresh)}
        />
      )}
      {dialog === "redispatch" && (
        <ReasonModal
          title={`Send ${s.shipmentNo} again?`}
          message="It goes back to pending dispatch, ready to be dispatched again."
          label="Note"
          optional
          confirmLabel="Send again"
          onClose={() => setDialog(null)}
          onSubmit={(note) => eco.shipmentAction(s.id, "redispatch", note ? { note } : {}).then(refresh)}
        />
      )}
    </>
  );
}

function DispatchModal({ shipment, edit, onClose, onDone }: { shipment: Row; edit: boolean; onClose: () => void; onDone: () => void }) {
  const [f, setF] = useState({
    transporter: shipment.transporter ?? "",
    vehicleNo: shipment.vehicleNo ?? "",
    driverName: shipment.driverName ?? "",
    driverPhone: shipment.driverPhone ?? "",
    trackingNo: shipment.trackingNo ?? "",
    expectedDate: shipment.expectedDate ?? "",
    note: "",
  });
  const [error, setError] = useState("");
  const { busy, run } = useAction();
  const set = (k: keyof typeof f, v: string) => setF((x) => ({ ...x, [k]: v }));
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setError("");
    if (!f.transporter.trim() && !f.vehicleNo.trim() && !f.trackingNo.trim()) return setError("Enter the transporter, vehicle number or LR/AWB number.");
    if (f.driverPhone && !/^[6-9]\d{9}$/.test(f.driverPhone.trim())) return setError("Driver phone must be a 10-digit mobile number.");
    const body = Object.fromEntries(Object.entries(f).map(([k, v]) => [k, v.trim()]).filter(([, v]) => v !== ""));
    if (await run(() => (edit ? eco.updateDispatch(shipment.id, body) : eco.shipmentAction(shipment.id, "dispatch", body)), edit ? "Dispatch details updated" : "Shipment dispatched")) {
      onClose();
      onDone();
    }
  };
  return (
    <Modal
      title={edit ? `Edit dispatch: ${shipment.shipmentNo}` : `Dispatch ${shipment.shipmentNo}`}
      onClose={onClose}
      wide
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" type="submit" form="dispatch-form" busy={busy} icon={<Truck size={15} />}>{edit ? "Save" : "Dispatch"}</Button>
        </>
      }
    >
      <form id="dispatch-form" className="form" onSubmit={submit}>
        <div className="grid-2">
          <Field label="Transporter">{(id) => <input id={id} maxLength={120} value={f.transporter} onChange={(e) => set("transporter", e.target.value)} placeholder="e.g. VRL Logistics, own vehicle" autoFocus />}</Field>
          <Field label="Vehicle number">{(id) => <input id={id} maxLength={20} value={f.vehicleNo} onChange={(e) => set("vehicleNo", e.target.value.toUpperCase())} placeholder="MH12AB1234" />}</Field>
          <Field label="Driver name">{(id) => <input id={id} maxLength={80} value={f.driverName} onChange={(e) => set("driverName", e.target.value)} />}</Field>
          <Field label="Driver phone">{(id) => <input id={id} inputMode="numeric" maxLength={10} value={f.driverPhone} onChange={(e) => set("driverPhone", e.target.value.replace(/\D/g, ""))} />}</Field>
          <Field label="LR / AWB / docket number">{(id) => <input id={id} maxLength={60} value={f.trackingNo} onChange={(e) => set("trackingNo", e.target.value)} />}</Field>
          <Field label="Expected delivery date">{(id) => <input id={id} type="date" min={todayIn()} value={f.expectedDate} onChange={(e) => set("expectedDate", e.target.value)} />}</Field>
        </div>
        <Field label="Note">{(id) => <textarea id={id} rows={2} maxLength={500} value={f.note} onChange={(e) => set("note", e.target.value)} />}</Field>
        {!edit && <p className="muted small">The distributor is told the order is on its way.</p>}
        {error && <ErrorBox error={error} />}
      </form>
    </Modal>
  );
}

function DeliverModal({ shipment, onClose, onDone }: { shipment: Row; onClose: () => void; onDone: () => void }) {
  const [receivedBy, setReceivedBy] = useState("");
  const [note, setNote] = useState("");
  const { busy, run } = useAction();
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (await run(() => eco.shipmentAction(shipment.id, "deliver", { receivedBy: receivedBy.trim(), ...(note.trim() ? { note: note.trim() } : {}) }), "Marked delivered")) {
      onClose();
      onDone();
    }
  };
  return (
    <Modal
      title={`Delivered: ${shipment.shipmentNo}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="success" type="submit" form="deliver-form" busy={busy} icon={<CheckCircle2 size={15} />}>Mark delivered</Button>
        </>
      }
    >
      <form id="deliver-form" className="form" onSubmit={submit}>
        <Field label="Received by" required hint="Name of the person who took the delivery.">
          {(id) => <input id={id} required maxLength={120} value={receivedBy} onChange={(e) => setReceivedBy(e.target.value)} autoFocus />}
        </Field>
        <Field label="Note">{(id) => <textarea id={id} rows={2} maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} />}</Field>
      </form>
    </Modal>
  );
}

function TransferModal({ shipment, onClose, onDone }: { shipment: Row; onClose: () => void; onDone: () => void }) {
  const staff = useAsync(() => eco.logisticsStaff(), []);
  const [to, setTo] = useState("");
  const [note, setNote] = useState("");
  const { busy, run } = useAction();
  const people = (staff.data ?? []).filter((p) => p.id !== shipment.assignedTo);
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!to) return;
    if (await run(() => eco.shipmentAction(shipment.id, "transfer", { employeeId: to, ...(note.trim() ? { note: note.trim() } : {}) }), "Shipment transferred")) {
      onClose();
      onDone();
    }
  };
  return (
    <Modal
      title={`Transfer ${shipment.shipmentNo}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" type="submit" form="transfer-form" busy={busy} disabled={!to} icon={<ArrowRightLeft size={15} />}>Transfer</Button>
        </>
      }
    >
      <form id="transfer-form" className="form" onSubmit={submit}>
        <p className="muted small">Now with: <b>{shipment.assignedName || "nobody"}</b>. The new person is notified.</p>
        {staff.error ? (
          <ErrorBox error={staff.error} />
        ) : !staff.data ? (
          <Spinner />
        ) : !people.length ? (
          <p className="muted">Nobody else is in the logistics team. Add an employee with the Logistics role first.</p>
        ) : (
          <Field label="Transfer to" required>
            {(id) => (
              <select id={id} required value={to} onChange={(e) => setTo(e.target.value)}>
                <option value="">Choose a person…</option>
                {people.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.name} ({p.roleName}) · {p.openShipments} open
                  </option>
                ))}
              </select>
            )}
          </Field>
        )}
        <Field label="Note">{(id) => <textarea id={id} rows={2} maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} />}</Field>
      </form>
    </Modal>
  );
}
