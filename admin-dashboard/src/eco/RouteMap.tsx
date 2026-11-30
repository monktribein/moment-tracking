import { useEffect, useRef } from "react";
import { clearOverlays, fitMap, htmlMarker, mapDot, useGoogleMap, type Overlay } from "../components/useGoogleMap";
import type { Row } from "./api";

const COLORS = { route: "#4338ca", start: "#16a34a", end: "#dc2626", now: "#f97316", stop: "#7c3aed" };
const clock = (v: unknown): string => (v ? new Date(v as string).toLocaleTimeString("en-IN", { hour: "2-digit", minute: "2-digit" }) : "");

/** One shift's route on the Google map: the line, check-in and check-out (or the latest point), and the stops. */
export default function RouteMap({ route, height = 380 }: { route: Row; height?: number }) {
  const ref = useRef<HTMLDivElement>(null);
  const { map, error } = useGoogleMap(ref);

  useEffect(() => {
    if (!map) return;
    const layer: Overlay[] = [];
    const path = ((route.summary?.route ?? []) as Row[])
      .map((p) => ({ lat: Number(p.lat), lng: Number(p.lng) }))
      .filter((p) => Number.isFinite(p.lat) && Number.isFinite(p.lng));
    if (path.length > 1) layer.push(new google.maps.Polyline({ map, path, strokeColor: COLORS.route, strokeWeight: 4, strokeOpacity: 0.85, clickable: false }));
    ((route.summary?.visited ?? []) as Row[]).forEach((s, i) =>
      layer.push(
        htmlMarker(map, { lat: Number(s.lat), lng: Number(s.lng) }, mapDot(14, COLORS.stop, "#fff", 2), { title: `Stop ${i + 1}`, text: `${clock(s.arrivedAt)} – ${clock(s.leftAt)} · ${Math.round(Number(s.minutes))} min` }, 15),
      ),
    );
    const first = path[0];
    const last = path[path.length - 1];
    if (first) layer.push(htmlMarker(map, first, mapDot(16, COLORS.start, "#fff", 3), { title: "Check-in", text: clock(route.checkIn?.at) }, 20));
    if (last && path.length > 1) {
      const live = Boolean(route.onDuty);
      layer.push(htmlMarker(map, last, mapDot(16, live ? COLORS.now : COLORS.end, "#fff", 3), { title: live ? "Latest point" : "Check-out", text: clock(live ? route.summary?.latest?.recordedAt : route.checkOut?.at) }, 21));
    }
    fitMap(map, path, { top: 40, bottom: 40, left: 40, right: 40 }, 16);
    return () => clearOverlays(layer);
  }, [map, route]);

  return (
    <div style={{ position: "relative", height, borderRadius: 10, overflow: "hidden", border: "1px solid var(--border)" }}>
      <div ref={ref} className="map" />
      {error && <div className="map-error">{error}</div>}
    </div>
  );
}
