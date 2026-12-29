import { BadRequestException, ConflictException, Injectable, NotFoundException } from "@nestjs/common";
import { todayIst } from "../../../common/eco/http";
import { paginate, Where } from "../../../common/eco/pagination";
import { type Db, SqlService } from "../../../database/sql/sql.service";
import { AuditService } from "../../audit/application/audit.service";
import { WhatsAppService } from "../../notifications/application/whatsapp.service";
import { can, type Principal } from "../../rbac/domain/principal";
import { NEW_ID } from "../../users-employees/application/account.service";
import { computePayroll, mergeSettings, monthDays, PAYROLL_SETTING_KEYS, type DayFacts, type PayrollSettings } from "../domain/payroll";
import type { AdjustmentDto, PayrollQueryDto } from "../presentation/hr.dto";

const COLS = `p.id, p.employee_id, e.name AS employee_name, e.employee_code, p.month, p.fixed_salary, p.calc_days, p.payable_days, p.unpaid_leave_days, p.adjustments, p.adjustment_note,
  p.net_payable, p.status, p.approved_by, p.approved_at, p.finalized_by, p.finalized_at, p.updated_at`;
const FROM = `leads.payroll p JOIN leads.employees e ON e.id = p.employee_id`;

@Injectable()
export class PayrollService {
  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
    private readonly notifications: WhatsAppService,
  ) {}

  async settings(companyId: string, db: Db = this.sql): Promise<PayrollSettings> {
    const rows = await db.all<{ key: string; value: unknown }>(`SELECT key, value FROM leads.system_settings WHERE company_id = $1 AND key LIKE 'payroll.%'`, [companyId]);
    return mergeSettings(rows);
  }

  async saveSettings(actor: Principal, input: Record<string, unknown>) {
    const updates: [string, unknown][] = [];
    for (const [key, value] of Object.entries(input)) {
      const full = key.startsWith("payroll.") ? key : `payroll.${key}`;
      if (!(full in PAYROLL_SETTING_KEYS)) throw new BadRequestException(`Unknown payroll setting: ${key}`);
      updates.push([full, value]);
    }
    const checks: Record<string, (v: unknown) => boolean> = {
      "payroll.calc_days_mode": (v) => ["calendar", "fixed", "working"].includes(String(v)),
      "payroll.calc_days_fixed": (v) => Number.isInteger(v) && (v as number) >= 20 && (v as number) <= 31,
      "payroll.half_day_enabled": (v) => typeof v === "boolean",
      "payroll.half_day_minutes": (v) => Number.isInteger(v) && (v as number) >= 30 && (v as number) <= 720,
      "payroll.absent_unpaid": (v) => typeof v === "boolean",
      "payroll.paid_leave_types": (v) => Array.isArray(v) && v.every((x) => ["casual", "sick", "earned", "unpaid", "other"].includes(String(x))),
    };
    for (const [k, v] of updates) if (!checks[k](v)) throw new BadRequestException(`Invalid value for ${k}`);
    return this.sql.tx(async (db) => {
      const before = await this.settings(actor.companyId, db);
      for (const [k, v] of updates)
        await db.exec(`INSERT INTO leads.system_settings (company_id, key, value, updated_by) VALUES ($1, $2, $3::jsonb, $4) ON CONFLICT (company_id, key) DO UPDATE SET value = excluded.value, updated_by = excluded.updated_by`, [actor.companyId, k, JSON.stringify(v), actor.id]);
      const after = await this.settings(actor.companyId, db);
      await this.audit.log(actor, "settings.payroll_changed", "system_settings", null, before, after, null, db);
      return after;
    });
  }

  list(actor: Principal, query: PayrollQueryDto) {
    const where = new Where().eq("p.company_id = ?", actor.companyId).eq("p.month = ?", query.month);
    if (can(actor, "payroll.manage")) where.eq("p.status = ?", query.status).eq("p.employee_id = ?", query.employeeId);
    else where.eq("p.employee_id = ?", actor.employeeId ?? "none").raw("p.status = 'finalized'"); // an employee sees only their own finalized payslips
    where.search(["e.name", "e.employee_code"], query.search);
    return paginate(this.sql, { select: COLS, from: FROM, where, sorts: { month: "p.month", name: "e.name", netPayable: "p.net_payable" }, query, tiebreak: "p.id" });
  }

  private async one(db: Db, companyId: string, id: string) {
    const row = await db.one(`SELECT ${COLS} FROM ${FROM} WHERE p.id = $1 AND p.company_id = $2`, [id, companyId]);
    if (!row) throw new NotFoundException("Payroll record not found");
    return row;
  }

  /** The inputs of the day-by-day calculation for these employees and month, by employee id. Three queries, however many employees. */
  private async facts(db: Db, companyId: string, emps: { id: string; userId: string }[], month: string): Promise<Map<string, DayFacts[]>> {
    const days = monthDays(month);
    const first = days[0].date;
    const last = days[days.length - 1].date;
    const attendance = await db.all<any>(
      `SELECT agent_id, date, checked_in, checked_out, total_working_minutes, status FROM leads.lead_attendances WHERE company_id = $1 AND agent_id = ANY($2::text[]) AND date BETWEEN $3 AND $4`,
      [companyId, emps.map((e) => e.userId), first, last],
    );
    const holidays = await db.all<{ holidayDate: string }>(`SELECT holiday_date FROM leads.holidays WHERE company_id = $1 AND holiday_date BETWEEN $2 AND $3 AND NOT is_optional`, [companyId, first, last]);
    const leaves = await db.all<any>(
      `SELECT employee_id, from_date, to_date, leave_type FROM leads.leaves WHERE employee_id = ANY($1::text[]) AND status = 'approved' AND from_date <= $3 AND to_date >= $2 ORDER BY from_date, id`,
      [emps.map((e) => e.id), first, last],
    );
    const att = new Map(attendance.map((a) => [`${a.agentId} ${a.date}`, a]));
    const hol = new Set(holidays.map((h) => h.holidayDate));
    return new Map(
      emps.map((emp) => {
        const own = leaves.filter((l) => l.employeeId === emp.id);
        const facts = days.map(({ date, weekday }) => {
          const a = att.get(`${emp.userId} ${date}`);
          const leave = own.find((l) => l.fromDate <= date && l.toDate >= date);
          const attended = Boolean(a && a.status !== "absent" && (a.checkedIn || a.status === "present" || a.status === "half_day"));
          return {
            date,
            weekday,
            attended,
            workedMinutes: a?.status === "half_day" ? 0 : (a?.totalWorkingMinutes ?? null),
            checkedOut: Boolean(a?.checkedOut || a?.status === "half_day"),
            holiday: hol.has(date),
            leaveType: leave?.leaveType ?? null,
          };
        });
        return [emp.id, facts];
      }),
    );
  }

  /**
   * Creates or recomputes the month's DRAFT payroll for every active employee (or one).
   * Approved and finalized rows are left alone. Salary comes from salary_master (latest effective
   * on or before month-end) or the employee record.
   */
  async generate(actor: Principal, month: string, employeeId?: string) {
    const monthEnd = monthDays(month).at(-1)!.date;
    const asOf = todayIst() < monthEnd ? todayIst() : monthEnd;
    if (`${month}-01` > todayIst()) throw new BadRequestException("Payroll cannot be generated for a future month");
    return this.sql.tx(async (db) => {
      const settings = await this.settings(actor.companyId, db);
      const emps = await db.all<any>(
        `SELECT e.id, e.user_id, e.name, e.fixed_salary, e.weekly_off,
                coalesce((SELECT s.fixed_salary FROM leads.salary_master s WHERE s.employee_id = e.id AND s.effective_from <= $3 ORDER BY s.effective_from DESC LIMIT 1), e.fixed_salary) AS salary
           FROM leads.employees e WHERE e.company_id = $1 AND e.is_active AND ($2::text IS NULL OR e.id = $2) AND (e.joining_date IS NULL OR e.joining_date <= $3) ORDER BY e.name`,
        [actor.companyId, employeeId ?? null, monthEnd],
      );
      if (employeeId && !emps.length) throw new NotFoundException("Employee not found, inactive, or not yet joined in that month");
      const existing = new Map(
        (await db.all<any>(`SELECT id, employee_id, status, adjustments FROM leads.payroll WHERE employee_id = ANY($1::text[]) AND month = $2 ORDER BY employee_id FOR UPDATE`, [emps.map((e) => e.id), month])).map((p) => [p.employeeId, p]),
      );
      const locked = (e: { id: string }) => existing.has(e.id) && existing.get(e.id).status !== "draft";
      const open = emps.filter((e) => !locked(e));
      const facts = await this.facts(db, actor.companyId, open, month);
      const rows = open.map((e) => ({
        payrollId: existing.get(e.id)?.id ?? null,
        employeeId: e.id,
        salary: e.salary,
        ...computePayroll({ fixedSalary: e.salary, weeklyOff: e.weeklyOff ?? ["sunday"], days: facts.get(e.id)!, asOf, adjustments: existing.get(e.id)?.adjustments ?? 0, settings }),
      }));
      const input = `jsonb_to_recordset($1::jsonb) AS r("payrollId" text, "employeeId" text, salary double precision, "calcDays" double precision, "payableDays" double precision, "unpaidDays" double precision, "netPayable" double precision)`;
      const updated = await db.exec(
        `UPDATE leads.payroll p SET fixed_salary = r.salary, calc_days = r."calcDays", payable_days = r."payableDays", unpaid_leave_days = r."unpaidDays", net_payable = r."netPayable"
           FROM ${input} WHERE p.id = r."payrollId"`,
        [JSON.stringify(rows.filter((r) => r.payrollId))],
      );
      const created = await db.exec(
        `INSERT INTO leads.payroll (id, company_id, employee_id, month, fixed_salary, calc_days, payable_days, unpaid_leave_days, adjustments, net_payable)
         SELECT ${NEW_ID}, $2, r."employeeId", $3, r.salary, r."calcDays", r."payableDays", r."unpaidDays", 0, r."netPayable" FROM ${input}`,
        [JSON.stringify(rows.filter((r) => !r.payrollId)), actor.companyId, month],
      );
      const summary = { created, updated, skipped: emps.filter(locked).map((e) => ({ employee: e.name as string, reason: `already ${existing.get(e.id).status}` })) };
      await this.audit.log(actor, "payroll.generated", "payroll", null, null, { month, employeeId: employeeId ?? null, ...summary }, null, db);
      return { month, asOf, settings, ...summary };
    });
  }

  /** Authorised adjustment on a draft row (bonus, deduction); a note is mandatory. Net pay is recomputed. */
  adjust(actor: Principal, id: string, dto: AdjustmentDto) {
    return this.sql.tx(async (db) => {
      const p = await db.one<any>(`SELECT * FROM leads.payroll WHERE id = $1 AND company_id = $2 FOR UPDATE`, [id, actor.companyId]);
      if (!p) throw new NotFoundException("Payroll record not found");
      if (p.status !== "draft") throw new ConflictException(`A ${p.status} payroll record cannot be adjusted`);
      const net = Math.round(((p.fixedSalary / p.calcDays) * p.payableDays + dto.adjustments + Number.EPSILON) * 100) / 100;
      await db.exec(`UPDATE leads.payroll SET adjustments = $2, adjustment_note = $3, net_payable = $4 WHERE id = $1`, [id, dto.adjustments, dto.adjustments === 0 ? null : (dto.note ?? null), net]);
      await this.audit.log(actor, "payroll.adjusted", "payroll", id, { adjustments: p.adjustments, netPayable: p.netPayable }, { adjustments: dto.adjustments, netPayable: net }, dto.note ?? null, db);
      return this.one(db, actor.companyId, id);
    });
  }

  private move(actor: Principal, id: string, from: string, to: "approved" | "finalized") {
    return this.sql.tx(async (db) => {
      const p = await db.one<any>(`SELECT * FROM leads.payroll WHERE id = $1 AND company_id = $2 FOR UPDATE`, [id, actor.companyId]);
      if (!p) throw new NotFoundException("Payroll record not found");
      if (p.status !== from) throw new ConflictException(`A ${p.status} payroll record cannot be ${to}${p.status === "finalized" ? " (it is locked)" : ""}`);
      if (to === "approved") await db.exec(`UPDATE leads.payroll SET status = 'approved', approved_by = $2, approved_at = now() WHERE id = $1`, [id, actor.id]);
      else await db.exec(`UPDATE leads.payroll SET status = 'finalized', finalized_by = $2, finalized_at = now() WHERE id = $1`, [id, actor.id]);
      await this.audit.log(actor, `payroll.${to}`, "payroll", id, { status: p.status, netPayable: p.netPayable }, { status: to, netPayable: p.netPayable }, null, db);
      return this.one(db, actor.companyId, id);
    });
  }

  approve(actor: Principal, id: string) {
    return this.move(actor, id, "draft", "approved");
  }

  /** After this the row is locked: the database refuses any further change or deletion. */
  async finalize(actor: Principal, id: string) {
    const row = await this.move(actor, id, "approved", "finalized");
    // From now on the employee can open the salary slip. No amount here: a push shows on the locked phone.
    const slip = await this.sql.one<{ month: string; userId: string | null }>(`SELECT p.month, e.user_id FROM ${FROM} WHERE p.id = $1`, [id]);
    if (slip?.userId) {
      const month = new Date(`${slip.month}-01T00:00:00Z`).toLocaleDateString("en-IN", { month: "long", year: "numeric", timeZone: "UTC" });
      await this.notifications.notify({ companyId: actor.companyId, userId: slip.userId, event: "payslip_ready", title: "Salary slip ready", body: `Your salary slip for ${month} is ready.`, entity: "payroll", entityId: id });
    }
    return row;
  }
}

