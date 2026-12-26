import { useNavigate } from "react-router-dom";
import { Activity, BarChart3, CalendarRange, ClipboardCheck, FlaskConical, MapPin, PieChart, Pill, Stethoscope, Store, Trophy, UserPlus, Users, Warehouse, Zap } from "lucide-react";
import type { Row } from "../../../admin-dashboard/src/eco/api";
import { ECO_COLORS, Donut } from "../../../admin-dashboard/src/eco/charts";
import { ColumnChart } from "../../../admin-dashboard/src/components/charts";
import { inDateTime, monthLabel } from "../../../admin-dashboard/src/eco/format";
import { pharma } from "../pharmaApi";
import { Kpi, Panel, QuickTile } from "../../../admin-dashboard/src/eco/widgets";
import { useViewer } from "../../../admin-dashboard/src/eco/viewer";
import { can, hasMod } from "../../../admin-dashboard/src/eco/access";
import type { ModuleKey } from "../../../admin-dashboard/src/modules";
import { DashboardSkeleton } from "../../../admin-dashboard/src/components/Skeleton";
import { ErrorBox, PageHeader } from "../../../admin-dashboard/src/components/ui";
import { useAsync } from "../../../admin-dashboard/src/hooks";
import { DistanceBadge } from "./Visits";

const PARTY_LABEL: Record<string, string> = { doctor: "Doctor", chemist: "Chemist", stockist: "Stockist" };

export default function PharmaDashboard() {
  const viewer = useViewer();
  const navigate = useNavigate();
  const dash = useAsync(() => pharma.dashboard(), []);
  const x = dash.data;

  if (dash.error) return <ErrorBox error={dash.error} onRetry={() => dash.reload()} />;
  if (!x) return <DashboardSkeleton heading cards={6} grid="kpi-grid" panels={2} panelHeight={392} />;

  const todayTotal = x.today.visits.doctor + x.today.visits.chemist + x.today.visits.stockist;
  const leaders: Row[] = x.leaders ?? [];
  const top = Math.max(1, ...leaders.map((l) => l.total));
  const recordVisits = can(viewer, "pharma_visits.record") && !!viewer.employeeId;
  const on = (m: ModuleKey) => hasMod(viewer, m);
  const visitsOn = on("pharma_visits");

  return (
    <>
      <PageHeader
        title={x.scope === "company" ? "Field force overview" : "My team today"}
        subtitle={x.scope === "company" ? "The whole company's doctors, chemists, stockists and field work." : "You see yourself and the people who report to you."}
      />
      <div className="kpi-grid">
        {on("pharma_doctors") && <Kpi icon={<Stethoscope size={22} />} tone="blue" label="Active doctors" value={x.masters.doctors} hint={x.doctorCoverage.percent != null ? `${x.doctorCoverage.percent}% visited this month` : undefined} to="/pharma/doctors" />}
        {on("pharma_trade") && <Kpi icon={<Store size={22} />} tone="green" label="Chemists" value={x.masters.chemists} to="/pharma/chemists" />}
        {on("pharma_trade") && <Kpi icon={<Warehouse size={22} />} tone="violet" label="Stockists" value={x.masters.stockists} to="/pharma/stockists" />}
        {on("pharma_visits") && <Kpi icon={<MapPin size={22} />} tone="orange" label="Visits today" value={todayTotal} hint={`${x.today.activeEmployees} of ${x.masters.fieldForce} in the field`} to="/pharma/visits" />}
        {!on("pharma_dcr") ? null : can(viewer, "dcr.approve") ? (
          <Kpi icon={<ClipboardCheck size={22} />} tone="teal" label="DCRs to approve" value={x.approvals.dcrs} hint={`${x.today.dcrsSubmitted} submitted today`} to="/pharma/dcr?tab=team" />
        ) : (
          <Kpi icon={<ClipboardCheck size={22} />} tone="teal" label="DCRs submitted today" value={x.today.dcrsSubmitted} to="/pharma/dcr" />
        )}
        {on("pharma_tour_plans") && can(viewer, "tour_plans.approve") && <Kpi icon={<CalendarRange size={22} />} tone="amber" label="Tour plans to approve" value={x.approvals.tourPlans} to="/pharma/tour-plans?tab=team" />}
      </div>

      {visitsOn && (
      <div className="dash-grid">
        <Panel title="Visits, last 14 days" icon={<BarChart3 size={18} />} action={{ label: "View all", to: "/pharma/visits" }}>
          <ColumnChart
            title="Visits per day, last 14 days"
            showTable={false}
            wholeNumbers
            format={(v) => `${v} visits`}
            data={x.trend.map((t: Row) => {
              const d = new Date(`${t.date}T00:00:00Z`);
              return { key: t.date, value: t.visits, label: d.toLocaleDateString("en-IN", { day: "numeric", month: "short", timeZone: "UTC" }), fullLabel: d.toLocaleDateString("en-IN", { weekday: "short", day: "numeric", month: "short", timeZone: "UTC" }) };
            })}
          />
        </Panel>
        <Panel title={`Calls in ${monthLabel(x.month)}`} icon={<PieChart size={18} />}>
          <Donut
            empty="No visits this month yet."
            center={x.doctorCoverage.percent != null ? `${x.doctorCoverage.percent}%` : "—"}
            centerLabel="Doctor coverage"
            parts={[
              { key: "doctor", label: "Doctor calls", value: x.monthVisits.doctor, color: ECO_COLORS.blueBright },
              { key: "chemist", label: "Chemist calls", value: x.monthVisits.chemist, color: ECO_COLORS.green },
              { key: "stockist", label: "Stockist calls", value: x.monthVisits.stockist, color: ECO_COLORS.violet },
            ]}
          />
          <p className="muted small">Coverage: {x.doctorCoverage.covered} of {x.doctorCoverage.total} active doctors visited at least once this month.</p>
        </Panel>
      </div>
      )}

      <div className="dash-grid">
        {visitsOn && (
        <>
        <Panel title="Top performers this month" icon={<Trophy size={18} />}>
          {!leaders.length ? (
            <p className="muted">No visits this month yet.</p>
          ) : (
            <ul className="mini-list">
              {leaders.map((l, i) => (
                <li key={l.employeeId}>
                  <span className="rank">{i + 1}</span>
                  <div className="mini-main">
                    <div className="between">
                      <span className="cell-title">{l.employeeName}</span>
                      <b>{l.total} calls</b>
                    </div>
                    <div className="rank-bar"><span style={{ width: `${(l.total / top) * 100}%`, background: [ECO_COLORS.green, ECO_COLORS.blueBright, ECO_COLORS.violet, ECO_COLORS.orange, ECO_COLORS.teal][i % 5] }} /></div>
                    <div className="cell-sub">{l.doctorCalls} doctors · {l.chemistCalls} chemists · {l.stockistCalls} stockists · {l.fieldDays} field days</div>
                  </div>
                </li>
              ))}
            </ul>
          )}
        </Panel>
        <Panel title="Latest visits" icon={<Activity size={18} />} action={{ label: "View all", to: "/pharma/visits" }}>
          {!x.recent.length ? (
            <p className="muted">Nothing yet.</p>
          ) : (
            <ul className="mini-list">
              {x.recent.map((v: Row) => (
                <li key={v.id}>
                  <div className="mini-main">
                    <div className="cell-title">{v.partyName}</div>
                    <div className="cell-sub">{PARTY_LABEL[v.partyType]} · {v.employeeName} · {inDateTime(v.checkinAt)}</div>
                  </div>
                  <span className="mini-side"><DistanceBadge metres={v.distanceM} /></span>
                </li>
              ))}
            </ul>
          )}
        </Panel>
        </>
        )}
        <Panel title="Quick actions" icon={<Zap size={18} />}>
          <div className="quick-grid">
            {recordVisits && on("pharma_visits") && <QuickTile tone="orange" icon={<MapPin size={20} />} label="Record visit" onClick={() => navigate("/pharma/visits?record=1")} />}
            {on("pharma_doctors") && can(viewer, "doctors.manage") && <QuickTile tone="blue" icon={<Stethoscope size={20} />} label="Add doctor" onClick={() => navigate("/pharma/doctors?new=1")} />}
            {on("pharma_trade") && can(viewer, "chemists.manage") && <QuickTile tone="green" icon={<Pill size={20} />} label="Add chemist" onClick={() => navigate("/pharma/chemists?new=1")} />}
            {on("pharma_products") && can(viewer, "pharma_products.manage") && <QuickTile tone="violet" icon={<FlaskConical size={20} />} label="Add product" onClick={() => navigate("/pharma/products?new=1")} />}
            {can(viewer, "employees.manage") && <QuickTile tone="teal" icon={<UserPlus size={20} />} label="Add employee" onClick={() => navigate("/employees?new=1")} />}
            {on("pharma_dcr") && can(viewer, "dcr.submit") && viewer.employeeId && <QuickTile tone="amber" icon={<ClipboardCheck size={20} />} label="My DCR" onClick={() => navigate("/pharma/dcr")} />}
            {on("hr") && can(viewer, "attendance.view") && <QuickTile tone="red" icon={<Users size={20} />} label="Live tracking" onClick={() => navigate("/hr/live")} />}
          </div>
        </Panel>
      </div>
    </>
  );
}
