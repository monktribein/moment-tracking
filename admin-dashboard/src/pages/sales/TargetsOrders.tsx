import { useMemo, useState, type FormEvent } from "react";
import { BarChart3, CalendarCheck, Package, Pencil, PieChart, Plus, SearchX, ShoppingCart, Target, Wallet } from "lucide-react";
import { eco, type Row } from "../../eco/api";
import { can, ROLE_NAMES } from "../../eco/access";
import { CategoryBars, Donut, ECO_COLORS } from "../../eco/charts";
import { inDateTime, inr, monthLabel, todayIn, words } from "../../eco/format";
import { StatusBadge, useAction } from "../../eco/ui";
import { useViewer } from "../../eco/viewer";
import { Kpi, Panel } from "../../eco/widgets";
import { DashboardSkeleton } from "../../components/Skeleton";
import { Badge, Button, Empty, ErrorBox, Field, Modal, PageHeader, SearchBox, Tabs } from "../../components/ui";
import { useAsync } from "../../hooks";

const ORDER_STATUS_COLORS: Record<string, string> = {
  approved: ECO_COLORS.green,
  processed: ECO_COLORS.teal,
  submitted: ECO_COLORS.blueBright,
  under_review: ECO_COLORS.violet,
  correction_required: ECO_COLORS.orange,
  draft: ECO_COLORS.gray,
  rejected: ECO_COLORS.red,
  cancelled: ECO_COLORS.gray,
};

/** Monthly sales & order targets vs actual achievement, plus all related orders for the selected month. */
export default function TargetsOrders() {
  const viewer = useViewer();
  const canManage = can(viewer, "targets.manage");
  const [month, setMonth] = useState(todayIn().slice(0, 7));
  const [employeeId, setEmployeeId] = useState("");
  const [tab, setTab] = useState<"targets" | "orders">("targets");
  const [orderSearch, setOrderSearch] = useState("");
  const [editing, setEditing] = useState<{ employeeId?: string; row?: Row } | null>(null);

  const data = useAsync(() => eco.salesTargets({ month, ...(canManage && employeeId ? { employeeId } : {}) }), [month, employeeId, canManage]);
  const x = data.data;
  const s = (x?.summary ?? {}) as Row;
  const rows: Row[] = x?.rows ?? [];
  const orders: Row[] = x?.orders ?? [];

  const filteredOrders = useMemo(() => {
    const q = orderSearch.trim().toLowerCase();
    if (!q) return orders;
    return orders.filter((o) =>
      [o.requestNo, o.distributorName, o.distributorCode, o.ownerName, o.status].some((v) => String(v ?? "").toLowerCase().includes(q)),
    );
  }, [orders, orderSearch]);

  const unitBars = rows.slice(0, 8).map((r) => ({
    key: String(r.employeeId),
    label: String(r.employeeName).split(" ")[0],
    value: Number(r.actualUnits) || 0,
  }));

  const targetUnitsTotal = Number(s.totalTargetUnits) || 0;
  const actualUnitsTotal = Number(s.totalActualUnits) || 0;
  const remainingUnits = Math.max(0, targetUnitsTotal - actualUnitsTotal);

  const orderStatusParts = useMemo(() => {
    const counts = new Map<string, number>();
    for (const o of orders) counts.set(String(o.status), (counts.get(String(o.status)) ?? 0) + 1);
    return Array.from(counts.entries()).map(([k, value]) => ({
      key: k,
      label: words(k),
      value,
      color: ORDER_STATUS_COLORS[k] ?? ECO_COLORS.gray,
    }));
  }, [orders]);

  return (
    <>
      <PageHeader
        title="Targets & orders"
        subtitle={`Monthly targets vs achieved units, order value, visits, leads, and orders for ${monthLabel(month)}.`}
        actions={
          canManage && (
            <Button variant="primary" icon={<Plus size={16} />} onClick={() => setEditing({})} disabled={!rows.length}>
              Set target
            </Button>
          )
        }
      />

      <div className="card" style={{ marginBottom: 16 }}>
        <div className="toolbar">
          <div className="filters">
            <Field label="Month">
              {(id) => <input id={id} type="month" value={month} onChange={(e) => setMonth(e.target.value)} />}
            </Field>
            {canManage && (
              <Field label="Executive">
                {(id) => (
                  <select id={id} value={employeeId} onChange={(e) => setEmployeeId(e.target.value)}>
                    <option value="">All sales executives</option>
                    {rows.map((r) => (
                      <option key={r.employeeId} value={r.employeeId}>{r.employeeName}</option>
                    ))}
                  </select>
                )}
              </Field>
            )}
          </div>
        </div>
      </div>

      {data.error ? (
        <ErrorBox error={data.error} onRetry={() => data.reload()} />
      ) : !x ? (
        <DashboardSkeleton />
      ) : (
        <div className={data.loading ? "is-reloading" : undefined} aria-busy={data.loading}>
          <div className="kpi-grid kpi-grid-4">
            <Kpi
              icon={<Package size={22} />}
              tone="blue"
              label="Order units (achieved / target)"
              value={`${actualUnitsTotal} / ${targetUnitsTotal}`}
              hint={`${s.unitPct ?? 0}% achieved`}
            />
            <Kpi
              icon={<Wallet size={22} />}
              tone="green"
              label="Order value"
              value={inr(s.totalActualAmount ?? 0)}
              hint={`Target ${inr(s.totalTargetAmount ?? 0)} (${s.amountPct ?? 0}%)`}
            />
            <Kpi
              icon={<CalendarCheck size={22} />}
              tone="orange"
              label="Field visits (completed)"
              value={`${s.totalActualVisits ?? 0} / ${s.totalTargetVisits ?? 0}`}
              hint={`${s.visitPct ?? 0}% of target`}
            />
            <Kpi
              icon={<Target size={22} />}
              tone="violet"
              label="Leads & orders"
              value={`${s.totalActualLeads ?? 0} leads · ${s.totalOrders ?? 0} orders`}
              hint={`Target ${s.totalTargetLeads ?? 0} leads · ${s.verifiedOrders ?? 0} verified`}
            />
          </div>

          <div className="dash-grid">
            <Panel title="Units achieved by executive" icon={<BarChart3 size={18} />}>
              <CategoryBars items={unitBars} />
            </Panel>
            <Panel title="Unit target progress" icon={<Target size={18} />}>
              <Donut
                center={`${s.unitPct ?? 0}%`}
                centerLabel="Target met"
                empty="Set a monthly unit target or record orders to see progress."
                parts={[
                  { key: "achieved", label: "Achieved units", value: actualUnitsTotal, color: ECO_COLORS.green },
                  ...(remainingUnits > 0 ? [{ key: "remaining", label: "Remaining to target", value: remainingUnits, color: ECO_COLORS.gray }] : []),
                ]}
              />
            </Panel>
            <Panel title="Orders by status" icon={<PieChart size={18} />}>
              <Donut parts={orderStatusParts} center={orders.length} centerLabel="Orders" empty="No orders this month." />
            </Panel>
          </div>

          <div className="card">
            <div className="toolbar">
              <Tabs<"targets" | "orders">
                value={tab}
                onChange={setTab}
                items={[
                  { value: "targets", label: "Targets & performance", count: rows.length },
                  { value: "orders", label: "Orders", count: orders.length },
                ]}
              />
              {tab === "orders" && (
                <div className="filters">
                  <SearchBox placeholder="Order no., distributor, executive…" value={orderSearch} onSearch={setOrderSearch} />
                </div>
              )}
            </div>

            {tab === "targets" ? (
              !rows.length ? (
                <Empty icon={<Target size={28} />} title="No sales staff found">
                  Add sales executives in HR → Employees to set monthly targets.
                </Empty>
              ) : (
                <div className="table-wrap">
                  <table className="table table-cards">
                    <thead>
                      <tr>
                        <th>Executive</th>
                        <th className="num">Units (ach / tgt)</th>
                        <th className="num">Order value (ach / tgt)</th>
                        <th className="num">Visits</th>
                        <th className="num">Leads</th>
                        <th className="num">Orders</th>
                        <th>Progress</th>
                        {canManage && <th></th>}
                      </tr>
                    </thead>
                    <tbody>
                      {rows.map((r) => (
                        <tr key={r.employeeId}>
                          <td>
                            <div className="cell-title">{r.employeeName}</div>
                            <div className="cell-sub">{r.employeeCode} · {ROLE_NAMES[r.role as keyof typeof ROLE_NAMES] ?? r.role}</div>
                            {r.notes && <div className="cell-sub">{r.notes}</div>}
                          </td>
                          <td data-label="Units (ach / tgt)" className="num"><b>{r.actualUnits}</b> / {r.targetUnits}</td>
                          <td data-label="Order value (ach / tgt)" className="num"><b>{inr(r.actualAmount)}</b> / {inr(r.targetAmount)}</td>
                          <td data-label="Visits" className="num">{r.actualVisits} / {r.targetVisits}</td>
                          <td data-label="Leads" className="num">{r.actualLeads} / {r.targetLeads}</td>
                          <td data-label="Orders" className="num">{r.ordersCount}</td>
                          <td data-label="Progress">
                            <Badge tone={(r.unitPct ?? 0) >= 100 ? "green" : (r.unitPct ?? 0) >= 50 ? "amber" : "gray"}>
                              {r.unitPct ?? 0}% units · {r.amountPct ?? 0}% value
                            </Badge>
                          </td>
                          {canManage && (
                            <td>
                              <Button size="sm" icon={<Pencil size={14} />} onClick={() => setEditing({ employeeId: r.employeeId, row: r })}>
                                Edit target
                              </Button>
                            </td>
                          )}
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )
            ) : !filteredOrders.length && orders.length ? (
              <Empty icon={<SearchX size={28} />} title="Nothing matches">Try another search.</Empty>
            ) : !orders.length ? (
              <Empty icon={<ShoppingCart size={28} />} title="No orders for this month">Orders of the executives' distributors appear here as they are placed.</Empty>
            ) : (
              <div className="table-wrap">
                <table className="table table-cards">
                  <thead>
                    <tr>
                      <th>Order #</th>
                      <th>Distributor</th>
                      <th>Sales executive</th>
                      <th className="num">Units</th>
                      <th className="num">Amount</th>
                      <th>Payment</th>
                      <th>Status</th>
                    </tr>
                  </thead>
                  <tbody>
                    {filteredOrders.map((o) => (
                      <tr key={o.id}>
                        <td>
                          <div className="cell-title mono">{o.requestNo}</div>
                          <div className="cell-sub">{inDateTime(o.createdAt)} · {o.source}</div>
                        </td>
                        <td data-label="Distributor">
                          <div>{o.distributorName}</div>
                          <div className="cell-sub mono">{o.distributorCode}</div>
                        </td>
                        <td data-label="Sales executive">{o.ownerName}</td>
                        <td data-label="Units" className="num">{o.units}</td>
                        <td data-label="Amount" className="num">{o.amount ? inr(o.amount) : "—"}</td>
                        <td data-label="Payment"><StatusBadge status={o.paymentStatus} /></td>
                        <td data-label="Status"><StatusBadge status={o.status} /></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        </div>
      )}

      {editing && (
        <SetTargetModal
          month={month}
          staff={rows}
          initial={editing.row}
          initialEmployeeId={editing.employeeId}
          onClose={() => setEditing(null)}
          onSaved={() => (setEditing(null), data.reload(true))}
        />
      )}
    </>
  );
}

function SetTargetModal({
  month,
  staff,
  initial,
  initialEmployeeId,
  onClose,
  onSaved,
}: {
  month: string;
  staff: Row[];
  initial?: Row;
  initialEmployeeId?: string;
  onClose: () => void;
  onSaved: () => void;
}) {
  const [empId, setEmpId] = useState(initialEmployeeId ?? staff[0]?.employeeId ?? "");
  const current = staff.find((r) => r.employeeId === empId) ?? initial;
  const [f, setF] = useState({
    targetUnits: String(current?.targetUnits ?? 0),
    targetAmount: String(current?.targetAmount ?? 0),
    targetVisits: String(current?.targetVisits ?? 0),
    targetLeads: String(current?.targetLeads ?? 0),
    notes: String(current?.notes ?? ""),
  });
  const [error, setError] = useState("");
  const { busy, run } = useAction();

  const pickEmployee = (nextId: string) => {
    setEmpId(nextId);
    const match = staff.find((r) => r.employeeId === nextId);
    if (match) {
      setF({
        targetUnits: String(match.targetUnits ?? 0),
        targetAmount: String(match.targetAmount ?? 0),
        targetVisits: String(match.targetVisits ?? 0),
        targetLeads: String(match.targetLeads ?? 0),
        notes: String(match.notes ?? ""),
      });
    }
  };

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!empId) return setError("Choose a sales executive.");
    const payload = {
      month,
      employeeId: empId,
      targetUnits: Math.max(0, Math.round(Number(f.targetUnits) || 0)),
      targetAmount: Math.max(0, Math.round((Number(f.targetAmount) || 0) * 100) / 100),
      targetVisits: Math.max(0, Math.round(Number(f.targetVisits) || 0)),
      targetLeads: Math.max(0, Math.round(Number(f.targetLeads) || 0)),
      ...(f.notes.trim() ? { notes: f.notes.trim() } : {}),
    };
    setError("");
    await run(async () => (await eco.saveSalesTarget(payload), onSaved()), "Target saved");
  };

  return (
    <Modal
      title={`Set target · ${monthLabel(month)}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" type="submit" form="target-form" busy={busy}>Save target</Button>
        </>
      }
    >
      <form id="target-form" className="form" onSubmit={submit}>
        <Field label="Sales executive" required>
          {(id) => (
            <select id={id} value={empId} onChange={(e) => pickEmployee(e.target.value)} disabled={Boolean(initialEmployeeId)}>
              {staff.map((s) => (
                <option key={s.employeeId} value={s.employeeId}>
                  {s.employeeName} ({ROLE_NAMES[s.role as keyof typeof ROLE_NAMES] ?? s.role})
                </option>
              ))}
            </select>
          )}
        </Field>
        <div className="grid-2">
          <Field label="Target order units" required>
            {(id) => <input id={id} type="number" min="0" value={f.targetUnits} onChange={(e) => setF((x) => ({ ...x, targetUnits: e.target.value }))} />}
          </Field>
          <Field label="Target order value (₹)" required>
            {(id) => <input id={id} type="number" min="0" step="0.01" value={f.targetAmount} onChange={(e) => setF((x) => ({ ...x, targetAmount: e.target.value }))} />}
          </Field>
          <Field label="Target field visits" required>
            {(id) => <input id={id} type="number" min="0" value={f.targetVisits} onChange={(e) => setF((x) => ({ ...x, targetVisits: e.target.value }))} />}
          </Field>
          <Field label="Target leads" required>
            {(id) => <input id={id} type="number" min="0" value={f.targetLeads} onChange={(e) => setF((x) => ({ ...x, targetLeads: e.target.value }))} />}
          </Field>
        </div>
        <Field label="Target note">
          {(id) => <textarea id={id} rows={2} maxLength={300} placeholder="Optional monthly goal notes…" value={f.notes} onChange={(e) => setF((x) => ({ ...x, notes: e.target.value }))} />}
        </Field>
        {error && <ErrorBox error={error} />}
      </form>
    </Modal>
  );
}
