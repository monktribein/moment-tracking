import { Injectable, Logger, type OnApplicationBootstrap, type OnApplicationShutdown } from "@nestjs/common";
import type { NextFunction, Request, Response } from "express";
import { monitorEventLoopDelay } from "node:perf_hooks";
import { SqlService } from "../../database/sql/sql.service";
import { TableSwitch } from "../jobs/missing-table";
import { routeOf } from "../logging/safe-url";
import { CircuitBreaker } from "../resilience/circuit-breaker";
import { addLatency, BUCKET_COUNT, emptyLatency, LATENCY_LIMITS_MS, quantile, recordLatency, type RouteLatency } from "./latency";

export const WINDOW_MS = 5 * 60_000;
const SAVE_EVERY_MS = 60_000;
/** Requests a window needs before its p95 says anything. */
const MIN_REQUESTS_TO_WARN = 50;

const positive = (value: string | undefined, fallback: number): number => (Number(value) > 0 ? Number(value) : fallback);

export interface LatencySummary {
  requests: number;
  errors: number;
  avgMs: number;
  p50Ms: number | null;
  p95Ms: number | null;
  p99Ms: number | null;
  maxMs: number;
}

export interface LatencyReport {
  hours: number;
  overall: LatencySummary;
  /** Minutes from one point of the timeline to the next. A point without requests is left out. */
  stepMinutes: number;
  timeline: { at: string; requests: number; p95Ms: number | null }[];
  routes: (LatencySummary & { method: string; route: string })[];
}

/** Adds up any number of saved windows in the database. */
const SUMS = `sum(requests)::int AS requests, sum(errors)::int AS errors, sum(total_ms) AS total_ms, max(max_ms) AS max_ms,
  ARRAY[${Array.from({ length: BUCKET_COUNT }, (_, i) => `coalesce(sum(buckets[${i + 1}]), 0)::int`).join(", ")}] AS buckets`;

/** Minutes that one point of the chart may stand for, all of them made of whole 5-minute windows. */
const STEPS = [5, 10, 15, 30, 60, 120, 180, 240];
/** At most 100 points, whatever the period: 5 minutes each for a few hours, longer for days. */
const stepFor = (hours: number): number => (STEPS.find((minutes) => (hours * 60) / minutes <= 100) ?? 360) * 60_000;
/** Steps of several hours start at midnight in India (5 h 30 min before UTC), not at half past five. */
const IST_MS = 19_800_000;

const splitKey = (key: string): { method: string; route: string } => {
  const [method, ...route] = key.split("|");
  return { method, route: route.join("|") };
};

/**
 * Measures how long the API takes to answer. Every request is counted under its route; the counts go to
 * leads.api_latency once a minute, added up over all servers, and the p95 of any period is worked out
 * from them. A 5-minute window with a p95 above P95_ALERT_MS writes a warning to the log and, when
 * ALERT_WEBHOOK_URL is set, posts it there (Slack, Google Chat, Discord and similar take this format).
 */
@Injectable()
export class MetricsService implements OnApplicationBootstrap, OnApplicationShutdown {
  private readonly logger = new Logger(MetricsService.name);
  private readonly table = new TableSwitch();
  /** Counted but not saved yet: "window|METHOD|route". */
  private pending = new Map<string, RouteLatency>();
  /** Since this server started, for GET /api/metrics: "METHOD|route". */
  private readonly sinceStart = new Map<string, RouteLatency>();
  private readonly lag = monitorEventLoopDelay({ resolution: 20 });
  private timer: NodeJS.Timeout | null = null;
  private saving: Promise<void> | null = null;
  private inFlight = 0;

  constructor(private readonly sql: SqlService) {
    sql.beforeClosing(() => this.save());
  }

  onApplicationBootstrap(): void {
    this.lag.enable();
    this.timer = setInterval(() => void this.save(), SAVE_EVERY_MS).unref();
  }

  onApplicationShutdown(): void {
    if (this.timer) clearInterval(this.timer);
    this.lag.disable();
  }

  /** Counts every request. Must be the first middleware, so the time includes all others. */
  middleware() {
    return (request: Request, response: Response, next: NextFunction): void => {
      if (request.method === "OPTIONS" || /^\/api\/(health|metrics)\b/.test(request.path)) return next();
      const start = performance.now();
      this.inFlight += 1;
      let counted = false;
      const done = () => {
        if (counted) return;
        counted = true;
        this.inFlight -= 1;
        // The route's pattern, never the address itself: ids would make every request its own line.
        this.record(request.method, routeOf(request) ?? "(no route)", performance.now() - start, response.statusCode);
      };
      response.once("finish", done);
      response.once("close", done); // the caller went away before the answer was ready
      next();
    };
  }

  record(method: string, route: string, ms: number, status: number, at = Date.now()): void {
    const window = Math.floor(at / WINDOW_MS) * WINDOW_MS;
    for (const [map, key] of [
      [this.pending, `${window}|${method}|${route}`],
      [this.sinceStart, `${method}|${route}`],
    ] as const) {
      let l = map.get(key);
      if (!l) map.set(key, (l = emptyLatency()));
      recordLatency(l, ms, status >= 500);
    }
  }

  /** Adds this server's counts to the shared table. What cannot be saved is kept for the next try. */
  save(): Promise<void> {
    this.saving ??= this.saveNow().finally(() => (this.saving = null));
    return this.saving;
  }

  private async saveNow(): Promise<void> {
    const batch = this.pending;
    if (!batch.size) return;
    this.pending = new Map();
    const rows = [...batch].map(([key, l]) => {
      const at = key.indexOf("|");
      return { window_start: new Date(Number(key.slice(0, at))).toISOString(), ...splitKey(key.slice(at + 1)), requests: l.requests, errors: l.errors, total_ms: l.totalMs, max_ms: l.maxMs, buckets: l.buckets };
    });
    try {
      await this.table.use(
        () =>
          this.sql.exec(
            `INSERT INTO leads.api_latency (window_start, method, route, requests, errors, total_ms, max_ms, buckets)
             SELECT window_start, method, route, requests, errors, total_ms, max_ms, buckets
               FROM jsonb_to_recordset($1::jsonb) AS r(window_start timestamptz, method text, route text, requests integer, errors integer, total_ms double precision, max_ms double precision, buckets integer[])
             ON CONFLICT (window_start, method, route) DO UPDATE SET
               requests = api_latency.requests + excluded.requests, errors = api_latency.errors + excluded.errors,
               total_ms = api_latency.total_ms + excluded.total_ms, max_ms = greatest(api_latency.max_ms, excluded.max_ms),
               buckets = ARRAY(SELECT coalesce(a, 0) + coalesce(b, 0) FROM unnest(api_latency.buckets, excluded.buckets) WITH ORDINALITY AS u(a, b, i) ORDER BY i)`,
            [JSON.stringify(rows)],
          ),
        () => 0,
      );
    } catch (error) {
      this.logger.warn(`Response times not saved, trying again in a minute: ${(error as Error).message}`);
      for (const [key, l] of batch) this.pending.set(key, addLatency(this.pending.get(key) ?? emptyLatency(), l));
    }
  }

  /** p50/p95/p99 of the last `hours`: overall, over time and for each route (slowest p95 first). */
  async report(hours: number): Promise<LatencyReport> {
    await this.save();
    const step = stepFor(hours);
    const since = `FROM leads.api_latency WHERE window_start >= now() - $1 * interval '1 hour'`;
    const { routes, times } = await this.table.use(
      async () => ({
        routes: await this.sql.all<RouteLatency & { method: string; route: string }>(`SELECT method, route, ${SUMS} ${since} GROUP BY method, route`, [hours]),
        times: await this.sql.all<RouteLatency & { at: number }>(`SELECT floor((extract(epoch FROM window_start) * 1000 + ${IST_MS}) / $2)::double precision * $2 - ${IST_MS} AS at, ${SUMS} ${since} GROUP BY 1 ORDER BY 1`, [hours, step]),
      }),
      // Before migration 0030: what this server has counted since it started.
      () => ({
        routes: [...this.sinceStart].map(([key, l]) => ({ ...splitKey(key), ...l })),
        times: [] as (RouteLatency & { at: number })[],
      }),
    );
    return {
      hours,
      overall: summary(routes.reduce<RouteLatency>((sum, r) => addLatency(sum, r), emptyLatency())),
      stepMinutes: step / 60_000,
      timeline: times.map((t) => ({ at: new Date(Number(t.at)).toISOString(), requests: t.requests, p95Ms: quantile(t, 0.95) })),
      routes: routes.map((r) => ({ method: r.method, route: r.route, ...summary(r) })).sort((a, b) => (b.p95Ms ?? 0) - (a.p95Ms ?? 0)),
    };
  }

  /** Looks at the last finished window; called every 5 minutes on one server. Returns the warning it gave, if any. */
  async checkP95(now = Date.now()): Promise<string | null> {
    const limit = positive(process.env.P95_ALERT_MS, 1_500);
    const window = new Date(Math.floor(now / WINDOW_MS) * WINDOW_MS - WINDOW_MS);
    const rows = await this.table.use(
      () => this.sql.all<RouteLatency & { method: string; route: string }>(`SELECT method, route, requests, errors, total_ms, max_ms, buckets FROM leads.api_latency WHERE window_start = $1`, [window]),
      () => [],
    );
    const all = rows.reduce((sum, row) => addLatency(sum, row), emptyLatency());
    const p95 = quantile(all, 0.95);
    if (all.requests < MIN_REQUESTS_TO_WARN || p95 === null || p95 <= limit) return null;
    const slowest = rows
      .filter((r) => r.requests >= 5)
      .map((r) => ({ name: `${r.method} ${r.route}`, p95: quantile(r, 0.95) ?? 0 }))
      .sort((a, b) => b.p95 - a.p95)
      .slice(0, 3)
      .map((r) => `${r.name} (${r.p95} ms)`);
    const text = `API p95 was ${p95} ms (limit ${limit} ms) for ${all.requests} requests in the 5 minutes from ${window.toISOString()}. Slowest: ${slowest.join(", ") || "no single route"}.`;
    this.logger.warn(text);
    const webhook = process.env.ALERT_WEBHOOK_URL?.trim();
    if (webhook)
      await fetch(webhook, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ text, content: text }), signal: AbortSignal.timeout(5_000) }).then(
        (r) => (r.ok ? undefined : this.logger.warn(`Alert webhook answered ${r.status}`)),
        (error: Error) => this.logger.warn(`Alert webhook not reached: ${error.message}`),
      );
    return text;
  }

  /** Keeps two weeks. */
  purge(): Promise<number> {
    return this.table.use(
      () => this.sql.exec(`DELETE FROM leads.api_latency WHERE window_start < now() - interval '14 days'`),
      () => 0,
    );
  }

  /** The Prometheus text format, for a monitoring service that collects GET /api/metrics. This server only. */
  prometheus(extra: Record<string, number> = {}): string {
    const label = (text: string) => text.replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/\n/g, " ");
    const lines = ["# HELP http_request_duration_seconds Time to answer a request.", "# TYPE http_request_duration_seconds histogram"];
    const errors = ["# HELP http_request_errors_total Requests answered with status 500 or higher.", "# TYPE http_request_errors_total counter"];
    for (const [key, l] of this.sinceStart) {
      const { method, route } = splitKey(key);
      const labels = `method="${label(method)}",route="${label(route)}"`;
      let sum = 0;
      LATENCY_LIMITS_MS.forEach((ms, i) => lines.push(`http_request_duration_seconds_bucket{${labels},le="${ms / 1000}"} ${(sum += l.buckets[i])}`));
      lines.push(`http_request_duration_seconds_bucket{${labels},le="+Inf"} ${l.requests}`, `http_request_duration_seconds_sum{${labels}} ${(l.totalMs / 1000).toFixed(3)}`, `http_request_duration_seconds_count{${labels}} ${l.requests}`);
      errors.push(`http_request_errors_total{${labels}} ${l.errors}`);
    }
    const gauge = (name: string, help: string, value: number) => [`# HELP ${name} ${help}`, `# TYPE ${name} gauge`, `${name} ${value}`];
    const circuits = CircuitBreaker.snapshots().map((c) => `circuit_open{service="${label(c.name)}"} ${c.state === "closed" ? 0 : 1}`);
    return [
      ...lines,
      ...errors,
      ...gauge("http_requests_in_flight", "Requests being answered right now.", this.inFlight),
      ...gauge("nodejs_eventloop_lag_p99_seconds", "How late the event loop runs (99th percentile).", Number((this.lag.percentile(99) / 1e9 || 0).toFixed(4))),
      ...gauge("process_resident_memory_bytes", "Memory in use.", process.memoryUsage().rss),
      // Tells several servers, and the servers of an old and a new release, apart (tools/deploy-backend.mjs).
      ...gauge("process_start_time_seconds", "When this server started.", Number(((Date.now() - process.uptime() * 1000) / 1000).toFixed(2))),
      ...(circuits.length ? ["# HELP circuit_open 1 while calls to this outside service are paused.", "# TYPE circuit_open gauge", ...circuits] : []),
      ...Object.entries(extra).flatMap(([name, value]) => gauge(name, name.replace(/_/g, " "), value)),
      "",
    ].join("\n");
  }
}

function summary(l: RouteLatency): LatencySummary {
  return {
    requests: l.requests,
    errors: l.errors,
    avgMs: l.requests ? Math.round(l.totalMs / l.requests) : 0,
    p50Ms: quantile(l, 0.5),
    p95Ms: quantile(l, 0.95),
    p99Ms: quantile(l, 0.99),
    maxMs: Math.round(l.maxMs),
  };
}
