import type { ReactNode } from "react";
import type { PerformanceMetric, PerformanceRow } from "../eco/api";
import { inr } from "../eco/format";
import { Badge } from "./ui";

export const METRIC_LABELS: Record<PerformanceMetric, string> = {
  units: "Order units",
  amount: "Order value",
  visits: "Visits",
  leads: "Leads",
  calls: "Calls",
  jobs: "Jobs completed",
  attendance: "Days present",
};

const show = (metric: PerformanceMetric, value: number): string => (metric === "amount" ? inr(value) : value.toLocaleString("en-IN"));
const hours = (minutes: number): string => `${Math.floor(minutes / 60)}h ${minutes % 60}m`;

export function ScoreBadge({ row, threshold }: { row: PerformanceRow; threshold: number }) {
  if (row.pct === null) return <Badge tone="gray">{row.hasTarget ? "No working days" : "No target set"}</Badge>;
  return <Badge tone={row.low ? "red" : row.pct >= 100 ? "green" : row.pct < threshold + 25 ? "amber" : "blue"}>{row.pct}% of target</Badge>;
}

function Facts({ title, items }: { title: string; items: [string, ReactNode][] }) {
  return (
    <div>
      <h4>{title}</h4>
      <dl>
        {items.map(([label, value]) => (
          <div key={label}>
            <dt>{label}</dt>
            <dd>{value}</dd>
          </div>
        ))}
      </dl>
    </div>
  );
}

/** One employee's week: target against achievement, what they did (process) and what came of it (output). */
export function PerformanceCard({ row, threshold, actions }: { row: PerformanceRow; threshold: number; actions?: ReactNode }) {
  const p = row.process;
  const o = row.output;
  const has = (m: PerformanceMetric) => row.metrics.includes(m);
  const process: [string, ReactNode][] = [
    ["Days present", p.daysPresent],
    ["Working hours", hours(p.workingMinutes)],
    ...(p.leaveDays ? ([["Approved leave", `${p.leaveDays} day(s)`]] as [string, ReactNode][]) : []),
    ...(has("visits") ? ([["Visits done", p.visitsPlanned ? `${p.visitsDone} of ${p.visitsPlanned}` : p.visitsDone]] as [string, ReactNode][]) : []),
    ...(has("calls") ? ([["Calls made", p.calls], ["Follow-ups done", `${p.followupsDone} of ${p.followupsDue}`]] as [string, ReactNode][]) : []),
  ];
  const output: [string, ReactNode][] = [
    ...(has("units") ? ([["Orders", o.orders], ["Units", o.units], ["Order value", inr(o.amount)]] as [string, ReactNode][]) : []),
    ...(has("leads") ? ([["Leads", o.leads]] as [string, ReactNode][]) : []),
    ...(has("jobs") ? ([["Jobs completed", o.jobs]] as [string, ReactNode][]) : []),
  ];
  return (
    <section className="perf-card">
      <header>
        <div>
          <div className="cell-title">{row.employeeName}</div>
          <div className="cell-sub">{[row.employeeCode, row.roleName].filter(Boolean).join(" · ")}</div>
        </div>
        <div className="perf-actions">
          <ScoreBadge row={row} threshold={threshold} />
          {actions}
        </div>
      </header>
      {row.results.map((r) => (
        <div key={r.metric} className="perf-metric">
          <span>{METRIC_LABELS[r.metric]}</span>
          <span className="perf-bar" aria-hidden="true">
            <span className={r.pct < threshold ? "low" : undefined} style={{ width: `${Math.min(100, r.pct)}%` }} />
          </span>
          <span className="perf-value">
            <b>{show(r.metric, r.actual)}</b> / {show(r.metric, r.target)} ({r.pct}%)
          </span>
        </div>
      ))}
      <div className="perf-facts">
        <Facts title="Process" items={process} />
        {output.length > 0 && <Facts title="Output" items={output} />}
      </div>
    </section>
  );
}
