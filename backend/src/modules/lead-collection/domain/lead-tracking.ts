import { LEAD_TRACKING } from "./lead-collection.constants";

/**
 * The route maths, kept free of the model layer so the filtering rules that decide
 * what counts as real movement can be tested directly.
 *
 * A phone's GPS is noisy in exactly the ways that inflate a distance total:
 * it drifts by a few metres while stationary, and it occasionally reports a
 * wild fix from a cell tower. Both are rejected here rather than plotted.
 */

export interface RawFix {
  lat: number;
  lng: number;
  accuracy?: number | null;
  speed?: number | null;
  heading?: number | null;
  altitude?: number | null;
  recordedAt: Date;
  source?: string;
}

export interface AcceptedFix extends RawFix {
  metresFromPrevious: number;
}

export interface RejectedFix {
  recordedAt: Date;
  reason:
    | "out_of_range"
    | "null_island"
    | "inaccurate"
    | "impossible_speed"
    | "spike"
    | "not_moved"
    | "out_of_order";
}

export interface TimelineLeg {
  /** `gap`: no fixes for longer than `maxGapMinutes`, and the agent ended up elsewhere. */
  kind: "move" | "stop" | "gap";
  startedAt: Date;
  endedAt: Date;
  minutes: number;
  km: number;
  from: { lat: number; lng: number };
  to: { lat: number; lng: number };
}

export interface VisitedPlace {
  lat: number;
  lng: number;
  arrivedAt: Date;
  leftAt: Date;
  minutes: number;
  fixes: number;
  /** Average accuracy, in metres, of the fixes taken during the stay (null when none reported one). */
  accuracy: number | null;
}

const EARTH_RADIUS_M = 6_371_000;

const toRad = (deg: number): number => (deg * Math.PI) / 180;

/**
 * Metres between two fixes. Unrounded on purpose: the platform's shared
 * `haversineDistance` rounds to 0.1 km, and summing hundreds of legs at that
 * resolution would bury every short walk inside the rounding error.
 */
export const metresBetween = (
  lat1: number,
  lng1: number,
  lat2: number,
  lng2: number,
): number => {
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return EARTH_RADIUS_M * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
};

const isPlottable = (fix: RawFix): boolean =>
  Number.isFinite(fix.lat) &&
  Number.isFinite(fix.lng) &&
  Math.abs(fix.lat) <= 90 &&
  Math.abs(fix.lng) <= 180;

const finiteAccuracy = (value: number | null | undefined): number | null =>
  typeof value === "number" && Number.isFinite(value) ? Math.round(value) : null;

/** Mean accuracy in metres of the fixes that reported one. */
const averageAccuracy = (fixes: { accuracy?: number | null }[]): number | null => {
  const known = fixes
    .map((fix) => fix.accuracy)
    .filter((value): value is number => typeof value === "number" && Number.isFinite(value));
  return known.length ? Math.round(known.reduce((sum, v) => sum + v, 0) / known.length) : null;
};

const minutesBetween = (from: Date, to: Date): number =>
  (to.getTime() - from.getTime()) / 60_000;

const round = (value: number, places = 2): number => {
  const factor = 10 ** places;
  return Math.round(value * factor) / factor;
};

/**
 * Applies the quality gates in order, carrying the last *accepted* fix forward
 * so a rejected point never becomes the baseline for the next comparison.
 * `previous` lets a batch continue from what is already stored for the day.
 */
/** A fix's own accuracy radius in metres, or 0 when the phone did not report one. */
const accuracyOf = (fix: { accuracy?: number | null }): number =>
  typeof fix.accuracy === "number" && Number.isFinite(fix.accuracy) && fix.accuracy > 0
    ? fix.accuracy
    : 0;

/**
 * How far apart two fixes must be before it counts as movement: at least
 * `minMovementMetres`, and at least the wider of their accuracy radii, since
 * two readings of the same spot can land that far apart.
 */
const movementThreshold = (
  a: { accuracy?: number | null },
  b: { accuracy?: number | null },
): number => Math.max(LEAD_TRACKING.minMovementMetres, accuracyOf(a) + accuracyOf(b));

type Baseline = { lat: number; lng: number; recordedAt: Date; accuracy?: number | null };

/**
 * Drops spikes: a fix that jumps away from the previous one while the next one
 * comes straight back. Each removal re-measures the following fix from the
 * one before the spike. `previous` is the stored fix a batch continues from.
 */
const removeSpikes = (
  accepted: AcceptedFix[],
  previous: Baseline | null,
): { kept: AcceptedFix[]; spikes: RejectedFix[] } => {
  const kept: AcceptedFix[] = [];
  const spikes: RejectedFix[] = [];
  let before: Baseline | null = previous;
  for (let i = 0; i < accepted.length; i++) {
    const fix = accepted[i];
    const next = accepted[i + 1];
    if (before && next) {
      const out = metresBetween(before.lat, before.lng, fix.lat, fix.lng);
      const back = metresBetween(fix.lat, fix.lng, next.lat, next.lng);
      const direct = metresBetween(before.lat, before.lng, next.lat, next.lng);
      const quick =
        minutesBetween(before.recordedAt, next.recordedAt) <= LEAD_TRACKING.spikeWindowMinutes;
      // Far out and far back, much longer than going direct: either an extreme detour, or a
      // clear one on a fix less accurate than both neighbours (a real turn has a good GPS fix).
      const detour = out + back;
      const worseThanNeighbours = accuracyOf(fix) > Math.max(accuracyOf(before), accuracyOf(next));
      if (
        quick &&
        Math.min(out, back) >= LEAD_TRACKING.spikeMinLegMetres &&
        (detour > LEAD_TRACKING.spikeDetourRatio * direct ||
          (worseThanNeighbours && detour > LEAD_TRACKING.spikeDetourRatioWhenInaccurate * direct))
      ) {
        spikes.push({ recordedAt: fix.recordedAt, reason: "spike" });
        continue;
      }
    }
    if (before) {
      // Re-measured from the fix actually kept before it (a spike may have been dropped in between).
      const metres = metresBetween(before.lat, before.lng, fix.lat, fix.lng);
      kept.push({ ...fix, metresFromPrevious: metres >= movementThreshold(before, fix) ? metres : 0 });
    } else {
      kept.push(fix);
    }
    before = fix;
  }
  return { kept, spikes };
};

export const filterFixes = (
  fixes: RawFix[],
  previous?: Baseline | null,
): { accepted: AcceptedFix[]; rejected: RejectedFix[] } => {
  const accepted: AcceptedFix[] = [];
  const rejected: RejectedFix[] = [];

  const ordered = [...fixes].sort(
    (a, b) => a.recordedAt.getTime() - b.recordedAt.getTime(),
  );

  let last: Baseline | null = previous ?? null;

  for (const fix of ordered) {
    if (!isPlottable(fix)) {
      rejected.push({ recordedAt: fix.recordedAt, reason: "out_of_range" });
      continue;
    }
    // 0,0 is the Atlantic; a device reports it when it has no fix at all.
    if (fix.lat === 0 && fix.lng === 0) {
      rejected.push({ recordedAt: fix.recordedAt, reason: "null_island" });
      continue;
    }
    if (
      fix.accuracy != null &&
      Number.isFinite(fix.accuracy) &&
      fix.accuracy > LEAD_TRACKING.maxAccuracyMetres
    ) {
      rejected.push({ recordedAt: fix.recordedAt, reason: "inaccurate" });
      continue;
    }

    if (!last) {
      accepted.push({ ...fix, metresFromPrevious: 0 });
      last = { lat: fix.lat, lng: fix.lng, recordedAt: fix.recordedAt, accuracy: fix.accuracy };
      continue;
    }

    const elapsedMinutes = minutesBetween(last.recordedAt, fix.recordedAt);
    if (elapsedMinutes <= 0) {
      rejected.push({ recordedAt: fix.recordedAt, reason: "out_of_order" });
      continue;
    }

    const metres = metresBetween(last.lat, last.lng, fix.lat, fix.lng);

    const kmph = metres / 1000 / (elapsedMinutes / 60);
    if (kmph > LEAD_TRACKING.maxSpeedKmph) {
      rejected.push({ recordedAt: fix.recordedAt, reason: "impossible_speed" });
      continue;
    }

    // Standing still still produces fixes. They add no distance, so the day's
    // total is distance travelled rather than accumulated jitter; one every
    // few minutes is kept to show the agent was still there. "Still" allows
    // for the fixes' own accuracy: indoors a phone drifts 20-50 m between reads.
    if (metres < movementThreshold(last, fix)) {
      if (elapsedMinutes >= LEAD_TRACKING.stillFixMinutes) {
        accepted.push({ ...fix, metresFromPrevious: 0 });
        last = { lat: fix.lat, lng: fix.lng, recordedAt: fix.recordedAt, accuracy: fix.accuracy };
        continue;
      }
      rejected.push({ recordedAt: fix.recordedAt, reason: "not_moved" });
      continue;
    }

    accepted.push({ ...fix, metresFromPrevious: metres });
    last = { lat: fix.lat, lng: fix.lng, recordedAt: fix.recordedAt, accuracy: fix.accuracy };
  }

  const { kept, spikes } = removeSpikes(accepted, previous ?? null);
  return {
    accepted: kept,
    rejected: [...rejected, ...spikes].sort((a, b) => a.recordedAt.getTime() - b.recordedAt.getTime()),
  };
};

export interface StoredFix {
  lat: number;
  lng: number;
  recordedAt: Date;
  accuracy?: number | null;
  metresFromPrevious?: number | null;
}

export interface DaySummary {
  date: string;
  fixes: number;
  totalKm: number;
  movingMinutes: number;
  idleMinutes: number;
  trackedMinutes: number;
  startedAt: Date | null;
  endedAt: Date | null;
  startLocation: { lat: number; lng: number } | null;
  endLocation: { lat: number; lng: number } | null;
  latest: { lat: number; lng: number; recordedAt: Date; accuracy: number | null } | null;
  route: { lat: number; lng: number; recordedAt: Date; accuracy: number | null }[];
  timeline: TimelineLeg[];
  visited: VisitedPlace[];
}

/**
 * Turns a day's stored fixes into the numbers the dashboards show.
 *
 * A stop is a run of consecutive fixes that never leaves `stopRadiusMetres`
 * of where the run began and lasts at least `stopMinutes`, however far apart
 * in time those fixes are. A silence before a fix that is still within
 * `silentStayMetres` extends the stop up to that fix. Anything else is
 * movement, except a gap longer than `maxGapMinutes` that ends somewhere
 * else: where the agent was is unknown, so it is shown as a gap and counts
 * toward neither moving nor idle time.
 */
export const summariseDay = (
  date: string,
  fixes: StoredFix[],
): DaySummary => {
  const ordered = [...fixes].sort(
    (a, b) => a.recordedAt.getTime() - b.recordedAt.getTime(),
  );

  const empty: DaySummary = {
    date,
    fixes: 0,
    totalKm: 0,
    movingMinutes: 0,
    idleMinutes: 0,
    trackedMinutes: 0,
    startedAt: null,
    endedAt: null,
    startLocation: null,
    endLocation: null,
    latest: null,
    route: [],
    timeline: [],
    visited: [],
  };
  if (!ordered.length) return empty;

  const first = ordered[0];
  const last = ordered[ordered.length - 1];

  const totalMetres = ordered.reduce(
    (sum, fix) => sum + Math.max(0, Number(fix.metresFromPrevious ?? 0)),
    0,
  );

  const timeline: TimelineLeg[] = [];
  const visited: VisitedPlace[] = [];
  let movingMinutes = 0;
  let idleMinutes = 0;

  let index = 0;
  while (index < ordered.length - 1) {
    const anchor = ordered[index];
    let end = index;

    // Extend while the agent stays within the stop radius of the anchor.
    // A long wait between two of these fixes is still the same stay.
    while (
      end + 1 < ordered.length &&
      metresBetween(
        anchor.lat,
        anchor.lng,
        ordered[end + 1].lat,
        ordered[end + 1].lng,
      ) <= LEAD_TRACKING.stopRadiusMetres
    )
      end += 1;

    // A silence before a fix close by: the agent stayed until then.
    const last = ordered[end];
    const after = ordered[end + 1];
    const stayedUntilAfter =
      after != null &&
      minutesBetween(last.recordedAt, after.recordedAt) >=
        LEAD_TRACKING.stopMinutes &&
      metresBetween(last.lat, last.lng, after.lat, after.lng) <=
        LEAD_TRACKING.silentStayMetres;
    const leftAt = stayedUntilAfter ? after.recordedAt : last.recordedAt;
    const dwell = minutesBetween(anchor.recordedAt, leftAt);

    if (dwell >= LEAD_TRACKING.stopMinutes) {
      idleMinutes += dwell;
      timeline.push({
        kind: "stop",
        startedAt: anchor.recordedAt,
        endedAt: leftAt,
        minutes: round(dwell, 1),
        km: 0,
        from: { lat: anchor.lat, lng: anchor.lng },
        to: { lat: last.lat, lng: last.lng },
      });
      visited.push({
        lat: round(anchor.lat, 6),
        lng: round(anchor.lng, 6),
        arrivedAt: anchor.recordedAt,
        leftAt,
        minutes: round(dwell, 1),
        fixes: end - index + 1,
        accuracy: averageAccuracy(ordered.slice(index, end + 1)),
      });
      // The next leg starts where this stay ended.
      index = stayedUntilAfter ? end + 1 : end;
      continue;
    }

    // Otherwise this fix and the next form a leg of travel.
    const next = ordered[index + 1];
    const gap = minutesBetween(anchor.recordedAt, next.recordedAt);
    const legMetres = Math.max(0, Number(next.metresFromPrevious ?? 0));
    const leg = {
      startedAt: anchor.recordedAt,
      endedAt: next.recordedAt,
      minutes: round(gap, 1),
      km: round(legMetres / 1000, 3),
      from: { lat: anchor.lat, lng: anchor.lng },
      to: { lat: next.lat, lng: next.lng },
    };

    if (gap <= LEAD_TRACKING.maxGapMinutes) {
      movingMinutes += gap;
      timeline.push({ kind: "move", ...leg });
    } else {
      timeline.push({ kind: "gap", ...leg });
    }
    index += 1;
  }

  return {
    date,
    fixes: ordered.length,
    totalKm: round(totalMetres / 1000, 2),
    movingMinutes: round(movingMinutes, 1),
    idleMinutes: round(idleMinutes, 1),
    trackedMinutes: round(
      minutesBetween(first.recordedAt, last.recordedAt),
      1,
    ),
    startedAt: first.recordedAt,
    endedAt: last.recordedAt,
    startLocation: { lat: first.lat, lng: first.lng },
    endLocation: { lat: last.lat, lng: last.lng },
    latest: {
      lat: last.lat,
      lng: last.lng,
      recordedAt: last.recordedAt,
      accuracy: finiteAccuracy(last.accuracy),
    },
    // Still fixes add nothing to the line, and road routing takes few points.
    route: ordered
      .filter((fix, i) => i === 0 || Number(fix.metresFromPrevious ?? 0) > 0)
      .map((fix) => ({
        lat: fix.lat,
        lng: fix.lng,
        recordedAt: fix.recordedAt,
        accuracy: finiteAccuracy(fix.accuracy),
      })),
    timeline,
    visited,
  };
};
