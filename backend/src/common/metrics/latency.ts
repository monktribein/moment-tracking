/**
 * Upper limits (ms) of the duration buckets. Response times are counted, not listed, so a busy server
 * needs no more memory than a quiet one, and the counts of several servers can simply be added.
 * Saved in leads.api_latency.buckets: add new limits at the end only, or old rows would be misread.
 */
export const LATENCY_LIMITS_MS = [5, 10, 25, 50, 75, 100, 150, 200, 300, 400, 500, 750, 1_000, 1_500, 2_000, 3_000, 5_000, 10_000, 30_000];
/** One more for everything slower than the last limit. */
export const BUCKET_COUNT = LATENCY_LIMITS_MS.length + 1;

export interface RouteLatency {
  requests: number;
  /** Answers with status 500 or higher. */
  errors: number;
  totalMs: number;
  maxMs: number;
  buckets: number[];
}

export const emptyLatency = (): RouteLatency => ({ requests: 0, errors: 0, totalMs: 0, maxMs: 0, buckets: new Array<number>(BUCKET_COUNT).fill(0) });

export function recordLatency(into: RouteLatency, ms: number, isError: boolean): void {
  const at = LATENCY_LIMITS_MS.findIndex((limit) => ms <= limit);
  into.buckets[at === -1 ? BUCKET_COUNT - 1 : at] += 1;
  into.requests += 1;
  into.totalMs += ms;
  if (isError) into.errors += 1;
  if (ms > into.maxMs) into.maxMs = ms;
}

export function addLatency(into: RouteLatency, more: RouteLatency): RouteLatency {
  into.requests += more.requests;
  into.errors += more.errors;
  into.totalMs += more.totalMs;
  into.maxMs = Math.max(into.maxMs, more.maxMs);
  more.buckets.forEach((n, i) => (into.buckets[i] = (into.buckets[i] ?? 0) + n));
  return into;
}

/**
 * The time that a share `q` of the requests stayed under (0.95 = p95), estimated inside its bucket and
 * never above the slowest request. Null without requests.
 */
export function quantile(l: Pick<RouteLatency, "buckets" | "maxMs">, q: number): number | null {
  const total = l.buckets.reduce((a, b) => a + b, 0);
  if (!total) return null;
  const rank = q * total;
  let below = 0;
  for (let i = 0; i < l.buckets.length; i++) {
    const n = l.buckets[i];
    if (n && below + n >= rank) {
      const from = i === 0 ? 0 : LATENCY_LIMITS_MS[i - 1];
      const to = Math.min(LATENCY_LIMITS_MS[i] ?? l.maxMs, Math.max(l.maxMs, from));
      return Math.round(Math.min(from + ((rank - below) / n) * (to - from), l.maxMs));
    }
    below += n;
  }
  return Math.round(l.maxMs);
}
