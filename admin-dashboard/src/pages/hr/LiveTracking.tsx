import { useEffect, useRef, useState } from "react";
import { RefreshCw, Route as RouteIcon } from "lucide-react";
import { clearOverlays, fitMap, htmlMarker, mapDot, useGoogleMap, type Overlay } from "../../components/useGoogleMap";
import { TableSkeleton } from "../../components/Skeleton";
import { Button, Empty, ErrorBox, PageHeader } from "../../components/ui";
import { useAsync, useInterval } from "../../hooks";
import { eco, type Row } from "../../eco/api";
import { words } from "../../eco/format";
import RouteModal from "../../eco/RouteModal";

const TONE = { live: "#16a34a", stale: "#d97706", none: "#2563eb" };
const clock = (v: unknown): string => (v ? new Date(v as string).toLocaleTimeString("en-IN", { hour: "2-digit", minute: "2-digit" }) : "—");

function lastSeen(p: Row): { text: string; badge: string; tone: keyof typeof TONE } {
  if (p.source !== "route") return { text: `Checked in ${clock(p.checkInTime)}, no route point yet`, badge: "No point yet", tone: "none" };
  const ago = Number(p.minutesAgo);
  const text = ago <= 1 ? "Just now" : ago < 60 ? `${ago} min ago` : `${Math.floor(ago / 60)} h ${ago % 60} min ago`;
  return p.live ? { text, badge: "Live", tone: "live" } : { text, badge: "Not updating", tone: "stale" };
}

/** Everyone on duty right now on a map, with their latest recorded point and the day's route a click away. */
export function LiveTracking() {
  const board = useAsync(() => eco.liveStaff(), []);
  useInterval(() => board.reload(true), 30_000);
  const [routeOf, setRouteOf] = useState<string | null>(null);
  const mapEl = useRef<HTMLDivElement>(null);
  const { map, error: mapError } = useGoogleMap(mapEl);
  const framed = useRef(false);
  const people = board.data ?? [];

  useEffect(() => {
    if (!map) return;
    const layer: Overlay[] = [];
    const points: google.maps.LatLngLiteral[] = [];
    for (const p of people) {
      if (!Number.isFinite(p.lat) || !Number.isFinite(p.lng)) continue;
      const seen = lastSeen(p);
      const position = { lat: Number(p.lat), lng: Number(p.lng) };
      points.push(position);
      layer.push(htmlMarker(map, position, mapDot(16, TONE[seen.tone], "#fff", 3), { title: p.name, text: `${words(p.role ?? "")} · ${seen.text}` }, seen.tone === "live" ? 20 : 10, () => setRouteOf(p.attendanceId)));
    }
    // Frame everyone once; later refreshes keep the view the user chose.
    if (!framed.current && points.length) framed.current = fitMap(map, points, { top: 50, bottom: 50, left: 50, right: 50 }, 15);
    return () => clearOverlays(layer);
  }, [map, people]);

  const live = people.filter((p) => p.live).length;
  return (
    <>
      <PageHeader
        title="Live tracking"
        subtitle="Employees on duty now and their latest location. The phone records the route from check-in to check-out; nothing is recorded off duty."
        actions={
          <Button icon={<RefreshCw size={16} />} onClick={() => board.reload()}>
            Refresh
          </Button>
        }
      />
      <div className="card">
        <p className="cell-sub" style={{ marginBottom: 10 }}>
          {board.data ? people.length : "—"} on duty · {board.data ? live : "—"} updating live · refreshed every 30 seconds
        </p>
        <div style={{ position: "relative", height: 460, borderRadius: 10, overflow: "hidden", border: "1px solid var(--border)" }}>
          <div ref={mapEl} className="map" />
          {mapError && <div className="map-error">{mapError}</div>}
        </div>
      </div>
      <div className="card">
        {board.error && <ErrorBox error={board.error} onRetry={() => board.reload()} />}
        {!board.data ? (
          !board.error && <TableSkeleton head={["Employee", "Role", "Checked in", "Last location", "Status"]} rows={5} />
        ) : people.length === 0 ? (
          <Empty title="Nobody is on duty right now">Employees appear here once they check in on the Employee app.</Empty>
        ) : (
          <div className="table-wrap">
            <table className="table table-cards">
              <thead>
                <tr>
                  <th>Employee</th>
                  <th>Role</th>
                  <th>Checked in</th>
                  <th>Last location</th>
                  <th>Status</th>
                  <th />
                </tr>
              </thead>
              <tbody>
                {people.map((p) => {
                  const seen = lastSeen(p);
                  return (
                    <tr key={p.attendanceId}>
                      <td>
                        <div>{p.name}</div>
                        <div className="cell-sub">{p.employeeCode ?? ""}</div>
                      </td>
                      <td data-label="Role">{words(p.role ?? "")}</td>
                      <td data-label="Checked in">{clock(p.checkInTime)}</td>
                      <td data-label="Last location">{seen.text}</td>
                      <td data-label="Status">
                        <span className={`badge ${seen.tone === "live" ? "badge-green" : seen.tone === "stale" ? "badge-amber" : "badge-blue"}`}>{seen.badge}</span>
                      </td>
                      <td>
                        <Button size="sm" icon={<RouteIcon size={14} />} onClick={() => setRouteOf(p.attendanceId)}>
                          Route
                        </Button>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </div>
      {routeOf && <RouteModal attendanceId={routeOf} onClose={() => setRouteOf(null)} />}
    </>
  );
}
