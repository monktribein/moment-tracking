import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from "@nestjs/common";
import { addDays, guarded, todayIst } from "../../../backend/src/common/eco/http";
import { paginate, Where } from "../../../backend/src/common/eco/pagination";
import { distanceMeters } from "../../../backend/src/database/pg/geo";
import { type Db, SqlService } from "../../../backend/src/database/sql/sql.service";
import { AuditService } from "../../../backend/src/modules/audit/application/audit.service";
import { WhatsAppService } from "../../../backend/src/modules/notifications/application/whatsapp.service";
import type { InAppEvent } from "../../../backend/src/modules/notifications/domain/whatsapp.types";
import { can, type Principal } from "../../../backend/src/modules/rbac/domain/principal";
import { readFix } from "../../../backend/src/modules/sales/domain/visit-state";
import { moduleDisabled, type CompanyModule } from "../../../backend/src/modules/platform/domain/company-modules";
import { NEW_ID } from "../../../backend/src/modules/users-employees/application/account.service";
import {
  countCalls,
  daysOfMonth,
  dcrDateProblem,
  inScope,
  LOCATION_LEARN_ACCURACY_M,
  monthOpenForPlanning,
  type PartyType,
  type Scope,
  tourPlanAdherence,
} from "../domain/pharma-rules";
import type { DashboardQueryDto, DcrDayQueryDto, DcrQueryDto, RecordVisitDto, SaveTourPlanDto, SubmitDcrDto, TourPlanQueryDto, VisitQueryDto } from "../presentation/pharma.dto";
import { PharmaScopeService } from "./pharma-scope.service";

/** The module each kind of party belongs to: a doctor visit needs Doctor CRM, a chemist or stockist one Chemists & stockists. */
const PARTY_MODULE: Record<PartyType, string> = { doctor: "pharma_doctors", chemist: "pharma_trade", stockist: "pharma_trade" };

function assertPartyModule(actor: Principal, type: PartyType): void {
  const module = PARTY_MODULE[type];
  if (!actor.modules.includes(module)) throw moduleDisabled(module as CompanyModule);
}

const PARTY_TABLE: Record<PartyType, { table: string; name: string; column: string; teamScoped: boolean }> = {
  doctor: { table: "pharma_doctors", name: "name", column: "doctor_id", teamScoped: true },
  chemist: { table: "pharma_chemists", name: "firm_name", column: "chemist_id", teamScoped: true },
  stockist: { table: "pharma_stockists", name: "firm_name", column: "stockist_id", teamScoped: false },
};

const VISIT_COLS = `v.id, v.employee_id, e.name AS employee_name, v.visit_date, v.party_type, v.doctor_id, v.chemist_id, v.stockist_id,
  coalesce(d.name, c.firm_name, s.firm_name) AS party_name, d.specialization AS doctor_specialization, coalesce(d.city, c.city, s.city) AS party_city,
  v.lat, v.lng, v.accuracy, v.distance_m, v.checkin_at, v.products_detailed, v.samples, v.joint_employee_id, je.name AS joint_employee_name,
  v.feedback, v.next_followup_date, v.created_at`;
const VISIT_FROM = `leads.pharma_visits v JOIN leads.employees e ON e.id = v.employee_id
  LEFT JOIN leads.employees je ON je.id = v.joint_employee_id
  LEFT JOIN leads.pharma_doctors d ON d.id = v.doctor_id
  LEFT JOIN leads.pharma_chemists c ON c.id = v.chemist_id
  LEFT JOIN leads.pharma_stockists s ON s.id = v.stockist_id`;

const DCR_COLS = `r.id, r.employee_id, e.name AS employee_name, e.employee_code, r.report_date, r.work_type, r.area, r.remarks, r.doctor_calls, r.chemist_calls, r.stockist_calls,
  r.status, r.submitted_at, r.reviewed_by, rv.name AS reviewed_by_name, r.reviewed_at, r.review_note`;
const DCR_FROM = `leads.pharma_dcrs r JOIN leads.employees e ON e.id = r.employee_id LEFT JOIN leads.lead_users rv ON rv.id = r.reviewed_by`;

const PLAN_COLS = `p.id, p.employee_id, e.name AS employee_name, e.employee_code, p.month, p.status, p.submitted_at, p.reviewed_by, rv.name AS reviewed_by_name, p.reviewed_at, p.review_note,
  (SELECT count(*)::int FROM leads.pharma_tour_plan_days pd WHERE pd.plan_id = p.id) AS day_count, p.created_at, p.updated_at`;
const PLAN_FROM = `leads.pharma_tour_plans p JOIN leads.employees e ON e.id = p.employee_id LEFT JOIN leads.lead_users rv ON rv.id = p.reviewed_by`;

/** Restricts `col` (an employee id column) to the caller's scope. */
function scoped(where: Where, scope: Scope, col: string): void {
  if (!scope.all) where.raw(`${col} = ANY(${where.param(scope.ids)}::text[])`);
}

@Injectable()
export class PharmaFieldService {
  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
    private readonly scopes: PharmaScopeService,
    private readonly notifier: WhatsAppService,
  ) {}

  /** An in-app (and push) note to the employee behind `employeeId`; never fails the request. */
  private async tell(actor: Principal, employeeId: string, event: InAppEvent, title: string, body: string, entity: string, entityId: string): Promise<void> {
    try {
      const emp = await this.sql.one<{ userId: string | null }>(`SELECT user_id FROM leads.employees WHERE id = $1 AND company_id = $2`, [employeeId, actor.companyId]);
      if (!emp?.userId || emp.userId === actor.id) return;
      await this.notifier.notify({ companyId: actor.companyId, event, userId: emp.userId, title, body, entity, entityId });
    } catch {
      // A missing notification must not undo an approval.
    }
  }

  // ------------------------------------------------------------------ visits
  async listVisits(actor: Principal, query: VisitQueryDto) {
    const scope = await this.scopes.scope(actor);
    const where = new Where().eq("v.company_id = ?", actor.companyId).eq("v.employee_id = ?", query.employeeId).eq("v.party_type = ?", query.partyType);
    where.eq("v.doctor_id = ?", query.doctorId).eq("v.chemist_id = ?", query.chemistId).eq("v.stockist_id = ?", query.stockistId);
    where.eq("v.visit_date >= ?", query.from).eq("v.visit_date <= ?", query.to);
    if (!scope.all) where.raw(`(v.employee_id = ANY(${where.param(scope.ids)}::text[]) OR v.joint_employee_id = ${where.param(actor.employeeId ?? "")})`);
    where.search(["e.name", "d.name", "c.firm_name", "s.firm_name", "v.feedback"], query.search);
    return paginate(this.sql, { select: VISIT_COLS, from: VISIT_FROM, where, sorts: { checkinAt: "v.checkin_at", visitDate: "v.visit_date", employee: "e.name" }, query, tiebreak: "v.id" });
  }

  async getVisit(actor: Principal, id: string, db: Db = this.sql) {
    const scope = await this.scopes.scope(actor, db);
    const where = new Where().eq("v.company_id = ?", actor.companyId).eq("v.id = ?", id);
    if (!scope.all) where.raw(`(v.employee_id = ANY(${where.param(scope.ids)}::text[]) OR v.joint_employee_id = ${where.param(actor.employeeId ?? "")})`);
    const visit = await db.one<any>(`SELECT ${VISIT_COLS} FROM ${VISIT_FROM} ${where.sql}`, where.params);
    if (!visit) throw new NotFoundException("Visit not found");
    const productIds = [...new Set<string>([...(visit.productsDetailed ?? []), ...((visit.samples ?? []) as { productId: string }[]).map((s) => s.productId)])];
    const products = productIds.length ? await db.all<{ id: string; name: string }>(`SELECT id, name FROM leads.pharma_products WHERE id = ANY($1::text[]) AND company_id = $2`, [productIds, actor.companyId]) : [];
    const names = new Map(products.map((p) => [p.id, p.name]));
    return {
      ...visit,
      products: (visit.productsDetailed ?? []).map((pid: string) => ({ id: pid, name: names.get(pid) ?? "Unknown product" })),
      samples: ((visit.samples ?? []) as { productId: string; quantity: number }[]).map((s) => ({ ...s, productName: names.get(s.productId) ?? "Unknown product" })),
    };
  }

  /**
   * A call on a doctor, chemist or stockist, recorded on the spot: the GPS fix is required and
   * dates the visit (India time). The day's DCR must not be submitted yet.
   */
  async recordVisit(actor: Principal, dto: RecordVisitDto) {
    const employeeId = this.scopes.self(actor);
    const fix = readFix(dto);
    if (!fix) throw new BadRequestException("A valid GPS location is required to record a visit. Allow location access and try again.");
    const visitDate = fix.at.toLocaleDateString("en-CA", { timeZone: "Asia/Kolkata" });
    const party = PARTY_TABLE[dto.partyType];
    assertPartyModule(actor, dto.partyType);

    if (dto.clientRef) {
      const existing = await this.sql.one<{ id: string }>(`SELECT id FROM leads.pharma_visits WHERE employee_id = $1 AND client_ref = $2`, [employeeId, dto.clientRef]);
      if (existing) return this.getVisit(actor, existing.id);
    }

    return guarded(
      () =>
        this.sql.tx(async (db) => {
          const scope = await this.scopes.scope(actor, db);
          const target = await db.one<{ isActive: boolean; assignedEmployeeId: string | null; createdBy: string | null; lat: number | null; lng: number | null }>(
            `SELECT is_active, assigned_employee_id, created_by, lat, lng FROM leads.${party.table} WHERE id = $1 AND company_id = $2 FOR UPDATE`,
            [dto.partyId, actor.companyId],
          );
          if (!target || (party.teamScoped && !inScope(scope, target.assignedEmployeeId) && target.createdBy !== actor.id)) throw new BadRequestException(`That ${dto.partyType} was not found in your list`);
          if (!target.isActive) throw new BadRequestException(`That ${dto.partyType} is inactive`);

          const dcr = await db.one<{ status: string }>(`SELECT status FROM leads.pharma_dcrs WHERE employee_id = $1 AND report_date = $2`, [employeeId, visitDate]);
          if (dcr && dcr.status !== "rejected") throw new ConflictException(`Your Daily Call Report for ${visitDate} is already ${dcr.status}. Visits for that day can no longer be added.`);

          const productIds = [...new Set([...(dto.productIds ?? []), ...(dto.samples ?? []).map((s) => s.productId)])];
          if (productIds.length) {
            const found = await db.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.pharma_products WHERE id = ANY($1::text[]) AND company_id = $2 AND is_active`, [productIds, actor.companyId]);
            if ((found?.n ?? 0) !== productIds.length) throw new BadRequestException("A product was not found or is inactive");
          }
          if (dto.jointEmployeeId) {
            if (dto.jointEmployeeId === employeeId) throw new BadRequestException("Joint working needs another employee");
            await this.scopes.assertCompanyEmployee(actor, dto.jointEmployeeId, "Joint working employee", db);
          }

          const hasPlace = target.lat !== null && target.lng !== null;
          const distance = hasPlace ? Math.round(distanceMeters([fix.lng, fix.lat], [target.lng!, target.lat!])) : null;
          const row = await db.one<{ id: string }>(
            `INSERT INTO leads.pharma_visits (id, company_id, employee_id, visit_date, party_type, ${party.column}, lat, lng, accuracy, distance_m, checkin_at, products_detailed, samples, joint_employee_id, feedback, next_followup_date, client_ref, created_by)
             VALUES (${NEW_ID}, $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11::text[], $12::jsonb, $13, $14, $15, $16, $17) RETURNING id`,
            [
              actor.companyId, employeeId, visitDate, dto.partyType, dto.partyId, fix.lat, fix.lng, fix.accuracy || null, distance, fix.at,
              dto.productIds ?? [], JSON.stringify(dto.samples ?? []), dto.jointEmployeeId ?? null, dto.feedback ?? null, dto.nextFollowupDate ?? null, dto.clientRef ?? null, actor.id,
            ],
          );
          // The first good fix at a clinic or shop with no saved location becomes its location.
          if (!hasPlace && fix.accuracy > 0 && fix.accuracy <= LOCATION_LEARN_ACCURACY_M)
            await db.exec(`UPDATE leads.${party.table} SET lat = $2, lng = $3 WHERE id = $1 AND lat IS NULL`, [dto.partyId, fix.lat, fix.lng]);
          const visit = await this.getVisit(actor, row!.id, db);
          await this.audit.log(actor, "pharma_visit.recorded", "pharma_visit", row!.id, null, { partyType: dto.partyType, partyId: dto.partyId, lat: fix.lat, lng: fix.lng, accuracy: fix.accuracy, distanceM: distance, at: fix.at }, null, db);
          return visit;
        }),
      "This visit was already recorded",
    );
  }

  // ------------------------------------------------------------------ DCR
  /**
   * One employee's day: the visits, the DCR (when filed) and the tour plan's day (when planned).
   * The DCR form starts from this, so nothing is typed twice.
   */
  async dcrDay(actor: Principal, query: DcrDayQueryDto) {
    const scope = await this.scopes.scope(actor);
    const employeeId = query.employeeId ?? this.scopes.self(actor);
    if (!inScope(scope, employeeId)) throw new NotFoundException("Employee not found in your team");
    const date = query.date ?? todayIst();
    const employee = await this.sql.one(`SELECT e.id, e.name, e.employee_code, r.code AS role FROM leads.employees e LEFT JOIN leads.roles r ON r.id = e.role_id WHERE e.id = $1 AND e.company_id = $2`, [employeeId, actor.companyId]);
    if (!employee) throw new NotFoundException("Employee not found");
    const [visits, dcr, planned] = await Promise.all([
      this.sql.all<any>(`SELECT ${VISIT_COLS} FROM ${VISIT_FROM} WHERE v.company_id = $1 AND v.employee_id = $2 AND v.visit_date = $3 ORDER BY v.checkin_at`, [actor.companyId, employeeId, date]),
      this.sql.one(`SELECT ${DCR_COLS} FROM ${DCR_FROM} WHERE r.company_id = $1 AND r.employee_id = $2 AND r.report_date = $3`, [actor.companyId, employeeId, date]),
      this.sql.one(
        `SELECT pd.work_type, pd.area, pd.doctor_ids, pd.chemist_ids, pd.stockist_ids, pd.joint_employee_id, pd.notes, p.status AS plan_status
           FROM leads.pharma_tour_plan_days pd JOIN leads.pharma_tour_plans p ON p.id = pd.plan_id
          WHERE p.company_id = $1 AND p.employee_id = $2 AND pd.plan_date = $3 AND p.status IN ('submitted', 'approved')`,
        [actor.companyId, employeeId, date],
      ),
    ]);
    return { date, employee, visits, counts: countCalls(visits), dcr, planned, canSubmit: employeeId === actor.employeeId && !dcrDateProblem(date, todayIst()) && (!dcr || (dcr as any).status === "rejected") };
  }

  async listDcrs(actor: Principal, query: DcrQueryDto) {
    const scope = await this.scopes.scope(actor);
    const where = new Where().eq("r.company_id = ?", actor.companyId).eq("r.employee_id = ?", query.employeeId).eq("r.status = ?", query.status);
    where.eq("r.report_date >= ?", query.from).eq("r.report_date <= ?", query.to);
    scoped(where, scope, "r.employee_id");
    if (query.toReview) {
      where.eq("r.status = ?", "submitted");
      if (actor.employeeId) where.raw(`r.employee_id <> ${where.param(actor.employeeId)}`);
    }
    where.search(["e.name", "e.employee_code", "r.area"], query.search);
    return paginate(this.sql, { select: DCR_COLS, from: DCR_FROM, where, sorts: { reportDate: "r.report_date", submittedAt: "r.submitted_at", employee: "e.name" }, query, tiebreak: "r.id" });
  }

  /** Files (or, after a rejection, re-files) the caller's DCR for a day. The counts come from that day's visits. */
  async submitDcr(actor: Principal, dto: SubmitDcrDto) {
    const employeeId = this.scopes.self(actor);
    const problem = dcrDateProblem(dto.date, todayIst());
    if (problem) throw new BadRequestException(problem);
    const workType = dto.workType ?? "field";
    return guarded(
      () =>
        this.sql.tx(async (db) => {
          const visits = await db.all<{ partyType: string }>(`SELECT party_type FROM leads.pharma_visits WHERE employee_id = $1 AND visit_date = $2`, [employeeId, dto.date]);
          const counts = countCalls(visits);
          if (workType === "field" && !visits.length) throw new BadRequestException("Record at least one visit for a field working day, or choose another work type (meeting, training, leave ...)");
          const existing = await db.one<{ id: string; status: string }>(`SELECT id, status FROM leads.pharma_dcrs WHERE employee_id = $1 AND report_date = $2 FOR UPDATE`, [employeeId, dto.date]);
          if (existing && existing.status !== "rejected") throw new ConflictException(`Your Daily Call Report for ${dto.date} is already ${existing.status}`);
          let id = existing?.id;
          if (existing)
            await db.exec(
              `UPDATE leads.pharma_dcrs SET work_type = $2, area = $3, remarks = $4, doctor_calls = $5, chemist_calls = $6, stockist_calls = $7, status = 'submitted', submitted_at = now(), reviewed_by = NULL, reviewed_at = NULL, review_note = NULL WHERE id = $1`,
              [existing.id, workType, dto.area ?? null, dto.remarks ?? null, counts.doctorCalls, counts.chemistCalls, counts.stockistCalls],
            );
          else
            id = (await db.one<{ id: string }>(
              `INSERT INTO leads.pharma_dcrs (id, company_id, employee_id, report_date, work_type, area, remarks, doctor_calls, chemist_calls, stockist_calls) VALUES (${NEW_ID}, $1, $2, $3, $4, $5, $6, $7, $8, $9) RETURNING id`,
              [actor.companyId, employeeId, dto.date, workType, dto.area ?? null, dto.remarks ?? null, counts.doctorCalls, counts.chemistCalls, counts.stockistCalls],
            ))!.id;
          await this.audit.log(actor, existing ? "pharma_dcr.resubmitted" : "pharma_dcr.submitted", "pharma_dcr", id!, existing ? { status: "rejected" } : null, { date: dto.date, workType, ...counts }, null, db);
          return db.one(`SELECT ${DCR_COLS} FROM ${DCR_FROM} WHERE r.id = $1`, [id]);
        }),
      "This Daily Call Report was already submitted",
    );
  }

  /** A manager approves or rejects a DCR of someone in their reporting line (never their own). */
  async reviewDcr(actor: Principal, id: string, decision: "approved" | "rejected", note?: string) {
    const result = await this.sql.tx(async (db) => {
      const scope = await this.scopes.scope(actor, db);
      const dcr = await db.one<{ employeeId: string; status: string; reportDate: string }>(`SELECT employee_id, status, report_date FROM leads.pharma_dcrs WHERE id = $1 AND company_id = $2 FOR UPDATE`, [id, actor.companyId]);
      if (!dcr || !inScope(scope, dcr.employeeId)) throw new NotFoundException("Daily Call Report not found");
      if (dcr.employeeId === actor.employeeId) throw new ForbiddenException("You cannot approve your own Daily Call Report");
      if (dcr.status !== "submitted") throw new ConflictException(`This report is already ${dcr.status}`);
      await db.exec(`UPDATE leads.pharma_dcrs SET status = $2, reviewed_by = $3, reviewed_at = now(), review_note = $4 WHERE id = $1`, [id, decision, actor.id, note ?? null]);
      await this.audit.log(actor, `pharma_dcr.${decision}`, "pharma_dcr", id, { status: "submitted" }, { status: decision }, note ?? null, db);
      return { dcr, row: await db.one(`SELECT ${DCR_COLS} FROM ${DCR_FROM} WHERE r.id = $1`, [id]) };
    });
    await this.tell(actor, result.dcr.employeeId, `pharma_dcr_${decision}`, `DCR ${decision}: ${result.dcr.reportDate}`, note ?? "", "pharma_dcr", id);
    return result.row;
  }

  // ------------------------------------------------------------------ tour plans
  async listTourPlans(actor: Principal, query: TourPlanQueryDto) {
    const scope = await this.scopes.scope(actor);
    const where = new Where().eq("p.company_id = ?", actor.companyId).eq("p.month = ?", query.month).eq("p.employee_id = ?", query.employeeId).eq("p.status = ?", query.status);
    scoped(where, scope, "p.employee_id");
    if (query.toReview) {
      where.eq("p.status = ?", "submitted");
      if (actor.employeeId) where.raw(`p.employee_id <> ${where.param(actor.employeeId)}`);
    } else if (!query.status) where.raw(`(p.status <> 'draft' OR p.employee_id = ${where.param(actor.employeeId ?? "")})`);
    where.search(["e.name", "e.employee_code"], query.search);
    return paginate(this.sql, { select: PLAN_COLS, from: PLAN_FROM, where, sorts: { month: "p.month", submittedAt: "p.submitted_at", employee: "e.name" }, query, tiebreak: "p.id" });
  }

  /** A plan with its days (names resolved) and planned-against-actual up to today. */
  async getTourPlan(actor: Principal, id: string, db: Db = this.sql) {
    const scope = await this.scopes.scope(actor, db);
    const plan = await db.one<any>(`SELECT ${PLAN_COLS} FROM ${PLAN_FROM} WHERE p.id = $1 AND p.company_id = $2`, [id, actor.companyId]);
    if (!plan || !inScope(scope, plan.employeeId) || (plan.status === "draft" && plan.employeeId !== actor.employeeId && !scope.all)) throw new NotFoundException("Tour plan not found");
    return this.planWithDays(actor, plan, db);
  }

  private async planWithDays(actor: Principal, plan: any, db: Db) {
    const days = await db.all<any>(
      `SELECT pd.id, pd.plan_date, pd.work_type, pd.area, pd.doctor_ids, pd.chemist_ids, pd.stockist_ids, pd.joint_employee_id, je.name AS joint_employee_name, pd.notes
         FROM leads.pharma_tour_plan_days pd LEFT JOIN leads.employees je ON je.id = pd.joint_employee_id WHERE pd.plan_id = $1 ORDER BY pd.plan_date`,
      [plan.id],
    );
    const ids = (k: string) => [...new Set(days.flatMap((d) => d[k] as string[]))];
    const [doctors, chemists, stockists, visits] = await Promise.all([
      db.all<{ id: string; name: string }>(`SELECT id, name FROM leads.pharma_doctors WHERE id = ANY($1::text[]) AND company_id = $2`, [ids("doctorIds"), actor.companyId]),
      db.all<{ id: string; name: string }>(`SELECT id, firm_name AS name FROM leads.pharma_chemists WHERE id = ANY($1::text[]) AND company_id = $2`, [ids("chemistIds"), actor.companyId]),
      db.all<{ id: string; name: string }>(`SELECT id, firm_name AS name FROM leads.pharma_stockists WHERE id = ANY($1::text[]) AND company_id = $2`, [ids("stockistIds"), actor.companyId]),
      db.all<any>(`SELECT visit_date, party_type, doctor_id, chemist_id, stockist_id FROM leads.pharma_visits WHERE employee_id = $1 AND visit_date LIKE $2`, [plan.employeeId, `${plan.month}-%`]),
    ]);
    const names: Record<string, string> = Object.fromEntries([...doctors, ...chemists, ...stockists].map((r) => [r.id, r.name]));
    const adherence = plan.status === "draft" ? null : tourPlanAdherence(days.map((d) => ({ planDate: d.planDate, workType: d.workType, doctorIds: d.doctorIds, chemistIds: d.chemistIds, stockistIds: d.stockistIds })), visits, todayIst());
    return { ...plan, days, names, adherence };
  }

  /** The caller's plan for a month (an empty draft when none was started). */
  async myTourPlan(actor: Principal, month?: string) {
    const employeeId = this.scopes.self(actor);
    const m = month ?? todayIst().slice(0, 7);
    const plan = await this.sql.one<any>(`SELECT ${PLAN_COLS} FROM ${PLAN_FROM} WHERE p.company_id = $1 AND p.employee_id = $2 AND p.month = $3`, [actor.companyId, employeeId, m]);
    if (!plan) return { id: null, employeeId, month: m, status: "draft", days: [], names: {}, adherence: null, editable: monthOpenForPlanning(m, todayIst()) };
    const full = await this.planWithDays(actor, plan, this.sql);
    return { ...full, editable: ["draft", "rejected"].includes(plan.status) && monthOpenForPlanning(m, todayIst()) };
  }

  /** Saves the caller's plan for a month (all its days at once) while it is a draft or was rejected. */
  async saveTourPlan(actor: Principal, dto: SaveTourPlanDto) {
    const employeeId = this.scopes.self(actor);
    if (!monthOpenForPlanning(dto.month, todayIst())) throw new BadRequestException("A tour plan can be prepared only for this month or a later one");
    const inMonth = new Set(daysOfMonth(dto.month));
    const seen = new Set<string>();
    for (const d of dto.days) {
      if (!inMonth.has(d.date)) throw new BadRequestException(`${d.date} is not in ${dto.month}`);
      if (seen.has(d.date)) throw new BadRequestException(`${d.date} is planned twice`);
      seen.add(d.date);
    }
    return guarded(() =>
      this.sql.tx(async (db) => {
        const scope = await this.scopes.scope(actor, db);
        await this.assertPlanParties(actor, scope, dto, db);
        let plan = await db.one<{ id: string; status: string }>(`SELECT id, status FROM leads.pharma_tour_plans WHERE employee_id = $1 AND month = $2 FOR UPDATE`, [employeeId, dto.month]);
        if (plan && !["draft", "rejected"].includes(plan.status)) throw new ConflictException(`This tour plan is already ${plan.status} and cannot be changed`);
        if (!plan) plan = await db.one<{ id: string; status: string }>(`INSERT INTO leads.pharma_tour_plans (id, company_id, employee_id, month) VALUES (${NEW_ID}, $1, $2, $3) RETURNING id, status`, [actor.companyId, employeeId, dto.month]);
        await db.exec(`DELETE FROM leads.pharma_tour_plan_days WHERE plan_id = $1`, [plan!.id]);
        await db.exec(
          `INSERT INTO leads.pharma_tour_plan_days (id, company_id, plan_id, plan_date, work_type, area, doctor_ids, chemist_ids, stockist_ids, joint_employee_id, notes)
           SELECT ${NEW_ID}, $1, $2, d.date, coalesce(d."workType", 'field'), d.area, coalesce(d."doctorIds", '{}'), coalesce(d."chemistIds", '{}'), coalesce(d."stockistIds", '{}'), d."jointEmployeeId", d.notes
             FROM jsonb_to_recordset($3::jsonb) AS d(date text, "workType" text, area text, "doctorIds" text[], "chemistIds" text[], "stockistIds" text[], "jointEmployeeId" text, notes text)`,
          [actor.companyId, plan!.id, JSON.stringify(dto.days)],
        );
        await db.exec(`UPDATE leads.pharma_tour_plans SET updated_at = now() WHERE id = $1`, [plan!.id]);
        await this.audit.log(actor, "pharma_tour_plan.saved", "pharma_tour_plan", plan!.id, null, { month: dto.month, days: dto.days.length }, null, db);
        return this.getTourPlan(actor, plan!.id, db);
      }),
    );
  }

  /** Every doctor, chemist, stockist and joint-working employee in the plan must exist and be visible to the caller. */
  private async assertPlanParties(actor: Principal, scope: Scope, dto: SaveTourPlanDto, db: Db): Promise<void> {
    const check = async (type: PartyType, ids: string[]) => {
      if (!ids.length) return;
      assertPartyModule(actor, type);
      const party = PARTY_TABLE[type];
      const params: unknown[] = [ids, actor.companyId];
      let filter = "";
      if (party.teamScoped && !scope.all) {
        params.push(scope.ids, actor.id);
        filter = "AND (assigned_employee_id = ANY($3::text[]) OR created_by = $4)";
      }
      const found = await db.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.${party.table} WHERE id = ANY($1::text[]) AND company_id = $2 AND is_active ${filter}`, params);
      if ((found?.n ?? 0) !== ids.length) throw new BadRequestException(`A planned ${type} was not found in your list or is inactive`);
    };
    const all = (k: "doctorIds" | "chemistIds" | "stockistIds") => [...new Set(dto.days.flatMap((d) => d[k] ?? []))];
    await check("doctor", all("doctorIds"));
    await check("chemist", all("chemistIds"));
    await check("stockist", all("stockistIds"));
    const joint = [...new Set(dto.days.map((d) => d.jointEmployeeId).filter((j): j is string => !!j))];
    if (joint.includes(actor.employeeId ?? "")) throw new BadRequestException("Joint working needs another employee");
    if (joint.length) await this.scopes.assertCompanyEmployees(actor, joint, "Joint working employee", db);
  }

  async submitTourPlan(actor: Principal, id: string) {
    const employeeId = this.scopes.self(actor);
    return this.sql.tx(async (db) => {
      const plan = await db.one<{ employeeId: string; status: string; month: string }>(`SELECT employee_id, status, month FROM leads.pharma_tour_plans WHERE id = $1 AND company_id = $2 FOR UPDATE`, [id, actor.companyId]);
      if (!plan || plan.employeeId !== employeeId) throw new NotFoundException("Tour plan not found");
      if (!["draft", "rejected"].includes(plan.status)) throw new ConflictException(`This tour plan is already ${plan.status}`);
      const days = await db.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.pharma_tour_plan_days WHERE plan_id = $1`, [id]);
      if (!days?.n) throw new BadRequestException("Plan at least one day before submitting");
      await db.exec(`UPDATE leads.pharma_tour_plans SET status = 'submitted', submitted_at = now(), reviewed_by = NULL, reviewed_at = NULL, review_note = NULL WHERE id = $1`, [id]);
      await this.audit.log(actor, "pharma_tour_plan.submitted", "pharma_tour_plan", id, { status: plan.status }, { status: "submitted" }, null, db);
      return this.getTourPlan(actor, id, db);
    });
  }

  async reviewTourPlan(actor: Principal, id: string, decision: "approved" | "rejected", note?: string) {
    const result = await this.sql.tx(async (db) => {
      const scope = await this.scopes.scope(actor, db);
      const plan = await db.one<{ employeeId: string; status: string; month: string }>(`SELECT employee_id, status, month FROM leads.pharma_tour_plans WHERE id = $1 AND company_id = $2 FOR UPDATE`, [id, actor.companyId]);
      if (!plan || !inScope(scope, plan.employeeId)) throw new NotFoundException("Tour plan not found");
      if (plan.employeeId === actor.employeeId) throw new ForbiddenException("You cannot approve your own tour plan");
      if (plan.status !== "submitted") throw new ConflictException(`This tour plan is ${plan.status}`);
      await db.exec(`UPDATE leads.pharma_tour_plans SET status = $2, reviewed_by = $3, reviewed_at = now(), review_note = $4 WHERE id = $1`, [id, decision, actor.id, note ?? null]);
      await this.audit.log(actor, `pharma_tour_plan.${decision}`, "pharma_tour_plan", id, { status: "submitted" }, { status: decision }, note ?? null, db);
      return { plan, full: await this.getTourPlan(actor, id, db) };
    });
    await this.tell(actor, result.plan.employeeId, `pharma_tour_plan_${decision}`, `Tour plan ${decision}: ${result.plan.month}`, note ?? "", "pharma_tour_plan", id);
    return result.full;
  }

  // ------------------------------------------------------------------ dashboard
  /** The pharma home: masters, today's field work, approvals waiting, this month's coverage and leaders. Scoped to the caller's team. */
  async dashboard(actor: Principal, query: DashboardQueryDto) {
    const scope = await this.scopes.scope(actor);
    const today = query.date ?? todayIst();
    const month = today.slice(0, 7);
    const c = actor.companyId;
    const team = scope.all ? null : scope.ids;
    // $2 is the team (NULL = everyone); every query below filters with it.
    const inTeam = (col: string) => `($2::text[] IS NULL OR ${col} = ANY($2::text[]))`;
    const crm = (table: string) => `SELECT count(*)::int AS n FROM leads.${table} m WHERE m.company_id = $1 AND m.is_active AND ($2::text[] IS NULL OR m.assigned_employee_id = ANY($2::text[]) OR m.created_by = $3)`;
    const reviewer = actor.employeeId ?? "";
    const [doctors, chemists, stockists, products, fieldForce, todayVisits, activeToday, dcrsToday, pendingDcrs, pendingPlans, monthVisits, covered, leaders, trend, recent] = await Promise.all([
      this.sql.one<{ n: number }>(crm("pharma_doctors"), [c, team, actor.id]),
      this.sql.one<{ n: number }>(crm("pharma_chemists"), [c, team, actor.id]),
      this.sql.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.pharma_stockists WHERE company_id = $1 AND is_active`, [c]),
      this.sql.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.pharma_products WHERE company_id = $1 AND is_active`, [c]),
      this.sql.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.employees e JOIN leads.roles r ON r.id = e.role_id WHERE e.company_id = $1 AND e.is_active AND r.code IN ('mr', 'asm', 'rsm', 'zsm', 'nsm') AND ${inTeam("e.id")}`, [c, team]),
      this.sql.all<{ partyType: string; n: number }>(`SELECT party_type, count(*)::int AS n FROM leads.pharma_visits WHERE company_id = $1 AND visit_date = $3 AND ${inTeam("employee_id")} GROUP BY party_type`, [c, team, today]),
      this.sql.one<{ n: number }>(`SELECT count(DISTINCT employee_id)::int AS n FROM leads.pharma_visits WHERE company_id = $1 AND visit_date = $3 AND ${inTeam("employee_id")}`, [c, team, today]),
      this.sql.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.pharma_dcrs WHERE company_id = $1 AND report_date = $3 AND ${inTeam("employee_id")}`, [c, team, today]),
      this.sql.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.pharma_dcrs WHERE company_id = $1 AND status = 'submitted' AND employee_id <> $3 AND ${inTeam("employee_id")}`, [c, team, reviewer]),
      this.sql.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.pharma_tour_plans WHERE company_id = $1 AND status = 'submitted' AND employee_id <> $3 AND ${inTeam("employee_id")}`, [c, team, reviewer]),
      this.sql.all<{ partyType: string; n: number }>(`SELECT party_type, count(*)::int AS n FROM leads.pharma_visits WHERE company_id = $1 AND visit_date LIKE $3 AND ${inTeam("employee_id")} GROUP BY party_type`, [c, team, `${month}-%`]),
      this.sql.one<{ n: number }>(
        `SELECT count(DISTINCT v.doctor_id)::int AS n FROM leads.pharma_visits v JOIN leads.pharma_doctors d ON d.id = v.doctor_id
          WHERE v.company_id = $1 AND v.visit_date LIKE $3 AND d.is_active AND ($2::text[] IS NULL OR d.assigned_employee_id = ANY($2::text[]) OR d.created_by = $4)`,
        [c, team, `${month}-%`, actor.id],
      ),
      this.sql.all(
        `SELECT v.employee_id, e.name AS employee_name, count(*) FILTER (WHERE v.party_type = 'doctor')::int AS doctor_calls,
                count(*) FILTER (WHERE v.party_type = 'chemist')::int AS chemist_calls, count(*) FILTER (WHERE v.party_type = 'stockist')::int AS stockist_calls,
                count(*)::int AS total, count(DISTINCT v.visit_date)::int AS field_days
           FROM leads.pharma_visits v JOIN leads.employees e ON e.id = v.employee_id
          WHERE v.company_id = $1 AND v.visit_date LIKE $3 AND ${inTeam("v.employee_id")}
          GROUP BY v.employee_id, e.name ORDER BY total DESC, e.name LIMIT 10`,
        [c, team, `${month}-%`],
      ),
      this.sql.all<{ visitDate: string; n: number }>(
        `SELECT visit_date, count(*)::int AS n FROM leads.pharma_visits WHERE company_id = $1 AND visit_date BETWEEN $3 AND $4 AND ${inTeam("employee_id")} GROUP BY visit_date ORDER BY visit_date`,
        [c, team, addDays(today, -13), today],
      ),
      this.sql.all(`SELECT ${VISIT_COLS} FROM ${VISIT_FROM} WHERE v.company_id = $1 AND ${inTeam("v.employee_id")} ORDER BY v.checkin_at DESC LIMIT 8`, [c, team]),
    ]);
    const byType = (rows: { partyType: string; n: number }[]) => Object.fromEntries(["doctor", "chemist", "stockist"].map((t) => [t, rows.find((r) => r.partyType === t)?.n ?? 0]));
    const trendMap = new Map(trend.map((t) => [t.visitDate, t.n]));
    return {
      date: today,
      month,
      scope: scope.all ? "company" : "team",
      masters: { doctors: doctors?.n ?? 0, chemists: chemists?.n ?? 0, stockists: stockists?.n ?? 0, products: products?.n ?? 0, fieldForce: fieldForce?.n ?? 0 },
      today: { visits: byType(todayVisits), activeEmployees: activeToday?.n ?? 0, dcrsSubmitted: dcrsToday?.n ?? 0 },
      approvals: {
        dcrs: can(actor, "dcr.approve") && actor.modules.includes("pharma_dcr") ? (pendingDcrs?.n ?? 0) : 0,
        tourPlans: can(actor, "tour_plans.approve") && actor.modules.includes("pharma_tour_plans") ? (pendingPlans?.n ?? 0) : 0,
      },
      /** The pharma modules the company has, so the page shows only their figures. */
      modules: actor.modules,
      monthVisits: byType(monthVisits),
      doctorCoverage: { covered: covered?.n ?? 0, total: doctors?.n ?? 0, percent: doctors?.n ? Math.round(((covered?.n ?? 0) / doctors.n) * 100) : null },
      leaders,
      trend: Array.from({ length: 14 }, (_, i) => addDays(today, i - 13)).map((d) => ({ date: d, visits: trendMap.get(d) ?? 0 })),
      recent,
    };
  }
}
