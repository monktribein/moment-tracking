import { Fragment, useMemo, useState } from "react";
import { Activity, AlertTriangle, Gauge, RefreshCw, Timer } from "lucide-react";
import { platformApi, type Speed as SpeedOf, type SpeedReport } from "../../api";
import { ChartCard, LineChart } from "../../components/charts";
import { ListSkeleton, TableSkeleton } from "../../components/Skeleton";
import { Badge, Button, Empty, ErrorBox, PageHeader, StatCard, type Tone } from "../../components/ui";
import { fmtMs } from "../../format";
import { useAsync, useInterval } from "../../hooks";

const PERIODS = [
  { hours: 1, label: "Last hour" },
  { hours: 6, label: "Last 6 hours" },
  { hours: 24, label: "Last 24 hours" },
  { hours: 24 * 7, label: "Last 7 days" },
  { hours: 24 * 14, label: "Last 14 days" },
];
const HOUR = 3_600_000;
/** Fewer requests than this say little about an address: one slow answer decides everything. */
const ENOUGH = 5;
const FIRST_ROWS = 12;
const count = (n: number) => n.toLocaleString("en-IN");
const requests = (n: number) => `${count(n)} request${n === 1 ? "" : "s"}`;
const errorShare = (s: SpeedOf) => (s.requests ? (s.errors / s.requests) * 100 : 0);
const every = (minutes: number) => (minutes < 60 ? `${minutes} minutes` : minutes === 60 ? "hour" : `${minutes / 60} hours`);
/** An address that goes on to the next line only after a slash. */
const address = (route: string) =>
  route.split("/").map((part, i) => (
    <Fragment key={i}>
      {i > 0 && "/"}
      {i > 1 && <wbr />}
      {part}
    </Fragment>
  ));

/** The parts of the server that work beside the requests, each with its state in words. */
function parts(r: SpeedReport): { name: string; detail: string; tone: Tone; state: string }[] {
  const { jobs, cache, services } = r;
  return [
    {
      name: "Background jobs",
      detail: `${count(jobs.waiting)} waiting, ${count(jobs.running)} running`,
      ...(jobs.failed ? { tone: "amber" as const, state: `${count(jobs.failed)} failed` } : { tone: "green" as const, state: "Working" }),
    },
    {
      name: "Cache",
      detail: cache.shared ? "Redis, shared by all servers" : "In the memory of each server",
      ...(!cache.enabled
        ? { tone: "gray" as const, state: "Switched off" }
        : cache.redisConfigured && !cache.shared
          ? { tone: "red" as const, state: "Redis not reached" }
          : { tone: "green" as const, state: "Working" }),
    },
    ...services.map((s) => ({
      name: s.name.charAt(0).toUpperCase() + s.name.slice(1),
      detail: s.opened ? `Paused ${s.opened === 1 ? "once" : `${count(s.opened)} times`} since the server started` : "Never paused since the server started",
      ...(s.state === "closed"
        ? { tone: "green" as const, state: "Working" }
        : s.state === "open"
          ? { tone: "red" as const, state: "Paused, keeps failing" }
          : { tone: "amber" as const, state: "Being tried again" }),
    })),
  ];
}

/** How fast the API answers, for the platform owner. */
export default function Speed() {
  const [hours, setHours] = useState(24);
  const [table, setTable] = useState(false);
  const [all, setAll] = useState(false);
  const report = useAsync(() => platformApi.speed(hours), [hours]);
  useInterval(() => report.reload(true), 60_000);

  const r = report.data;
  // The moment the figures were read: the chart ends there.
  const now = useMemo(() => Date.now(), [r]);
  const rows = useMemo(() => {
    const list = r?.routes ?? [];
    // The server sends the slowest first; the ones with too few requests go to the end.
    return [...list.filter((x) => x.requests >= ENOUGH), ...list.filter((x) => x.requests < ENOUGH)];
  }, [r]);
  const points = useMemo(
    () => (r?.timeline ?? []).flatMap((t) => (t.p95Ms === null ? [] : [{ at: Date.parse(t.at), value: t.p95Ms, note: requests(t.requests), noteValue: count(t.requests) }])),
    [r],
  );
  const limit = r?.targetP95Ms ?? 0;
  const slow = Boolean(r && r.overall.p95Ms !== null && r.overall.p95Ms > limit);
  const period = PERIODS.find((p) => p.hours === hours)!.label.toLowerCase();

  return (
    <>
      <PageHeader
        title="API speed"
        subtitle="How long the server takes to answer, measured on every request. No company's data is shown."
        actions={
          <>
            <select value={hours} onChange={(e) => (setHours(Number(e.target.value)), setAll(false))} aria-label="Period">
              {PERIODS.map((p) => (
                <option key={p.hours} value={p.hours}>
                  {p.label}
                </option>
              ))}
            </select>
            <Button icon={<RefreshCw size={16} />} onClick={() => report.reload(true)}>
              Refresh
            </Button>
          </>
        }
      />

      {report.error && !r ? (
        <ErrorBox error={report.error} onRetry={() => report.reload()} />
      ) : (
        <>
          <div className="stat-grid stat-grid-4 speed-tiles">
            <StatCard
              label="95% answered within"
              value={r ? fmtMs(r.overall.p95Ms) : "—"}
              hint={r ? `${r.overall.p95Ms === null ? "Limit" : slow ? "Above the limit of" : "Within the limit of"} ${fmtMs(limit)}` : "\u00a0"}
              tone={slow ? "red" : "green"}
              icon={<Gauge size={20} />}
            />
            <StatCard label="Half answered within" value={r ? fmtMs(r.overall.p50Ms) : "—"} hint={r ? `Slowest: ${fmtMs(r.overall.maxMs)}` : "\u00a0"} tone="blue" icon={<Timer size={20} />} />
            <StatCard label="Requests" value={r ? count(r.overall.requests) : "—"} hint={period.charAt(0).toUpperCase() + period.slice(1)} tone="violet" icon={<Activity size={20} />} />
            <StatCard
              label="Server errors"
              value={r ? count(r.overall.errors) : "—"}
              hint={r ? `${Number(errorShare(r.overall).toFixed(2))}% of all requests` : "\u00a0"}
              tone={r?.overall.errors ? "red" : "green"}
              icon={<AlertTriangle size={20} />}
            />
          </div>

          <ChartCard
            title="95% of requests answered within"
            summary={r ? `Every ${every(r.stepMinutes)}, ${period}` : "\u00a0"}
            table={table}
            onToggleTable={() => setTable((t) => !t)}
            state={report}
            height={230}
          >
            {r &&
              (points.length ? (
                <LineChart
                  data={points}
                  from={now - r.hours * HOUR}
                  to={now}
                  step={r.stepMinutes * 60_000}
                  format={fmtMs}
                  limit={{ name: "Limit", value: limit }}
                  title={`Time within which 95% of requests were answered, ${period}`}
                  valueName="95% within"
                  noteName="Requests"
                  showTable={table}
                />
              ) : (
                <Empty icon={<Activity size={28} />} title="Nothing measured yet">
                  The line starts with the first requests of this period.
                </Empty>
              ))}
          </ChartCard>

          <div className="speed-lists">
            <section className="card">
              <div className="card-head">
                <div>
                  <h2>Slowest addresses</h2>
                  <div className="muted small">Addresses with fewer than {ENOUGH} requests come last.</div>
                </div>
              </div>
              {!r ? (
                <TableSkeleton head={["Address", "95% within", "Half within", "Slowest", "Requests", "Errors"]} rows={FIRST_ROWS} lines={1} />
              ) : !rows.length ? (
                <Empty icon={<Timer size={28} />} title="Nothing measured yet">
                  Every address the apps call appears here with its answer times.
                </Empty>
              ) : (
                <>
                  <div className={`table-wrap${report.loading ? " is-reloading" : ""}`}>
                    <table className="table table-cards">
                      <thead>
                        <tr>
                          <th>Address</th>
                          <th className="num">95% within</th>
                          <th className="num">Half within</th>
                          <th className="num">Slowest</th>
                          <th className="num">Requests</th>
                          <th className="num">Errors</th>
                        </tr>
                      </thead>
                      <tbody>
                        {(all ? rows : rows.slice(0, FIRST_ROWS)).map((x) => (
                          <tr key={`${x.method} ${x.route}`}>
                            <td>
                              <span className="speed-route">
                                <b>{x.method}</b> {address(x.route)}
                              </span>
                              {x.p95Ms !== null && x.p95Ms > limit && x.requests >= ENOUGH && <Badge tone="red">Above the limit</Badge>}
                            </td>
                            <td data-label="95% within" className="num">{fmtMs(x.p95Ms)}</td>
                            <td data-label="Half within" className="num">{fmtMs(x.p50Ms)}</td>
                            <td data-label="Slowest" className="num">{fmtMs(x.maxMs)}</td>
                            <td data-label="Requests" className="num">{count(x.requests)}</td>
                            <td data-label="Errors" className="num">{x.errors ? `${count(x.errors)} (${Number(errorShare(x).toFixed(1))}%)` : "0"}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                  {rows.length > FIRST_ROWS && (
                    <div className="speed-more">
                      <Button size="sm" onClick={() => setAll((v) => !v)}>
                        {all ? "Show the slowest only" : `Show all ${count(rows.length)} addresses`}
                      </Button>
                    </div>
                  )}
                </>
              )}
            </section>

            <section className="card">
              <div className="card-head">
                <div>
                  <h2>Parts of the server</h2>
                  <div className="muted small">As the server that sent this page sees them.</div>
                </div>
              </div>
              {!r ? (
                <ListSkeleton rows={6} picture={false} />
              ) : (
                <ul className="list speed-parts">
                  {parts(r).map((p) => (
                    <li key={p.name} className="speed-part">
                      <div className="list-main">
                        <div className="cell-title">{p.name}</div>
                        <div className="cell-sub">{p.detail}</div>
                      </div>
                      <Badge tone={p.tone}>{p.state}</Badge>
                    </li>
                  ))}
                </ul>
              )}
            </section>
          </div>
        </>
      )}
    </>
  );
}
