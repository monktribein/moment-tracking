import { ForbiddenException, Injectable, NotFoundException } from "@nestjs/common";
import { todayIst } from "../../../common/eco/http";
import { SqlService } from "../../../database/sql/sql.service";
import { AuditService } from "../../audit/application/audit.service";
import { LeadTrackingService } from "../../lead-collection/application/lead-tracking.service";
import type { AuthenticatedLeadUser } from "../../lead-collection/domain/lead-collection.types";
import type { RecordFixesDto, TrackingConsentDto } from "../../lead-collection/presentation/dtos/lead-tracking.dto";
import { can, type Principal } from "../../rbac/domain/principal";

/** Points older than this are "not updating" on the live board. */
const LIVE_MINUTES = 10;

const minutesSince = (at: unknown): number | null => {
  const t = at ? new Date(at as string).getTime() : NaN;
  return Number.isFinite(t) ? Math.max(0, Math.round((Date.now() - t) / 60_000)) : null;
};

/**
 * Route recording for Eco Sor employees while they are on duty: from check-in to check-out, never
 * outside it. It reuses the field-agent app's tracking (the same points table, accuracy and speed
 * filters, duplicate guard, distance and stop rules), so both apps measure routes the same way and
 * show on the same live boards. The phone sends its points in batches; points outside the shift
 * are dropped by the server, and the person's own consent is checked on every batch.
 */
@Injectable()
export class RouteTrackingService {
  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
    private readonly tracking: LeadTrackingService,
  ) {}

  private needEmployee(actor: Principal): void {
    if (!actor.employeeId) throw new ForbiddenException("Route recording is for employee accounts");
  }

  /** The caller as the tracking service expects them (Eco Sor employees have no district). */
  private agent(actor: Principal): AuthenticatedLeadUser {
    return {
      id: actor.id,
      companyId: actor.companyId,
      name: actor.name,
      phone: actor.phone ?? "",
      email: actor.email ?? "",
      role: actor.role as AuthenticatedLeadUser["role"],
      status: "active",
      region: "",
      state: "",
      district: "",
    };
  }

  /** For the app: consent, whether to record now, and today's shift so far. */
  async status(actor: Principal) {
    this.needEmployee(actor);
    const [consent, onDuty, row] = await Promise.all([
      this.tracking.getConsent(actor.id),
      this.tracking.isOnDuty(actor.id),
      this.sql.one<{ id: string }>(`SELECT id FROM leads.lead_attendances WHERE agent_id = $1 AND date = $2 AND checked_in`, [actor.id, todayIst()]),
    ]);
    const shift = row ? await this.tracking.shiftRoute(actor.id, row.id) : null;
    return {
      consent,
      onDuty,
      today: shift
        ? {
            attendanceId: shift.attendanceId,
            totalKm: shift.summary.totalKm,
            points: shift.summary.fixes,
            trackedMinutes: shift.summary.trackedMinutes,
            lastPointAt: shift.summary.latest?.recordedAt ?? null,
          }
        : null,
    };
  }

  /** The person turns route recording on (shown once, before the first check-in) or off. */
  async setConsent(actor: Principal, dto: TrackingConsentDto) {
    this.needEmployee(actor);
    const before = await this.tracking.getConsent(actor.id);
    const after = await this.tracking.setConsent(this.agent(actor), dto);
    if (before.granted !== after.granted) {
      await this.audit.log(actor, after.granted ? "tracking.consent_granted" : "tracking.consent_revoked", "user", actor.id, { granted: before.granted }, { granted: after.granted, deviceLabel: after.deviceLabel }, null);
    }
    return after;
  }

  /**
   * A batch of points from the person's own phone. Only points inside a shift are kept; `onDuty`
   * false tells the phone to stop (checked out, or the shift was closed on the server).
   */
  async record(actor: Principal, dto: RecordFixesDto) {
    this.needEmployee(actor);
    const out = await this.tracking.recordFixes(this.agent(actor), dto);
    return { accepted: out.accepted, rejected: out.rejected, reasons: out.reasons, onDuty: out.onDuty };
  }

  /** One day's route. The person sees their own; HR and admin anyone's; managers their own team's. */
  async route(actor: Principal, attendanceId: string) {
    const row = await this.sql.one<{ agentId: string; companyId: string; agentName: string; employeeId: string | null; managerId: string | null; employeeCode: string | null; role: string | null }>(
      `SELECT a.agent_id, a.company_id, a.agent_name, e.id AS employee_id, e.manager_id, e.employee_code, r.code AS role
         FROM leads.lead_attendances a
         LEFT JOIN leads.employees e ON e.user_id = a.agent_id AND e.company_id = a.company_id
         LEFT JOIN leads.roles r ON r.id = e.role_id
        WHERE a.id = $1`,
      [attendanceId],
    );
    if (!row || row.companyId !== actor.companyId) throw new NotFoundException("Attendance record not found");
    if (row.agentId !== actor.id) {
      if (!can(actor, "attendance.view")) throw new ForbiddenException("You can see only your own route");
      if (actor.role === "support_manager" && row.role && ["sales_manager", "tele_sales", "field_sales"].includes(row.role)) {
        throw new ForbiddenException("Support managers cannot view sales employees' routes");
      }
      if (actor.role === "sales_manager" && row.role && ["support_manager", "field_support"].includes(row.role)) {
        throw new ForbiddenException("Sales managers cannot view support employees' routes");
      }
    }
    const route = await this.tracking.shiftRoute(row.agentId, attendanceId);
    return { ...route, employee: { name: row.agentName, employeeCode: row.employeeCode, role: row.role } };
  }

  /**
   * Everyone on duty right now with their latest point (or the check-in point until the first one
   * arrives), for the live map. HR/admin see all; department managers see only their own team.
   */
  async live(actor: Principal) {
    const params: unknown[] = [actor.companyId, todayIst()];
    let scopeSql = "";
    if (actor.role === "support_manager") {
      params.push(actor.employeeId ?? "none");
      scopeSql = `AND (e.id = $3 OR e.manager_id = $3 OR r.code = 'field_support') AND coalesce(r.code, '') NOT IN ('sales_manager', 'tele_sales', 'field_sales')`;
    } else if (actor.role === "sales_manager") {
      params.push(actor.employeeId ?? "none");
      scopeSql = `AND (e.id = $3 OR e.manager_id = $3 OR r.code IN ('tele_sales', 'field_sales')) AND coalesce(r.code, '') NOT IN ('support_manager', 'field_support')`;
    } else if (actor.role !== "admin" && actor.role !== "hr") {
      params.push(actor.employeeId ?? "none");
      scopeSql = `AND (e.id = $3 OR e.manager_id = $3)`;
    }
    const rows = await this.sql.all<any>(
      `SELECT a.id AS attendance_id, a.agent_name AS name, e.id AS employee_id, e.employee_code, r.code AS role,
              a.check_in_time, a.check_in_coords, lp.lat, lp.lng, lp.accuracy, lp.recorded_at AS last_point_at
         FROM leads.lead_attendances a
         JOIN leads.employees e ON e.user_id = a.agent_id AND e.company_id = a.company_id
         LEFT JOIN leads.roles r ON r.id = e.role_id
         LEFT JOIN LATERAL (
           SELECT p.lat, p.lng, p.accuracy, p.recorded_at FROM leads.lead_location_pings p
            WHERE p.agent_id = a.agent_id AND p.recorded_at >= a.check_in_time - interval '5 minutes'
            ORDER BY p.recorded_at DESC LIMIT 1
         ) lp ON true
        WHERE a.company_id = $1 AND a.date = $2 AND a.checked_in AND a.checked_out IS NOT TRUE ${scopeSql}
        ORDER BY lp.recorded_at DESC NULLS LAST, a.agent_name`,
      params,
    );
    return rows.map((r) => {
      const fromPoint = r.lat !== null && r.lat !== undefined;
      const coords = r.checkInCoords ?? {};
      const lat = fromPoint ? r.lat : Number.isFinite(coords.lat) ? coords.lat : null;
      const lng = fromPoint ? r.lng : Number.isFinite(coords.lng) ? coords.lng : null;
      const at = fromPoint ? r.lastPointAt : r.checkInTime;
      const minutesAgo = minutesSince(at);
      return {
        attendanceId: r.attendanceId,
        employeeId: r.employeeId,
        name: r.name,
        employeeCode: r.employeeCode,
        role: r.role,
        checkInTime: r.checkInTime,
        lat,
        lng,
        accuracy: fromPoint ? r.accuracy : (coords.accuracy ?? null),
        at,
        /** "route": a recorded point; "check_in": no point yet, shown at the check-in place. */
        source: fromPoint ? "route" : "check_in",
        minutesAgo,
        live: fromPoint && minutesAgo !== null && minutesAgo <= LIVE_MINUTES,
      };
    });
  }

  /** A finished shift whose saved distance is current (measured with today's rules). */
  hasCurrentDistance(row: Record<string, unknown>): boolean {
    return this.tracking.hasCurrentDistance(row);
  }

  /** Measures and saves the day's distance at check-out, after the phone's last points. */
  saveShiftDistance(agentId: string, attendanceId: string): Promise<number | null> {
    return this.tracking.saveShiftDistance(agentId, attendanceId);
  }
}
