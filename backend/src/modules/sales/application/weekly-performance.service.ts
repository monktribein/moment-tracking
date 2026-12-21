import { BadRequestException, Injectable } from "@nestjs/common";
import { addDays, todayIst } from "../../../common/eco/http";
import { SqlService, type Db } from "../../../database/sql/sql.service";
import { LEAD_USER_ROLES } from "../../lead-collection/domain/lead-collection.constants";
import type { Principal } from "../../rbac/domain/principal";
import { LOW_PERFORMANCE_PCT, metricsFor, score, targetForDays, TARGET_FIELDS, type Metric, type TargetEntry } from "../domain/weekly-performance";
import type { UpsertPerformanceTargetDto } from "../presentation/weekly-performance.dto";
import { SalesTargetsService, targetSettingKey, TARGET_SETTING_PREFIX } from "./sales-targets.service";

interface Person {
  id: string;
  userId: string;
  name: string;
  code: string;
  role: string;
  roleName: string;
  joined: string;
}

const DAYS = 7;
/** False for 2026-02-31, which JavaScript would quietly read as 3 March. */
const isRealDay = (day: string): boolean => {
  const d = new Date(`${day}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().startsWith(day);
};
/** Sums of one week, by the owner's employee or login id. */
type Sums = Record<string, number | string>;

/** Every employee's last 7 days (activity and results) against their share of the monthly target. */
@Injectable()
export class WeeklyPerformanceService {
  constructor(
    private readonly sql: SqlService,
    private readonly targets: SalesTargetsService,
  ) {}

  /** Active employees, and the field-tracking staff (who have a login but no employee record). */
  private people(db: Db, actor: Principal): Promise<Person[]> {
    return db.all<Person>(
      `SELECT e.id, e.user_id, e.name, e.employee_code AS code, r.code AS role, r.name AS role_name,
              coalesce(e.joining_date, to_char(e.created_at AT TIME ZONE 'Asia/Kolkata', 'YYYY-MM-DD')) AS joined
         FROM leads.employees e JOIN leads.roles r ON r.id = e.role_id
        WHERE e.company_id = $1 AND e.is_active AND r.code <> 'admin'
       UNION ALL
       SELECT u.id, u.id, u.name, coalesce(u.employee_code, ''), u.role, initcap(replace(u.role, '_', ' ')),
              coalesce(to_char(u.created_at AT TIME ZONE 'Asia/Kolkata', 'YYYY-MM-DD'), '')
         FROM leads.lead_users u
        WHERE $2::boolean AND u.company_id = $1 AND u.status = 'active' AND u.role = ANY($3::text[])
          AND NOT EXISTS (SELECT 1 FROM leads.employees e WHERE e.user_id = u.id)
        ORDER BY 3`,
      [actor.companyId, actor.modules.includes("field_tracking"), [...LEAD_USER_ROLES]],
    );
  }

  async weekly(actor: Principal, to = addDays(todayIst(), -1)) {
    if (!isRealDay(to)) throw new BadRequestException("to is not a real date");
    if (to > todayIst()) throw new BadRequestException("The week cannot end in the future");
    const from = addDays(to, 1 - DAYS);
    const days = Array.from({ length: DAYS }, (_, i) => addDays(from, i));
    const range = [actor.companyId, from, to];
    // $2..$3 as instants: the Indian days from..to, end exclusive.
    const within = (column: string) => `${column} >= ($2::date::timestamp AT TIME ZONE 'Asia/Kolkata') AND ${column} < (($3::date + 1)::timestamp AT TIME ZONE 'Asia/Kolkata')`;

    const [people, settings, attendance, visits, pharmaVisits, calls, followups, service, deliveries, leads, orders, leaves] = await Promise.all([
      this.people(this.sql, actor),
      this.sql.all<{ key: string; value: Record<string, TargetEntry> | null }>(
        `SELECT key, value FROM leads.system_settings WHERE company_id = $1 AND starts_with(key, $2) AND key <= $3 ORDER BY key DESC`,
        [actor.companyId, TARGET_SETTING_PREFIX, targetSettingKey(to.slice(0, 7))],
      ),
      this.sql.all<Sums>(
        `SELECT agent_id AS owner, count(DISTINCT date)::int AS days_present, coalesce(sum(total_working_minutes), 0)::int AS working_minutes
           FROM leads.lead_attendances WHERE company_id = $1 AND date BETWEEN $2 AND $3 AND checked_in GROUP BY 1`,
        range,
      ),
      this.sql.all<Sums>(
        `SELECT employee_id AS owner, count(*) FILTER (WHERE status NOT IN ('cancelled', 'rescheduled'))::int AS visits_planned,
                count(*) FILTER (WHERE status IN ('checked_in', 'report_submitted', 'completed'))::int AS visits_done
           FROM leads.sales_visits WHERE company_id = $1 AND visit_date BETWEEN $2 AND $3 GROUP BY 1`,
        range,
      ),
      this.sql.all<Sums>(`SELECT employee_id AS owner, count(*)::int AS pharma_visits FROM leads.pharma_visits WHERE company_id = $1 AND visit_date BETWEEN $2 AND $3 GROUP BY 1`, range),
      this.sql.all<Sums>(`SELECT employee_id AS owner, count(*)::int AS calls FROM leads.call_logs WHERE company_id = $1 AND ${within("called_at")} GROUP BY 1`, range),
      this.sql.all<Sums>(
        `SELECT employee_id AS owner, count(*)::int AS followups_due, count(*) FILTER (WHERE status = 'done')::int AS followups_done
           FROM leads.followups WHERE company_id = $1 AND due_date BETWEEN $2 AND $3 AND status <> 'cancelled' GROUP BY 1`,
        range,
      ),
      this.sql.all<Sums>(`SELECT engineer_id AS owner, count(*)::int AS service_jobs FROM leads.service_visits WHERE company_id = $1 AND status = 'completed' AND ${within("checkin_at")} GROUP BY 1`, range),
      this.sql.all<Sums>(
        `SELECT coalesce(assigned_to, delivered_by) AS owner, count(*)::int AS deliveries
           FROM leads.shipments WHERE company_id = $1 AND status = 'delivered' AND ${within("delivered_at")} GROUP BY 1`,
        range,
      ),
      // assigned_agent_id is an employee (sales leads) or a login (field tracking); captured_by is a login.
      this.sql.all<Sums>(`SELECT coalesce(assigned_agent_id, captured_by) AS owner, count(*)::int AS leads FROM leads.leads WHERE company_id = $1 AND ${within("created_at")} GROUP BY 1`, range),
      // The same rule as the Targets & orders page: the distributor's executive owns the order, else its creator.
      this.sql.all<Sums>(
        `SELECT coalesce(d.assigned_executive_id, pr.creator_user_id) AS owner, count(*)::int AS orders,
                coalesce(sum((SELECT sum(i.quantity) FROM leads.purchase_request_items i WHERE i.request_id = pr.id)), 0)::int AS units,
                coalesce(sum((SELECT sum(p.amount) FROM leads.purchase_payments p WHERE p.request_id = pr.id AND p.is_active AND p.status <> 'rejected')), 0)::float AS amount
           FROM leads.purchase_requests pr JOIN leads.distributors d ON d.id = pr.distributor_id
          WHERE pr.company_id = $1 AND ${within("pr.created_at")} AND pr.status NOT IN ('cancelled', 'rejected') GROUP BY 1`,
        range,
      ),
      this.sql.all<{ employeeId: string; fromDate: string; toDate: string }>(
        `SELECT employee_id, from_date, to_date FROM leads.leaves WHERE company_id = $1 AND status = 'approved' AND from_date <= $3 AND to_date >= $2`,
        range,
      ),
    ]);

    const personByKey = new Map(people.flatMap((p) => [[p.id, p.id], [p.userId, p.id]] as const));
    const sums = new Map<string, Record<string, number>>();
    for (const { owner, ...values } of [attendance, visits, pharmaVisits, calls, followups, service, deliveries, leads, orders].flat()) {
      const id = personByKey.get(String(owner));
      if (!id) continue;
      const mine = sums.get(id) ?? {};
      for (const [key, value] of Object.entries(values)) mine[key] = (mine[key] ?? 0) + Number(value);
      sums.set(id, mine);
    }

    const rows = people.map((p) => {
      // A month without a saved target keeps the last one, so reports do not stop on the 1st.
      const entryFor = (month: string) => settings.find((s) => s.key <= targetSettingKey(month) && s.value?.[p.id])?.value?.[p.id];
      const away = leaves.filter((l) => l.employeeId === p.id);
      const leaveDays = days.filter((d) => away.some((l) => l.fromDate <= d && d <= l.toDate));
      const counted = days.filter((d) => d >= p.joined && !leaveDays.includes(d));
      const n = (key: string) => sums.get(p.id)?.[key] ?? 0;
      const visitsDone = n("visitsDone") + n("pharmaVisits");
      const jobs = n("serviceJobs") + n("deliveries");
      const metrics = metricsFor(p.role);
      const target = Object.fromEntries(metrics.map((m) => [m, targetForDays(counted, entryFor, m)])) as Partial<Record<Metric, number>>;
      const actual: Record<Metric, number> = { units: n("units"), amount: n("amount"), visits: visitsDone, leads: n("leads"), calls: n("calls"), jobs, attendance: n("daysPresent") };
      const result = score(target, actual, metrics);
      const monthly = entryFor(to.slice(0, 7));
      return {
        employeeId: p.id,
        employeeName: p.name,
        employeeCode: p.code,
        role: p.role,
        roleName: p.roleName,
        hasTarget: metrics.some((m) => Number(monthly?.[TARGET_FIELDS[m]]) > 0),
        pct: result.pct,
        low: result.low,
        results: result.results,
        process: {
          daysPresent: n("daysPresent"),
          leaveDays: leaveDays.length,
          workingMinutes: n("workingMinutes"),
          visitsPlanned: n("visitsPlanned"),
          visitsDone,
          calls: n("calls"),
          followupsDue: n("followupsDue"),
          followupsDone: n("followupsDone"),
        },
        output: { orders: n("orders"), units: n("units"), amount: n("amount"), leads: n("leads"), jobs },
        metrics,
        monthlyTarget: Object.fromEntries(metrics.map((m) => [m, Number(monthly?.[TARGET_FIELDS[m]]) || 0])),
      };
    });
    rows.sort((a, b) => (a.pct ?? 1000) - (b.pct ?? 1000) || a.employeeName.localeCompare(b.employeeName));
    return {
      from,
      to,
      threshold: LOW_PERFORMANCE_PCT,
      lowCount: rows.filter((r) => r.low).length,
      noTargetCount: rows.filter((r) => !r.hasTarget).length,
      rows,
    };
  }

  /** Saves this month's target for any employee; what the person's role cannot be measured on is refused. */
  async saveTarget(actor: Principal, dto: UpsertPerformanceTargetDto) {
    const person = (await this.people(this.sql, actor)).find((p) => p.id === dto.employeeId);
    if (!person) throw new BadRequestException("Employee not found or inactive");
    const { month, employeeId, ...values } = dto;
    const allowed: string[] = metricsFor(person.role).map((m) => TARGET_FIELDS[m]);
    const given = Object.fromEntries(Object.entries(values).filter(([, v]) => v !== undefined)) as TargetEntry;
    const wrong = Object.keys(given).filter((k) => !allowed.includes(k));
    if (wrong.length) throw new BadRequestException(`This target does not apply to ${person.roleName}: ${wrong.join(", ")}`);
    return this.targets.saveEntry(actor, month, { id: employeeId, name: person.name }, given);
  }
}
