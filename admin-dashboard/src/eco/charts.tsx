import { useState, type ReactNode } from "react";
import { Loading, Skeleton } from "../components/Skeleton";
import { useWidth } from "../hooks";
import { words } from "./format";

export const ECO_COLORS = { blue: "#1e40af", blueBright: "#2563eb", orange: "#f97316", green: "#22c55e", amber: "#f59e0b", red: "#ef4444", violet: "#8b5cf6", gray: "#cbd5e1", teal: "#14b8a6" };

const monthShort = (ym: string) => {
  const [y, m] = ym.split("-").map(Number);
  return { m: new Date(y, m - 1, 1).toLocaleDateString("en-IN", { month: "short" }), y: String(y) };
};

/** Axis text for a daily point ("2026-12-15"): the day over the month. */
const dayShort = (ymd: string) => {
  const [y, m, d] = ymd.split("-").map(Number);
  return { m: String(d), y: new Date(y, m - 1, d).toLocaleDateString("en-IN", { month: "short" }) };
};

/** The top of the axis: a round number whose quarters are whole, because the charts count things. */
const niceMax = (v: number) => {
  for (let p = 1; ; p *= 10) {
    const top = [4, 8, 12, 20, 40, 60, 80, 100].find((k) => k * p >= v);
    if (top) return top * p;
  }
};
const compact = new Intl.NumberFormat("en-IN", { notation: "compact" });
const tickText = (t: number) => (t < 10_000 ? String(t) : compact.format(t));

/** Nothing to draw yet: said in the place the chart will have, so nothing moves when the first numbers come. */
const NoData = ({ text, height }: { text: string; height: number }) => (
  <p className="muted eco-no-data" style={{ minHeight: height }}>
    {text}
  </p>
);

/** A label for the hole of a ring: two lines when one would run into the ring. */
const ringLabel = (text: string): string[] => {
  const words = text.split(" ");
  if (text.length <= 13 || words.length < 2) return [text];
  const half = Math.ceil(words.length / 2);
  return [words.slice(0, half).join(" "), words.slice(half).join(" ")];
};

/**
 * Trend like the Eco Sor mock-ups: blue bars for one series, an orange line with dots for
 * the other. Data is `[{ month: "2026-11", ... }]`; empty months show as zero.
 * Daily data uses `{ day: "2026-12-15", ... }` instead of `month`.
 * All charts here take `loading`: a grey shape of the same size stands in until the numbers arrive.
 * Drawn at its real width, so the text is as large on a phone as on a wide screen.
 */
export function TrendChart({ data, bar, line, height = 230, loading }: { data: Record<string, unknown>[]; bar: { key: string; label: string }; line?: { key: string; label: string }; height?: number; loading?: boolean }) {
  const [hover, setHover] = useState<number | null>(null);
  const [ref, W] = useWidth();
  const shape = { width: "100%", aspectRatio: `560 / ${height}`, minHeight: 170 };
  const H = Math.max(170, Math.round((W * height) / 560));
  if (loading)
    return (
      <Loading className="eco-chart">
        <Skeleton width={150} height={12} style={{ margin: "4px auto 7px" }} />
        <Skeleton height="auto" style={{ ...shape, display: "block", borderRadius: 12 }} />
      </Loading>
    );
  const values = data.map((d) => [Number(d[bar.key]) || 0, line ? Number(d[line.key]) || 0 : 0]);
  const max = niceMax(Math.max(1, ...values.flat()));
  const left = 36;
  const bottom = 40;
  const top = 12;
  const plotW = Math.max(0, W - left - 8);
  const plotH = H - top - bottom;
  const step = plotW / Math.max(1, data.length);
  const bw = Math.min(46, step * 0.5);
  const y = (v: number) => top + plotH - (v / max) * plotH;
  const ticks = [0, 0.25, 0.5, 0.75, 1].map((t) => max * t);
  // As many names under the bars as fit, counted from the latest.
  const nameEvery = Math.max(1, Math.ceil(32 / Math.max(step, 1)));
  const points = values.map(([, l], i) => `${left + step * i + step / 2},${y(l)}`).join(" ");
  const tip = hover === null ? [] : [`${bar.label}: ${values[hover]?.[0] ?? 0}`, ...(line ? [`${line.label}: ${values[hover]?.[1] ?? 0}`] : [])];
  const tipW = Math.max(0, ...tip.map((t) => t.length)) * 6.6 + 18;

  return (
    <div className="eco-chart">
      <div className="eco-legend">
        <span><i style={{ background: ECO_COLORS.blueBright }} /> {bar.label}</span>
        {line && <span><i className="dot" style={{ background: ECO_COLORS.orange }} /> {line.label}</span>}
      </div>
      <div ref={ref} style={shape}>
        {W > 0 && (
          <svg viewBox={`0 0 ${W} ${H}`} role="img" aria-label={`${bar.label}${line ? ` and ${line.label}` : ""} by ${data[0]?.day ? "day" : "month"}`} onPointerLeave={() => setHover(null)}>
            {ticks.map((t) => (
              <g key={t}>
                <line x1={left} x2={W - 8} y1={y(t)} y2={y(t)} stroke="#e8ecf4" />
                <text x={left - 6} y={y(t) + 4} textAnchor="end" className="eco-axis">{tickText(t)}</text>
              </g>
            ))}
            {values.map(([b], i) => {
              const x = left + step * i + (step - bw) / 2;
              return (
                <g key={i} onPointerEnter={() => setHover(i)}>
                  <rect x={left + step * i} y={top} width={step} height={plotH} fill="transparent" />
                  <rect x={x} y={y(b)} width={bw} height={Math.max(0, top + plotH - y(b))} rx={5} fill={hover === i ? ECO_COLORS.blue : ECO_COLORS.blueBright} />
                </g>
              );
            })}
            {line && <polyline points={points} fill="none" stroke={ECO_COLORS.orange} strokeWidth={2.5} strokeLinejoin="round" />}
            {line && values.map(([, l], i) => <circle key={i} cx={left + step * i + step / 2} cy={y(l)} r={4.5} fill={ECO_COLORS.orange} stroke="#fff" strokeWidth={1.5} />)}
            {data.map((d, i) => {
              if ((data.length - 1 - i) % nameEvery) return null;
              const { m, y: yr } = d.day ? dayShort(String(d.day)) : monthShort(String(d.month));
              return (
                <text key={i} x={left + step * i + step / 2} y={H - 22} textAnchor="middle" className="eco-axis">
                  <tspan x={left + step * i + step / 2}>{m}</tspan>
                  <tspan x={left + step * i + step / 2} dy={13}>{yr}</tspan>
                </text>
              );
            })}
            {hover !== null && (
              <g transform={`translate(${Math.max(2, Math.min(W - tipW - 2, left + step * hover + step / 2 - tipW / 2))}, ${top})`} pointerEvents="none">
                <rect width={tipW} height={tip.length * 18 + 9} rx={6} fill="#0b1f4d" opacity={0.92} />
                {tip.map((t, i) => (
                  <text key={i} x={9} y={18 + i * 18} className="eco-tip">{t}</text>
                ))}
              </g>
            )}
          </svg>
        )}
      </div>
    </div>
  );
}

export interface DonutPart {
  key: string;
  label?: string;
  value: number;
  color: string;
}

/** A donut with the total (or a headline) in the middle and a legend with counts and shares. */
export function Donut({ parts, center, centerLabel, empty = "No data yet.", loading }: { parts: DonutPart[]; center?: ReactNode; centerLabel?: string; empty?: string; loading?: boolean }) {
  if (loading)
    return (
      <Loading className="eco-donut">
        <span className="sk sk-ring" aria-hidden="true" />
        <span className="eco-donut-legend">
          {Array.from({ length: parts.length || 3 }, (_, i) => (
            <Skeleton key={i} width={["85%", "70%", "78%"][i % 3]} height={13} style={{ margin: "3px 0" }} />
          ))}
        </span>
      </Loading>
    );
  const total = parts.reduce((s, p) => s + p.value, 0);
  const r = 52;
  const c = 2 * Math.PI * r;
  let offset = 0;
  if (!total) return <NoData text={empty} height={170} />;
  const label = ringLabel(centerLabel ?? "Total");
  return (
    <div className="eco-donut">
      <svg viewBox="0 0 140 140" role="img" aria-label={parts.map((p) => `${p.label ?? words(p.key)} ${p.value}`).join(", ")}>
        <circle cx="70" cy="70" r={r} fill="none" stroke="#eef2f7" strokeWidth="20" />
        {parts.filter((p) => p.value > 0).map((p) => {
          const len = (p.value / total) * c;
          const el = <circle key={p.key} cx="70" cy="70" r={r} fill="none" stroke={p.color} strokeWidth="20" strokeDasharray={`${len} ${c - len}`} strokeDashoffset={-offset} transform="rotate(-90 70 70)" />;
          offset += len;
          return el;
        })}
        <text x="70" y={label.length > 1 ? 65 : 68} textAnchor="middle" className="eco-donut-value">{center ?? total}</text>
        {label.map((text, i) => (
          <text key={i} x="70" y={(label.length > 1 ? 80 : 86) + i * 12} textAnchor="middle" className="eco-donut-label">{text}</text>
        ))}
      </svg>
      <ul className="eco-donut-legend">
        {parts.map((p) => (
          <li key={p.key}>
            <i style={{ background: p.color }} />
            <span>{p.label ?? words(p.key)} ({p.value})</span>
            <b>{Math.round((p.value / total) * 100)}%</b>
          </li>
        ))}
      </ul>
    </div>
  );
}

/** Vertical bars per category (e.g. complaints by category), each in its own colour. */
/** Upright bars leave each name a narrow column in a third-width panel: about this many letters fit on one line. */
const lettersUnder = (bars: number) => Math.floor((264 - 8 * (bars - 1)) / bars / 6);

/** Counts per category as upright bars, or as rows when the names are too long to stand under the bars. */
export function CategoryBars({ items, height = 170, loading }: { items: { key: string; label?: string; value: number }[]; height?: number; loading?: boolean }) {
  if (loading)
    return (
      <Loading className="eco-catbars" style={{ height }}>
        {[60, 95, 45, 75].map((h) => (
          <Skeleton key={h} height={`${h}%`} style={{ flex: 1, maxWidth: 56, margin: "0 auto", borderRadius: "6px 6px 0 0" }} />
        ))}
      </Loading>
    );
  const palette = [ECO_COLORS.blueBright, ECO_COLORS.orange, ECO_COLORS.green, ECO_COLORS.violet, ECO_COLORS.teal, ECO_COLORS.amber, ECO_COLORS.red];
  if (!items.length) return <NoData text="No data yet." height={height} />;
  const max = Math.max(1, ...items.map((i) => i.value));
  const bars = items.map((it, i) => ({ key: it.key, label: it.label ?? words(it.key), value: it.value, share: it.value / max, color: palette[i % palette.length] }));
  const longestWord = Math.max(...bars.flatMap((b) => b.label.split(/[\s-]+/).map((w) => w.length)));
  if (longestWord > lettersUnder(bars.length))
    return (
      <div className="eco-catrows" style={{ minHeight: height }}>
        {bars.map((b) => (
          <div key={b.key} className="eco-catrow" title={`${b.label}: ${b.value}`}>
            <small>{b.label}</small>
            <div>
              <span style={{ width: `${b.share * 100}%`, background: b.color }} />
            </div>
            <b>{b.value}</b>
          </div>
        ))}
      </div>
    );
  return (
    <div className="eco-catbars" style={{ height }}>
      {bars.map((b) => (
        <div key={b.key} className="eco-catbar" title={`${b.label}: ${b.value}`}>
          <div className="eco-catbar-plot">
            <b>{b.value}</b>
            <span style={{ height: `calc((100% - 22px) * ${b.share})`, background: b.color }} />
          </div>
          <small>{b.label}</small>
        </div>
      ))}
    </div>
  );
}

/** Change between the last two points of a series, in percent (null when not computable). */
export function changePct(series: Record<string, unknown>[] | undefined, key: string): number | null {
  if (!series || series.length < 2) return null;
  const now = Number(series[series.length - 1][key]) || 0;
  const before = Number(series[series.length - 2][key]) || 0;
  if (!before) return null;
  return Math.round(((now - before) / before) * 100);
}
