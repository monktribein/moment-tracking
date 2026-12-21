/** How a person's week is measured against their monthly target. No database here: see WeeklyPerformanceService. */

/** An employee below this share of the week's target is reported to the Super Admin at sign-in. */
export const LOW_PERFORMANCE_PCT = 50;

/** What a target can be set for: the field it is stored under (sales.targets.<month> setting). */
export const TARGET_FIELDS = {
  units: "targetUnits",
  amount: "targetAmount",
  visits: "targetVisits",
  leads: "targetLeads",
  calls: "targetCalls",
  jobs: "targetJobs",
  attendance: "targetAttendance",
} as const;
export type Metric = keyof typeof TARGET_FIELDS;
export const METRICS = Object.keys(TARGET_FIELDS) as Metric[];

export type TargetEntry = Partial<Record<(typeof TARGET_FIELDS)[Metric], number>>;

/** The metrics that make sense for a role. Everyone can have an attendance target (days in the month). */
export function metricsFor(role: string): Metric[] {
  switch (role) {
    case "sales_manager":
    case "tele_sales":
    case "field_sales":
      return ["units", "amount", "visits", "leads", "calls", "attendance"];
    case "field_support":
    case "logistics":
      return ["jobs", "attendance"];
    case "nsm":
    case "zsm":
    case "rsm":
    case "asm":
    case "mr":
      return ["visits", "attendance"];
    case "field_agent":
    case "field_supervisor":
    case "lead_executive":
      return ["leads", "attendance"];
    case "support_manager":
    case "hr":
    case "document_verifier":
      return ["attendance"];
    default:
      return METRICS; // a custom role: the Super Admin decides
  }
}

const daysInMonth = (month: string): number => new Date(Date.UTC(Number(month.slice(0, 4)), Number(month.slice(5, 7)), 0)).getUTCDate();

/**
 * The part of the monthly targets that falls on `days`: each day carries 1/(days in its month), so a
 * week across two months takes from both.
 */
export function targetForDays(days: string[], entryFor: (month: string) => TargetEntry | undefined, metric: Metric): number {
  return days.reduce((sum, day) => {
    const month = day.slice(0, 7);
    return sum + (Number(entryFor(month)?.[TARGET_FIELDS[metric]]) || 0) / daysInMonth(month);
  }, 0);
}

export interface MetricResult {
  metric: Metric;
  target: number;
  actual: number;
  pct: number;
}

/**
 * The person's score: the average of their metrics, each capped at 100% so that one very good number
 * cannot hide a missed one. Null when they have no target. Rounded down, so "50%" is never shown for
 * someone below it.
 */
export function score(targets: Partial<Record<Metric, number>>, actuals: Record<Metric, number>, metrics: Metric[]) {
  const raw = metrics
    .filter((m) => (targets[m] ?? 0) > 0)
    .map((m) => ({ metric: m, target: targets[m]!, actual: actuals[m], ratio: actuals[m] / targets[m]! }));
  const results: MetricResult[] = raw.map((r) => ({ metric: r.metric, target: Math.round(r.target * 10) / 10, actual: r.actual, pct: Math.floor(r.ratio * 100) }));
  if (!raw.length) return { results, pct: null, low: false };
  const average = (raw.reduce((sum, r) => sum + Math.min(1, r.ratio), 0) / raw.length) * 100;
  return { results, pct: Math.floor(average + 1e-9), low: average + 1e-9 < LOW_PERFORMANCE_PCT };
}
