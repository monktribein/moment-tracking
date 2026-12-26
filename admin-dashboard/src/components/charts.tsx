import { useId, useState, type KeyboardEvent, type ReactNode } from "react";
import { Link } from "react-router-dom";
import { fmtDateTime, fmtTime } from "../format";
import { useWidth } from "../hooks";
import { BlockSkeleton } from "./Skeleton";
import { ErrorBox } from "./ui";

/** Chart colours: one accent for single-series charts and meters, with a lighter step of it as the track. */
export const VIZ = { accent: "#1e40af", track: "#dbe4ff", grid: "#e9ebf0", axis: "#cfd3dc" };

// ── Ring meter ─────────────────────────────────────────────────────────────────

/** One count against its whole, as a ring: "2 of 4". */
export function RingMeter({ value, total, label, hint, to }: { value: number; total: number; label: string; hint?: string; to?: string }) {
  const share = total > 0 ? Math.min(1, Math.max(0, value / total)) : 0;
  const r = 42;
  const circumference = 2 * Math.PI * r;
  const body = (
    <>
      <span className="ring-figure">
        <svg viewBox="0 0 100 100" aria-hidden="true">
          <circle cx="50" cy="50" r={r} fill="none" stroke={VIZ.track} strokeWidth="9" />
          {share > 0 && (
            <circle
              className="ring-fill"
              cx="50"
              cy="50"
              r={r}
              fill="none"
              stroke={VIZ.accent}
              strokeWidth="9"
              strokeLinecap="round"
              strokeDasharray={`${circumference * share} ${circumference}`}
              transform="rotate(-90 50 50)"
            />
          )}
        </svg>
        <span className="ring-center">
          <b>{value}</b>
          <small>of {total}</small>
        </span>
      </span>
      <span className="ring-label">{label}</span>
      {hint && <span className="ring-hint">{hint}</span>}
    </>
  );
  const name = `${label}: ${value} of ${total}${total ? ` (${Math.round(share * 100)}%)` : ""}`;
  return to ? (
    <Link to={to} className="ring clickable" aria-label={name}>
      {body}
    </Link>
  ) : (
    <div className="ring" role="img" aria-label={name}>
      {body}
    </div>
  );
}

// ── Column chart ───────────────────────────────────────────────────────────────

export interface Column {
  key: string;
  /** Short axis label, e.g. "24 Nov". */
  label: string;
  /** Full label for the tooltip and table, e.g. "Tue, 24 Nov". */
  fullLabel: string;
  value: number;
}

/** Step of 1, 2 or 5 × 10ⁿ giving about `count` ticks up to `max`. */
function niceStep(max: number, count: number, wholeNumbers: boolean): number {
  const raw = max / count;
  const power = 10 ** Math.floor(Math.log10(raw));
  const step = [1, 2, 5, 10].map((m) => m * power).find((s) => s >= raw) ?? 10 * power;
  return wholeNumbers ? Math.max(1, Math.round(step)) : step;
}

const columnPath = (x: number, y: number, w: number, h: number) => {
  const r = Math.min(4, w / 2, h);
  return `M${x},${y + h}V${y + r}Q${x},${y} ${x + r},${y}H${x + w - r}Q${x + w},${y} ${x + w},${y + r}V${y + h}Z`;
};

/**
 * One series over time as thin columns: hairline grid, rounded caps, a tooltip per column
 * (hover or keyboard focus), the highest and latest values labelled, and a table view.
 */
export function ColumnChart({
  data,
  format,
  wholeNumbers = false,
  title,
  showTable,
}: {
  data: Column[];
  format: (value: number) => string;
  wholeNumbers?: boolean;
  title: string;
  showTable: boolean;
}) {
  const [ref, width] = useWidth();
  const [active, setActive] = useState<number | null>(null);

  if (showTable)
    return (
      <div ref={ref} className="viz-table-wrap">
        <table className="viz-table">
          <caption className="sr-only">{title}</caption>
          <thead>
            <tr>
              <th scope="col">Day</th>
              <th scope="col" className="num">
                Value
              </th>
            </tr>
          </thead>
          <tbody>
            {data.map((d) => (
              <tr key={d.key}>
                <td>{d.fullLabel}</td>
                <td className="num">{format(d.value)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    );

  const height = 210;
  const pad = { top: 22, right: 6, bottom: 26, left: 40 };
  const plotW = Math.max(0, width - pad.left - pad.right);
  const plotH = height - pad.top - pad.bottom;
  const peak = Math.max(0, ...data.map((d) => d.value));
  const step = niceStep(peak || (wholeNumbers ? 4 : 1), 4, wholeNumbers);
  const top = Math.max(step, Math.ceil(peak / step) * step);
  const ticks: number[] = [];
  for (let i = 0; i * step <= top + step / 2; i += 1) ticks.push(Number((i * step).toFixed(6)));
  const band = data.length ? plotW / data.length : 0;
  const barW = Math.max(2, Math.min(24, band * 0.62));
  const y = (v: number) => pad.top + plotH - (v / top) * plotH;
  // As many day names as fit side by side.
  const labelW = Math.max(0, ...data.map((d) => d.label.length)) * 6.4 + 8;
  const labelEvery = Math.max(1, Math.ceil(labelW / Math.max(band, 1)));
  const peakIndex = peak > 0 ? data.findIndex((d) => d.value === peak) : -1;
  const lastIndex = data.length - 1;
  const labelled = new Set([peakIndex, data[lastIndex]?.value > 0 ? lastIndex : -1].filter((i) => i >= 0));
  // Axis ticks are plain clean numbers (0, 10, 20); the chart title carries the unit.
  const tickText = (t: number) => String(Number(t.toFixed(2)));
  const hovered = active !== null ? data[active] : null;

  return (
    <div ref={ref} className="viz-plot" onPointerLeave={() => setActive(null)}>
      {width > 0 && (
        <svg width={width} height={height} role="img" aria-label={`${title}. Use the table view for every value.`}>
          {ticks.map((t) => (
            <g key={t}>
              <line x1={pad.left} x2={width - pad.right} y1={y(t)} y2={y(t)} stroke={t === 0 ? VIZ.axis : VIZ.grid} strokeWidth="1" shapeRendering="crispEdges" />
              <text x={pad.left - 8} y={y(t)} dy="0.32em" textAnchor="end" className="viz-tick">
                {tickText(t)}
              </text>
            </g>
          ))}
          {data.map((d, i) => {
            const cx = pad.left + band * i + band / 2;
            const h = (d.value / top) * plotH;
            const isActive = active === i;
            return (
              <g key={d.key}>
                {h > 0 && <path d={columnPath(cx - barW / 2, y(d.value), barW, h)} fill={VIZ.accent} opacity={active === null || isActive ? 1 : 0.55} />}
                {labelled.has(i) && h > 0 && (
                  <text x={cx} y={y(d.value) - 6} textAnchor="middle" className="viz-value">
                    {format(d.value)}
                  </text>
                )}
                {(i % labelEvery === 0 || i === lastIndex) && (i === lastIndex || lastIndex - i >= labelEvery) && (
                  <text x={cx} y={height - 8} textAnchor="middle" className="viz-tick">
                    {d.label}
                  </text>
                )}
                {/* The whole column band is the hit area, not just the painted bar. */}
                <rect
                  x={pad.left + band * i}
                  y={pad.top}
                  width={band}
                  height={plotH}
                  fill="transparent"
                  tabIndex={0}
                  aria-label={`${d.fullLabel}: ${format(d.value)}`}
                  onPointerEnter={() => setActive(i)}
                  onFocus={() => setActive(i)}
                  onBlur={() => setActive(null)}
                  className="viz-hit"
                />
              </g>
            );
          })}
        </svg>
      )}
      {hovered && active !== null && (
        <div
          className="viz-tooltip"
          style={{ left: Math.min(Math.max(pad.left + band * active + band / 2, 60), width - 60), top: Math.max(4, y(hovered.value) - 52) }}
          aria-hidden="true"
        >
          <b>{format(hovered.value)}</b>
          <span>{hovered.fullLabel}</span>
        </div>
      )}
    </div>
  );
}

// ── Line chart ─────────────────────────────────────────────────────────────────

export interface Point {
  /** Milliseconds since 1970. */
  at: number;
  value: number;
  /** What the value stands on, e.g. "214 requests", for the tooltip. */
  note: string;
  /** The same as a bare number, for the table, whose column has a heading. */
  noteValue: string;
}

const MINUTE = 60_000;
const DAY = 24 * 60 * MINUTE;
/** Distances between two time labels, in minutes: only clean ones. */
const TIME_STEPS = [10, 30, 60, 180, 360, 720, 1440, 2880, 4320, 7200].map((m) => m * MINUTE);

/** Clean times (full hours, midnights) between two moments, at least a `count`th of the way apart. */
function timeTicks(from: number, to: number, count: number): { at: number; label: string }[] {
  const step = TIME_STEPS.find((s) => (to - from) / s <= count) ?? TIME_STEPS[TIME_STEPS.length - 1];
  const ticks: { at: number; label: string }[] = [];
  for (let at = new Date(from).setHours(0, 0, 0, 0); at <= to; at += step) {
    const d = new Date(at);
    const midnight = d.getHours() === 0 && d.getMinutes() === 0;
    if (at >= from) ticks.push({ at, label: midnight || step >= DAY ? d.toLocaleDateString([], { day: "numeric", month: "short" }) : fmtTime(d) });
  }
  return ticks;
}

/**
 * One value over time as a line: a crosshair with a tooltip (pointer, or the arrow keys once it has
 * the focus), a dashed line for the limit, the highest and latest values labelled, a gap where nothing
 * was measured, and a table view.
 */
export function LineChart({
  data,
  from,
  to,
  step,
  format,
  limit,
  title,
  valueName,
  noteName,
  showTable,
}: {
  data: Point[];
  from: number;
  to: number;
  /** Milliseconds from one point to the next; a longer way than this is a gap. */
  step: number;
  format: (value: number) => string;
  limit: { name: string; value: number };
  title: string;
  valueName: string;
  noteName: string;
  showTable: boolean;
}) {
  const [ref, width] = useWidth();
  const [active, setActive] = useState<number | null>(null);
  const limitText = `${limit.name} ${format(limit.value)}`;

  if (showTable)
    return (
      <div ref={ref} className="viz-table-wrap">
        <table className="viz-table">
          <caption className="sr-only">{title}</caption>
          <thead>
            <tr>
              <th scope="col">Time</th>
              <th scope="col" className="num">
                {valueName} ({limitText.toLowerCase()})
              </th>
              <th scope="col" className="num">
                {noteName}
              </th>
            </tr>
          </thead>
          <tbody>
            {[...data].reverse().map((d) => (
              <tr key={d.at}>
                <td>{fmtDateTime(d.at)}</td>
                <td className="num">{format(d.value)}</td>
                <td className="num">{d.noteValue}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    );

  const height = 230;
  const pad = { top: 24, right: 10, bottom: 26, left: 54 };
  const plotW = Math.max(0, width - pad.left - pad.right);
  const plotH = height - pad.top - pad.bottom;
  const peak = Math.max(0, ...data.map((d) => d.value));
  // A limit far above everything measured would press the line flat on the axis: it is named below instead.
  const limitShown = peak >= limit.value * 0.35;
  const highest = Math.max(peak, limitShown ? limit.value : 0);
  const unit = niceStep(highest || 1, 4, true);
  const top = Math.max(unit, Math.ceil(highest / unit) * unit);
  const ticks = Array.from({ length: Math.round(top / unit) + 1 }, (_, i) => i * unit);
  const start = Math.min(from, data[0]?.at ?? from);
  const x = (at: number) => pad.left + ((at - start) / Math.max(1, to - start)) * plotW;
  const y = (v: number) => pad.top + plotH - (v / top) * plotH;

  // Pieces of the line: a new one starts after a gap. One point alone is drawn as a dot.
  const pieces: Point[][] = [];
  data.forEach((d, i) => {
    if (i && d.at - data[i - 1].at <= step * 1.5) pieces[pieces.length - 1].push(d);
    else pieces.push([d]);
  });
  const lastIndex = data.length - 1;
  const peakIndex = data.findIndex((d) => d.value === peak);
  const labelled = [...new Set(lastIndex >= 0 && Math.abs(x(data[lastIndex].at) - x(data[peakIndex].at)) > 70 ? [peakIndex, lastIndex] : [peakIndex])].filter((i) => i >= 0);
  const hovered = active === null ? null : data[active];
  const nearest = (clientX: number, box: DOMRect) => {
    const at = start + ((clientX - box.left) / Math.max(1, box.width)) * (to - start);
    let best = 0;
    data.forEach((d, i) => {
      if (Math.abs(d.at - at) < Math.abs(data[best].at - at)) best = i;
    });
    setActive(best);
  };
  const byKey = (e: KeyboardEvent) => {
    const move = { ArrowLeft: -1, ArrowRight: 1, Home: -data.length, End: data.length }[e.key];
    if (move === undefined) return;
    e.preventDefault();
    setActive((i) => Math.min(lastIndex, Math.max(0, (i ?? lastIndex) + move)));
  };

  return (
    <>
      <div ref={ref} className="viz-plot" style={{ minHeight: height }} onPointerLeave={() => setActive(null)}>
        {width > 0 && (
          <svg width={width} height={height} role="group" aria-label={`${title}. Use the table view for every value.`}>
            {ticks.map((t) => (
              <g key={t}>
                <line x1={pad.left} x2={width - pad.right} y1={y(t)} y2={y(t)} stroke={t === 0 ? VIZ.axis : VIZ.grid} strokeWidth="1" shapeRendering="crispEdges" />
                <text x={pad.left - 8} y={y(t)} dy="0.32em" textAnchor="end" className="viz-tick">
                  {t === 0 ? "0" : format(t)}
                </text>
              </g>
            ))}
            {timeTicks(start, to, Math.max(2, plotW / 78)).map((t) => (
              <text key={t.at} x={x(t.at)} y={height - 8} textAnchor={x(t.at) > width - 34 ? "end" : x(t.at) < pad.left + 20 ? "start" : "middle"} className="viz-tick">
                {t.label}
              </text>
            ))}
            {limitShown && <line x1={pad.left} x2={width - pad.right} y1={y(limit.value)} y2={y(limit.value)} className="viz-limit" />}
            {hovered && <line x1={x(hovered.at)} x2={x(hovered.at)} y1={pad.top} y2={pad.top + plotH} stroke={VIZ.axis} strokeWidth="1" shapeRendering="crispEdges" />}
            {pieces.map((piece) =>
              piece.length > 1 ? (
                <polyline key={piece[0].at} points={piece.map((d) => `${x(d.at).toFixed(1)},${y(d.value).toFixed(1)}`).join(" ")} fill="none" stroke={VIZ.accent} strokeWidth="2" strokeLinejoin="round" strokeLinecap="round" />
              ) : (
                <circle key={piece[0].at} cx={x(piece[0].at)} cy={y(piece[0].value)} r="4" className="viz-dot" />
              ),
            )}
            {labelled.map((i) => (
              <g key={i}>
                <circle cx={x(data[i].at)} cy={y(data[i].value)} r="4" className="viz-dot" />
                <text x={x(data[i].at)} y={y(data[i].value) - 10} textAnchor={x(data[i].at) > width - 40 ? "end" : x(data[i].at) < pad.left + 24 ? "start" : "middle"} className="viz-value viz-halo">
                  {format(data[i].value)}
                </text>
              </g>
            ))}
            {limitShown && (
              <text x={width - pad.right} y={y(limit.value) - 6} textAnchor="end" className="viz-tick viz-halo">
                {limitText}
              </text>
            )}
            {hovered && <circle cx={x(hovered.at)} cy={y(hovered.value)} r="5" className="viz-dot" />}
            {data.length > 0 && (
              <rect
                x={pad.left}
                y={pad.top}
                width={plotW}
                height={plotH}
                fill="transparent"
                className="viz-hit"
                tabIndex={0}
                role="img"
                aria-label={hovered ? `${fmtDateTime(hovered.at)}: ${format(hovered.value)}, ${hovered.note}` : `${title}. Highest ${format(peak)}, latest ${format(data[lastIndex].value)}. Arrow keys read the points.`}
                aria-live="polite"
                onPointerMove={(e) => nearest(e.clientX, e.currentTarget.getBoundingClientRect())}
                onPointerDown={(e) => nearest(e.clientX, e.currentTarget.getBoundingClientRect())}
                onKeyDown={byKey}
                onFocus={() => setActive((i) => i ?? lastIndex)}
                onBlur={() => setActive(null)}
              />
            )}
          </svg>
        )}
        {hovered && (
          <div className="viz-tooltip" style={{ left: Math.min(Math.max(x(hovered.at), 84), Math.max(84, width - 84)), ...(y(hovered.value) > 104 ? { bottom: height - y(hovered.value) + 12 } : { top: y(hovered.value) + 14 }) }} aria-hidden="true">
            <b>{format(hovered.value)}</b>
            <span>{hovered.note}</span>
            <span>{fmtDateTime(hovered.at)}</span>
            <span>{limitText}</span>
          </div>
        )}
      </div>
      {!limitShown && data.length > 0 && <p className="muted small viz-note">{limitText}: far above everything measured here, so its line is left out.</p>}
    </>
  );
}

// ── Chart card ─────────────────────────────────────────────────────────────────

/** A chart card: title and total, a Chart/Table switch, and the previous chart kept (dimmed) while it reloads. */
export function ChartCard({
  title,
  summary,
  table,
  onToggleTable,
  state,
  height = 210,
  children,
}: {
  title: string;
  summary: string;
  table: boolean;
  onToggleTable: () => void;
  state: { data?: unknown; error: Error | null; loading: boolean; reload: (silent?: boolean) => void };
  /** Of the chart, so nothing moves when it arrives. */
  height?: number;
  children: ReactNode;
}) {
  return (
    <section className="card chart-card">
      <div className="card-head">
        <div>
          <h2>{title}</h2>
          {summary && <div className="muted small">{summary}</div>}
        </div>
        <button type="button" className="chip" aria-pressed={table} onClick={onToggleTable} disabled={!state.data}>
          {table ? "Chart" : "Table"}
        </button>
      </div>
      {state.error && !state.data ? (
        <ErrorBox error={state.error} onRetry={() => state.reload()} />
      ) : !state.data ? (
        <BlockSkeleton height={height} />
      ) : (
        <div className={state.loading ? "chart-body reloading" : "chart-body"}>{children}</div>
      )}
    </section>
  );
}

// ── Segmented bar ──────────────────────────────────────────────────────────────

export interface Segment {
  key: string;
  label: string;
  value: number;
  color: string;
  /** Text colour inside the block: white, or near-black on light fills. */
  ink: string;
  to?: string;
}

/** One whole split into parts: share printed where it fits, names and counts in the legend below. */
export function SegmentedBar({ parts, emptyText }: { parts: Segment[]; emptyText: ReactNode }) {
  const [ref, width] = useWidth();
  const tipId = useId();
  const [active, setActive] = useState<string | null>(null);
  const total = parts.reduce((sum, p) => sum + p.value, 0);
  const shown = parts.filter((p) => p.value > 0);
  const pct = (v: number) => `${Math.round((v / (total || 1)) * 100)}%`;
  const current = shown.find((p) => p.key === active);
  const [tipX, setTipX] = useState(0);
  const show = (key: string, block: HTMLElement) => {
    setActive(key);
    setTipX(block.offsetLeft + block.offsetWidth / 2);
  };

  return (
    <div className="seg">
      <div ref={ref} className="seg-bar" onPointerLeave={() => setActive(null)}>
        {!total ? (
          <div className="seg-empty">{emptyText}</div>
        ) : (
          shown.map((p) => {
            const blockWidth = (p.value / total) * Math.max(0, width - 2 * (shown.length - 1));
            return (
              <div
                key={p.key}
                className={`seg-block${active && active !== p.key ? " dim" : ""}`}
                // Basis 0, so widths follow the values alone, not the text inside.
                style={{ flex: `${p.value} 1 0`, background: p.color, color: p.ink }}
                tabIndex={0}
                aria-label={`${p.label}: ${p.value} (${pct(p.value)})`}
                aria-describedby={active === p.key ? tipId : undefined}
                onPointerEnter={(e) => show(p.key, e.currentTarget)}
                onFocus={(e) => show(p.key, e.currentTarget)}
                onBlur={() => setActive(null)}
              >
                {blockWidth >= 40 && pct(p.value)}
              </div>
            );
          })
        )}
        {current && (
          <div id={tipId} role="tooltip" className="viz-tooltip seg-tip" style={{ left: Math.min(Math.max(tipX, 60), Math.max(60, width - 60)) }}>
            <b>{current.value}</b>
            <span>
              {current.label} · {pct(current.value)}
            </span>
          </div>
        )}
      </div>
      <ul className="seg-legend">
        {parts.map((p) => {
          const body = (
            <>
              <i style={{ background: p.color }} />
              <span>{p.label}</span>
              <b>{p.value}</b>
            </>
          );
          return <li key={p.key}>{p.to ? <Link to={p.to}>{body}</Link> : body}</li>;
        })}
      </ul>
    </div>
  );
}
