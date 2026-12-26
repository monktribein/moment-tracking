import type { CSSProperties, ReactNode } from "react";

/**
 * Grey shapes in the place and size of what is still loading, so the page does not jump when it arrives.
 * They appear after a moment, so a fast answer shows no flicker.
 */
export function Skeleton({ width = "100%", height = 12, round, style }: { width?: number | string; height?: number | string; round?: boolean; style?: CSSProperties }) {
  return <span className="sk" aria-hidden="true" style={{ width, height, borderRadius: round ? "50%" : undefined, ...style }} />;
}

/** Tells screen readers that something is loading; the shapes themselves say nothing. */
export function Loading({ children, className, style, label = "Loading…" }: { children: ReactNode; className?: string; style?: CSSProperties; label?: string }) {
  return (
    <div className={className} style={style} role="status" aria-busy="true">
      <span className="sr-only">{label}</span>
      {children}
    </div>
  );
}

// Text of uneven length looks like text; the same place always gets the same width.
const WIDTHS = ["72%", "54%", "83%", "61%", "46%", "77%", "58%"];
const widthAt = (i: number) => WIDTHS[i % WIDTHS.length];

/** The rows of a table under its real header. `lines` is 2 when the first column has a second, smaller line. */
export function TableSkeleton({ head, rows = 8, lines = 2 }: { head: ReactNode[]; rows?: number; lines?: 1 | 2 }) {
  return (
    <Loading className="table-wrap">
      <table className="table table-cards">
        <thead>
          <tr>
            {head.map((label, i) => (
              <th key={i}>{label}</th>
            ))}
          </tr>
        </thead>
        <tbody>
          {Array.from({ length: rows }, (_, r) => (
            <tr key={r}>
              {head.map((label, c) => (
                <td key={c} data-label={c && typeof label === "string" && label ? label : undefined}>
                  <Skeleton width={widthAt(r + c * 3)} height={13} />
                  {c === 0 && lines === 2 && <Skeleton width={widthAt(r + 4)} height={10} style={{ marginTop: 9 }} />}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </Loading>
  );
}

/** Rows with a picture or icon and two lines: short lists, cards of the distributor portal. */
export function ListSkeleton({ rows = 5, picture = true, card }: { rows?: number; picture?: boolean; card?: boolean }) {
  return (
    <Loading className={card ? "portal-card-list" : "sk-list"}>
      {Array.from({ length: rows }, (_, i) => (
        <div key={i} className={card ? "portal-request" : "sk-row"}>
          {picture && <Skeleton width={36} height={36} round />}
          <span className="sk-grow">
            <Skeleton width={widthAt(i)} height={13} />
            <Skeleton width={widthAt(i + 3)} height={10} style={{ marginTop: 9 }} />
          </span>
          <Skeleton width={64} height={20} style={{ borderRadius: 999 }} />
        </div>
      ))}
    </Loading>
  );
}

/** Lines of text. */
export function TextSkeleton({ lines = 4 }: { lines?: number }) {
  return (
    <Loading className="sk-text">
      {Array.from({ length: lines }, (_, i) => (
        <Skeleton key={i} width={widthAt(i)} height={13} />
      ))}
    </Loading>
  );
}

/** Label and value pairs, as in a detail panel. */
export function DetailsSkeleton({ rows = 6 }: { rows?: number }) {
  return (
    <Loading className="kv">
      {Array.from({ length: rows }, (_, i) => (
        <div key={i} className="kv-row">
          <Skeleton width="70%" height={13} />
          <Skeleton width={widthAt(i)} height={13} />
        </div>
      ))}
    </Loading>
  );
}

/** The small number tiles of the tracking panel. */
export function MetricsSkeleton({ count = 6 }: { count?: number }) {
  return (
    <Loading className="metrics">
      {Array.from({ length: count }, (_, i) => (
        <div key={i} className="metric">
          <Skeleton width={widthAt(i)} height={15} style={{ margin: "4px 0 8px" }} />
          <Skeleton width="80%" height={10} />
        </div>
      ))}
    </Loading>
  );
}

/** One block with the height of the chart or map that will stand there. */
export function BlockSkeleton({ height = 210, label }: { height?: number | string; label?: string }) {
  return (
    <Loading label={label}>
      <Skeleton height={height} style={{ borderRadius: 12 }} />
    </Loading>
  );
}

/** The number cards at the top of a page (`grid` is the class of the real grid): Kpi cards, or StatCards. */
export function CardsSkeleton({ count = 4, grid = "kpi-grid kpi-grid-4" }: { count?: number; grid?: string }) {
  const stat = grid.startsWith("stat-grid");
  const number = <Skeleton width={56} height={24} style={stat ? { marginTop: 9 } : undefined} />;
  const label = <Skeleton width="70%" height={12} style={stat ? { marginTop: 3 } : { marginTop: 10 }} />;
  return (
    <Loading className={grid}>
      {Array.from({ length: count }, (_, i) => (
        <div key={i} className={stat ? "stat-card" : "kpi with-icon sk-kpi"} style={{ minHeight: stat ? 105 : 110 }}>
          <Skeleton width={stat ? 40 : 48} height={stat ? 40 : 48} round={!stat} style={{ flexShrink: 0, ...(stat ? { borderRadius: 10 } : {}) }} />
          <span className="sk-grow">
            {stat ? label : number}
            {stat ? number : label}
            <Skeleton width="85%" height={10} style={{ marginTop: 9 }} />
          </span>
        </div>
      ))}
    </Loading>
  );
}

/** Panels with a title and a chart or list. `grid` is the class of the real grid, `height` that of a real panel. */
export function PanelsSkeleton({ count = 3, grid = "dash-grid", height = 351 }: { count?: number; grid?: string; height?: number }) {
  return (
    <div className={grid} aria-hidden="true">
      {Array.from({ length: count }, (_, i) => (
        <section key={i} className="card">
          <Skeleton width="45%" height={16} />
          <Skeleton height={height - 72} style={{ marginTop: 18, borderRadius: 12 }} />
        </section>
      ))}
    </div>
  );
}

const Heading = () => (
  <header className="page-header" aria-hidden="true">
    <div style={{ minHeight: 52 }}>
      <Skeleton width={190} height={26} />
      <Skeleton width={290} height={13} style={{ marginTop: 10, maxWidth: "70vw" }} />
    </div>
  </header>
);

interface DashboardShape {
  /** Number cards. */
  cards?: number;
  grid?: string;
  panels?: number;
  panelGrid?: string;
  /** How tall a real panel is on this page (px). */
  panelHeight?: number;
  /** The page has its own heading, or tabs above the panels. */
  heading?: boolean;
  tabs?: boolean;
}

/** A dashboard: number cards, then panels with charts and lists. */
export function DashboardSkeleton({ cards = 4, grid, panels = 3, panelGrid, panelHeight, heading, tabs }: DashboardShape) {
  return (
    <>
      {heading && <Heading />}
      <CardsSkeleton count={cards} grid={grid} />
      {tabs && (
        <div className="tabs" aria-hidden="true">
          <Skeleton width={260} height={20} style={{ margin: 10 }} />
        </div>
      )}
      <PanelsSkeleton count={panels} grid={panelGrid} height={panelHeight} />
    </>
  );
}

/** One record: its facts, beside its history unless it is `single`. */
export function RecordSkeleton({ heading, single }: { heading?: boolean; single?: boolean }) {
  const facts = (
    <section className="card">
      <DetailsSkeleton rows={single ? 11 : 8} />
    </section>
  );
  return (
    <>
      {heading && <Heading />}
      {single ? (
        facts
      ) : (
        <div className="two-col">
          {facts}
          <section className="card">
            <ListSkeleton rows={4} picture={false} />
          </section>
        </div>
      )}
    </>
  );
}

/** A page whose code is still loading. */
export function PageSkeleton() {
  return (
    <>
      <Heading />
      <section className="card">
        <div className="toolbar" aria-hidden="true">
          <Skeleton width={230} height={36} />
          <Skeleton width={240} height={36} />
        </div>
        <ListSkeleton rows={8} picture={false} />
      </section>
    </>
  );
}
