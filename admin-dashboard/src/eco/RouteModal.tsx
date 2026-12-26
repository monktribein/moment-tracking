import { Clock, MapPin, Navigation, Route as RouteIcon } from "lucide-react";
import { BlockSkeleton, CardsSkeleton } from "../components/Skeleton";
import { ErrorBox, Modal, StatCard } from "../components/ui";
import { fmtDuration } from "../format";
import { useAsync } from "../hooks";
import { eco, type Row } from "./api";
import { inDate, words } from "./format";
import RouteMap from "./RouteMap";

const clock = (v: unknown): string => (v ? new Date(v as string).toLocaleTimeString("en-IN", { hour: "2-digit", minute: "2-digit" }) : "—");
const km = (v: unknown): string => `${(Number(v) || 0).toFixed(1)} km`;
const LEG = { move: "Moving", stop: "Stopped", gap: "No signal" } as Record<string, string>;

/** The route an employee covered on one day (check-in to check-out), from the points their phone recorded. */
export default function RouteModal({ attendanceId, onClose }: { attendanceId: string; onClose: () => void }) {
  const state = useAsync(() => eco.attendanceRoute(attendanceId), [attendanceId]);
  const r = state.data;
  const title = r ? `${r.employee?.name ?? "Route"} · ${inDate(r.date)}` : "Route";
  const legs = ((r?.summary?.timeline ?? []) as Row[]).filter((l) => l.kind !== "move" || Number(l.km) >= 0.05);
  const points = Number(r?.summary?.fixes ?? 0);

  return (
    <Modal title={title} onClose={onClose} wide>
      {state.error ? (
        <ErrorBox error={state.error} onRetry={() => state.reload()} />
      ) : !r ? (
        <div className="form">
          <CardsSkeleton grid="stat-grid" />
          <BlockSkeleton height={380} label="Loading the route…" />
        </div>
      ) : (
        <div className="form">
          <p className="cell-sub">
            {words(r.employee?.role ?? "")}
            {r.employee?.employeeCode ? ` · ${r.employee.employeeCode}` : ""} · Check-in {clock(r.checkIn?.at)} · {r.onDuty ? "on duty now" : r.checkOut ? `Check-out ${clock(r.checkOut.at)}` : "not checked out"}
          </p>
          <div className="stat-grid">
            <StatCard label="Distance" value={km(r.summary?.totalKm)} icon={<RouteIcon size={18} />} tone="indigo" />
            <StatCard label="On duty" value={fmtDuration(r.shiftMinutes)} icon={<Clock size={18} />} tone="blue" />
            <StatCard label="Moving" value={fmtDuration(r.summary?.movingMinutes)} hint={`Stopped ${fmtDuration(r.summary?.idleMinutes)}`} icon={<Navigation size={18} />} tone="green" />
            <StatCard label="Stops" value={String((r.summary?.visited ?? []).length)} hint={`${points} location point${points === 1 ? "" : "s"}`} icon={<MapPin size={18} />} tone="violet" />
          </div>
          {points < 2 ? (
            <p className="cell-sub">
              No route was recorded for this shift yet. The phone records it while the employee is checked in; it needs location on and the Employee app open or in the background.
            </p>
          ) : null}
          <RouteMap route={r} />
          {legs.length > 0 && (
            <div className="table-wrap">
              <table className="table">
                <thead>
                  <tr>
                    <th>From</th>
                    <th>To</th>
                    <th>What</th>
                    <th>Time</th>
                    <th>Distance</th>
                  </tr>
                </thead>
                <tbody>
                  {legs.map((l, i) => (
                    <tr key={i}>
                      <td>{clock(l.startedAt)}</td>
                      <td>{clock(l.endedAt)}</td>
                      <td>{LEG[l.kind] ?? words(l.kind)}</td>
                      <td>{fmtDuration(l.minutes)}</td>
                      <td>{l.kind === "move" ? km(l.km) : "—"}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      )}
    </Modal>
  );
}
