import { useNavigate } from "react-router-dom";
import { BarChart3, CheckCircle2, ClipboardList, Clock, CreditCard, PieChart, ShoppingCart, Trophy, Wallet } from "lucide-react";
import { eco, type Row } from "../../eco/api";
import { CategoryBars, Donut, ECO_COLORS, TrendChart, changePct } from "../../eco/charts";
import { inDateTime, inr } from "../../eco/format";
import { StatusBadge } from "../../eco/ui";
import { Kpi, Panel, sumOf } from "../../eco/widgets";
import { DashboardSkeleton } from "../../components/Skeleton";
import { Button, ErrorBox, PageHeader } from "../../components/ui";
import { useAsync } from "../../hooks";

/** Orders & payments summary: 4 KPI cards, 3 charts, top distributors, and recent requests. */
export default function OrdersSummary() {
  const navigate = useNavigate();
  const d = useAsync(() => eco.dashboard("orders"), []);
  const x = d.data;

  if (d.error) return <ErrorBox error={d.error} onRetry={() => d.reload()} />;
  if (!x) return <DashboardSkeleton heading panelHeight={357} />;

  const trend: Row[] = x.trend ?? [];
  const s = (x.requestsByStatus ?? {}) as Record<string, number>;
  const p = (x.payments ?? {}) as { verifiedCount: number; pendingCount: number; rejectedCount: number; verifiedAmount: number; pendingAmount: number };
  const totalRequests = sumOf(s);
  const approvedOrProcessed = (s.approved ?? 0) + (s.processed ?? 0);
  const inReview = (s.submitted ?? 0) + (s.under_review ?? 0);
  const correction = s.correction_required ?? 0;
  const closedOther = (s.draft ?? 0) + (s.rejected ?? 0) + (s.cancelled ?? 0);

  const top: Row[] = x.topDistributors ?? [];
  const topMax = Math.max(1, ...top.map((t) => Number(t.units) || 0));
  const methodBars: { key: string; label: string; value: number }[] = (x.paymentsByMethod ?? []).map((m: Row) => ({
    key: String(m.key),
    label: String(m.key).toUpperCase(),
    value: Number(m.n) || 0,
  }));

  return (
    <>
      <PageHeader
        title="Orders & payments summary"
        subtitle="Purchase request pipeline, payment verification, and distributor order volume."
        actions={
          <>
            <Button onClick={() => navigate("/payments")}>Payment verification</Button>
            <Button variant="primary" onClick={() => navigate("/reports/purchases")}>Reports</Button>
          </>
        }
      />

      <div className="kpi-grid kpi-grid-4">
        <Kpi
          icon={<ShoppingCart size={22} />}
          tone="blue"
          label="Total requests"
          value={totalRequests}
          delta={changePct(trend, "requests")}
          hint={`${x.totalUnits ?? 0} total units`}
        />
        <Kpi
          icon={<CheckCircle2 size={22} />}
          tone="green"
          label="Approved / processed"
          value={approvedOrProcessed}
          hint={`${inReview} submitted / in review`}
        />
        <Kpi
          icon={<Clock size={22} />}
          tone="orange"
          label="Payments to verify"
          value={p.pendingCount ?? 0}
          hint={p.pendingAmount ? `${inr(p.pendingAmount)} pending` : "No pending payments"}
          to="/payments"
        />
        <Kpi
          icon={<Wallet size={22} />}
          tone="teal"
          label="Verified payments"
          value={inr(p.verifiedAmount ?? 0)}
          hint={`${p.verifiedCount ?? 0} verified`}
          to="/payments"
        />
      </div>

      <div className="dash-grid">
        <Panel title="Order & payment trend" icon={<BarChart3 size={18} />}>
          <TrendChart
            data={trend}
            bar={{ key: "requests", label: "Order requests" }}
            line={{ key: "verifiedPayments", label: "Verified payments" }}
          />
        </Panel>
        <Panel title="Requests by status" icon={<PieChart size={18} />}>
          <Donut
            center={totalRequests}
            centerLabel="Requests"
            empty="No purchase requests yet."
            parts={[
              { key: "approved", label: "Approved / processed", value: approvedOrProcessed, color: ECO_COLORS.green },
              { key: "review", label: "Submitted / review", value: inReview, color: ECO_COLORS.blueBright },
              { key: "correction", label: "Correction required", value: correction, color: ECO_COLORS.orange },
              { key: "other", label: "Draft / rejected / cancelled", value: closedOther, color: ECO_COLORS.gray },
            ]}
          />
        </Panel>
        <Panel title="Payments by method" icon={<CreditCard size={18} />} action={{ label: "Queue", to: "/payments" }}>
          <CategoryBars items={methodBars} />
        </Panel>
      </div>

      <div className="dash-grid two">
        <Panel title="Top distributors" icon={<Trophy size={18} />} action={{ label: "View all", to: "/distributors" }}>
          {!top.length ? (
            <p className="muted">No approved orders yet.</p>
          ) : (
            <ul className="mini-list">
              {top.map((t, i) => (
                <li key={t.id}>
                  <span className="rank">{i + 1}</span>
                  <div className="mini-main">
                    <div className="between">
                      <span className="cell-title">{t.firmName}</span>
                      <b>{t.units} units</b>
                    </div>
                    <div className="rank-bar">
                      <span
                        style={{
                          width: `${((Number(t.units) || 0) / topMax) * 100}%`,
                          background: [ECO_COLORS.green, ECO_COLORS.blueBright, ECO_COLORS.violet, ECO_COLORS.orange, ECO_COLORS.teal][i % 5],
                        }}
                      />
                    </div>
                  </div>
                </li>
              ))}
            </ul>
          )}
        </Panel>

        <Panel title="Recent purchase requests" icon={<ClipboardList size={18} />}>
          {!x.recentRequests?.length ? (
            <p className="muted">No requests yet.</p>
          ) : (
            <div className="table-wrap">
              <table className="table table-cards">
                <thead>
                  <tr>
                    <th>Request</th>
                    <th>Distributor</th>
                    <th className="num">Units</th>
                    <th>Payment</th>
                    <th>Status</th>
                  </tr>
                </thead>
                <tbody>
                  {x.recentRequests.map((r: Row) => (
                    <tr key={r.id}>
                      <td>
                        <div className="cell-title mono">{r.requestNo}</div>
                        <div className="cell-sub">{inDateTime(r.createdAt)}</div>
                      </td>
                      <td data-label="Distributor">{r.distributorName}</td>
                      <td data-label="Units" className="num">{r.units}</td>
                      <td data-label="Payment"><StatusBadge status={r.paymentStatus} /></td>
                      <td data-label="Status"><StatusBadge status={r.status} /></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Panel>
      </div>
    </>
  );
}
