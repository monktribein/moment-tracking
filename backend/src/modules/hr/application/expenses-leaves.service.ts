import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from "@nestjs/common";
import { guarded, todayIst } from "../../../common/eco/http";
import { paginate, Where } from "../../../common/eco/pagination";
import { type Db, SqlService } from "../../../database/sql/sql.service";
import { AuditService } from "../../audit/application/audit.service";
import { WhatsAppService } from "../../notifications/application/whatsapp.service";
import { can, type Principal } from "../../rbac/domain/principal";
import { NEW_ID } from "../../users-employees/application/account.service";
import { checkIdempotencyKey, findIdempotent, rememberIdempotent } from "../../../common/eco/idempotency";
import type { ApproveExpenseDto, CreateExpenseDto, CreateLeaveDto, ExpenseQueryDto, LeaveQueryDto } from "../presentation/hr.dto";

/** HR and admin approve for everyone; any other approver only for the people who report to them, and never for themselves. */
const seesEveryone = (actor: Principal): boolean => actor.role === "admin" || actor.role === "hr";

@Injectable()
export class ExpensesLeavesService {
  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
    private readonly notifications: WhatsAppService,
  ) {}

  private needEmployee(actor: Principal): string {
    if (!actor.employeeId) throw new ForbiddenException("This is for employee accounts");
    return actor.employeeId;
  }

  /** Adds the visibility rule for a list of rows owned by `e.id` (employee). */
  private visibility(actor: Principal, where: Where, filterEmployee?: string): void {
    if (seesEveryone(actor)) {
      where.eq("e.id = ?", filterEmployee);
      return;
    }
    const me = where.param(actor.employeeId ?? "none");
    if (can(actor, "expenses.approve") || can(actor, "leaves.approve")) where.raw(`(e.id = ${me} OR e.manager_id = ${me})`);
    else where.raw(`e.id = ${me}`);
    if (actor.role === "support_manager") where.raw(`coalesce(r.code, '') NOT IN ('sales_manager', 'tele_sales', 'field_sales')`);
    else if (actor.role === "sales_manager") where.raw(`coalesce(r.code, '') NOT IN ('support_manager', 'field_support')`);
    if (filterEmployee) where.eq("e.id = ?", filterEmployee);
  }

  private async assertCanDecide(db: Db, actor: Principal, ownerEmployeeId: string, kind: string): Promise<void> {
    if (ownerEmployeeId === actor.employeeId) throw new ForbiddenException(`You cannot decide on your own ${kind}`);
    if (seesEveryone(actor)) return;
    const owner = await db.one<{ managerId: string | null }>(`SELECT manager_id FROM leads.employees WHERE id = $1`, [ownerEmployeeId]);
    if (!actor.employeeId || owner?.managerId !== actor.employeeId) throw new ForbiddenException(`You can only decide on ${kind}s of people who report to you`);
  }

  /**
   * A new claim or leave waits: the people who may decide about it hear it (the same rule as assertCanDecide):
   * HR, and the manager the employee reports to when their role can approve. If there is nobody, the admins.
   */
  private async notifyApprovers(actor: Principal, permission: "expenses.approve" | "leaves.approve", note: { event: "expense_requested" | "leave_requested"; title: string; body: string; entity: string; entityId: string }): Promise<void> {
    const approvers = await this.sql.all<{ id: string }>(
      `SELECT u.id FROM leads.employees a
         JOIN leads.lead_users u ON u.id = a.user_id AND coalesce(u.is_active, true)
         JOIN leads.roles r ON r.id = a.role_id
        WHERE a.company_id = $1 AND a.is_active AND a.id <> $2
          AND (r.code = 'hr' OR a.id = (SELECT manager_id FROM leads.employees WHERE id = $2))
          AND EXISTS (SELECT 1 FROM leads.role_permissions rp JOIN leads.permissions p ON p.id = rp.permission_id WHERE rp.role_id = r.id AND p.code = $3)`,
      [actor.companyId, actor.employeeId, permission],
    );
    if (approvers.length) await this.notifications.notifyUsers(approvers.map((a) => a.id), { ...note, companyId: actor.companyId });
    else await this.notifications.notifyAdmins(actor.companyId, note);
  }

  private async userOf(companyId: string, employeeId: string): Promise<string | null> {
    return (await this.sql.one<{ userId: string | null }>(`SELECT user_id FROM leads.employees WHERE id = $1 AND company_id = $2`, [employeeId, companyId]))?.userId ?? null;
  }

  // ---------------------------------------------------------------- expenses
  /** One page of claims. With the first one come the amounts that wait, were approved and were refused, over all pages. */
  async listExpenses(actor: Principal, query: ExpenseQueryDto) {
    const where = new Where().eq("x.company_id = ?", actor.companyId).eq("x.status = ?", query.status).eq("x.expense_date >= ?", query.from).eq("x.expense_date <= ?", query.to);
    this.visibility(actor, where, query.employeeId);
    where.search(["e.name", "x.category", "x.description"], query.search);
    const claimed = "coalesce((x._extra->>'claimedAmount')::double precision, x.amount)";
    const from = "leads.expenses x JOIN leads.employees e ON e.id = x.employee_id LEFT JOIN leads.roles r ON r.id = e.role_id";
    const page = await paginate(this.sql, {
      select: `x.id, x.employee_id, e.name AS employee_name, x.expense_date, x.category,
        ${claimed} AS claimed_amount,
        x.amount,
        coalesce((x._extra->>'remainingAmount')::double precision, 0) AS remaining_amount,
        x.description, x._extra->>'approvalReason' AS approval_reason, x.receipt_key, x.visit_id, x.status, x.rejection_reason, x.reimbursed_at, x.reimbursement_ref, x.created_at`,
      from,
      where,
      sorts: { expenseDate: "x.expense_date", createdAt: "x.created_at", amount: "x.amount", status: "x.status" },
      query,
      tiebreak: "x.id",
    });
    if (page.page > 1) return page;
    const summary = await this.sql.one<{ pending: number; approved: number; rejected: number }>(
      `SELECT coalesce(sum(${claimed}) FILTER (WHERE x.status = 'submitted'), 0)::double precision AS pending,
              coalesce(sum(x.amount) FILTER (WHERE x.status IN ('approved', 'reimbursed')), 0)::double precision AS approved,
              coalesce(sum(${claimed}) FILTER (WHERE x.status = 'rejected'), 0)::double precision AS rejected
         FROM ${from} ${where.sql}`,
      where.params,
    );
    return { ...page, summary };
  }

  /** A retried request with the same Idempotency-Key returns the claim made the first time and tells nobody again. */
  async createExpense(actor: Principal, dto: CreateExpenseDto, idempotencyKey?: string) {
    const employeeId = this.needEmployee(actor);
    const key = checkIdempotencyKey(idempotencyKey);
    if (dto.expenseDate > todayIst()) throw new BadRequestException("The expense date cannot be in the future");
    if (dto.receiptKey && !dto.receiptKey.startsWith(`${actor.companyId}/`)) throw new BadRequestException("The receipt file key is not valid");
    let created: string | null = null;
    const expense = await guarded(() =>
      this.sql.tx(async (db) => {
        const replay = await findIdempotent(db, "expenses", "employee_id", employeeId, key);
        if (replay) return db.one(`SELECT * FROM leads.expenses WHERE id = $1`, [replay]);
        const limit = await db.one<{ value: number }>(`SELECT value FROM leads.system_settings WHERE company_id = $1 AND key = 'expenses.receipt_required_above'`, [actor.companyId]);
        const receiptAbove = Number(limit?.value ?? 500);
        if (dto.amount > receiptAbove && !dto.receiptKey) throw new BadRequestException(`A receipt is required for expenses above ${receiptAbove}`);
        if (dto.visitId && !(await db.one(`SELECT 1 FROM leads.sales_visits WHERE id = $1 AND company_id = $2 AND employee_id = $3`, [dto.visitId, actor.companyId, employeeId]))) throw new BadRequestException("That visit is not yours");
        const row = await db.one<{ id: string }>(
          `INSERT INTO leads.expenses (id, company_id, employee_id, expense_date, category, amount, description, receipt_key, visit_id) VALUES (${NEW_ID}, $1, $2, $3, $4, $5, $6, $7, $8) RETURNING id`,
          [actor.companyId, employeeId, dto.expenseDate, dto.category, dto.amount, dto.description ?? null, dto.receiptKey ?? null, dto.visitId ?? null],
        );
        await rememberIdempotent(db, "expenses", row!.id, key);
        await this.audit.log(actor, "expense.submitted", "expense", row!.id, null, dto, null, db);
        created = row!.id;
        return db.one(`SELECT * FROM leads.expenses WHERE id = $1`, [row!.id]);
      }),
    );
    if (created) await this.notifyApprovers(actor, "expenses.approve", { event: "expense_requested", title: `Expense to approve: ${actor.name}`, body: `₹${dto.amount} · ${dto.category} · ${dto.expenseDate}`, entity: "expense", entityId: created });
    return expense;
  }

  private async decideExpense(actor: Principal, id: string, action: "approved" | "rejected" | "reimbursed", reason: string | null, ref?: string, approvedAmount?: number) {
    const from = action === "reimbursed" ? "approved" : "submitted";
    const decided = await this.sql.tx(async (db) => {
      const x = await db.one<any>(`SELECT * FROM leads.expenses WHERE id = $1 AND company_id = $2 FOR UPDATE`, [id, actor.companyId]);
      if (!x) throw new NotFoundException("Expense not found");
      await this.assertCanDecide(db, actor, x.employeeId, "expense");
      if (x.status !== from) throw new ConflictException(`A ${x.status} expense cannot be ${action}`);
      const cleanReason = reason?.trim() || null;
      let logReason = cleanReason ?? ref ?? null;
      let nextAmount = Number(x.amount);
      let remaining = 0;

      if (action === "reimbursed") {
        await db.exec(`UPDATE leads.expenses SET status = 'reimbursed', reimbursed_at = now(), reimbursed_by = $2, reimbursement_ref = $3 WHERE id = $1`, [id, actor.id, ref ?? null]);
      } else if (action === "approved") {
        const claimed = Math.round(Number(x.amount) * 100) / 100;
        const approved = approvedAmount !== undefined ? Math.round(Number(approvedAmount) * 100) / 100 : claimed;
        if (!Number.isFinite(approved) || approved <= 0) throw new BadRequestException("Approved amount must be greater than zero");
        if (approved > claimed) throw new BadRequestException("Approved amount cannot exceed claimed amount");
        remaining = Math.round((claimed - approved) * 100) / 100;
        if (remaining > 0 && !cleanReason) throw new BadRequestException("Enter a description/reason for the remaining deducted amount");
        nextAmount = approved;
        const extraPatch = {
          claimedAmount: claimed,
          approvedAmount: approved,
          remainingAmount: remaining,
          ...(cleanReason ? { approvalReason: cleanReason } : {}),
        };
        if (remaining > 0) logReason = `Approved ₹${approved} of ₹${claimed} (₹${remaining} remaining) · ${cleanReason}`;
        await db.exec(
          `UPDATE leads.expenses SET status = 'approved', amount = $2, rejection_reason = NULL, _extra = coalesce(_extra, '{}'::jsonb) || $3::jsonb WHERE id = $1`,
          [id, approved, JSON.stringify(extraPatch)],
        );
      } else {
        await db.exec(`UPDATE leads.expenses SET status = $2, rejection_reason = $3 WHERE id = $1`, [id, action, cleanReason]);
      }

      await db.exec(`INSERT INTO leads.expense_approvals (company_id, expense_id, action, actor_id, reason) VALUES ($1, $2, $3, $4, $5)`, [actor.companyId, id, action, actor.id, logReason]);
      await this.audit.log(
        actor,
        `expense.${action}`,
        "expense",
        id,
        { status: x.status, amount: Number(x.amount) },
        { status: action, amount: nextAmount, ...(remaining > 0 ? { remainingAmount: remaining } : {}) },
        logReason,
        db,
      );
      return db.one(
        `SELECT *, coalesce((_extra->>'claimedAmount')::double precision, amount) AS claimed_amount,
          coalesce((_extra->>'remainingAmount')::double precision, 0) AS remaining_amount,
          _extra->>'approvalReason' AS approval_reason
        FROM leads.expenses WHERE id = $1`,
        [id],
      );
    });
    // After the commit: tell the employee (in-app + push).
    if (action !== "reimbursed" && decided) {
      const x = decided as { employeeId: string; category: string; amount: number; claimedAmount: number; remainingAmount: number };
      const amount = action === "approved" && x.remainingAmount > 0 ? `₹${x.amount} of ₹${x.claimedAmount} approved` : `₹${x.claimedAmount}`;
      const note = reason?.trim();
      await this.notifications.notify({
        companyId: actor.companyId,
        userId: await this.userOf(actor.companyId, x.employeeId),
        event: action === "approved" ? "expense_approved" : "expense_rejected",
        title: action === "approved" ? "Expense approved" : "Expense rejected",
        body: [x.category, amount, note ? `Note: ${note}` : null].filter(Boolean).join(" · "),
        entity: "expense",
        entityId: id,
      });
    }
    return decided;
  }

  approveExpense(actor: Principal, id: string, dto: ApproveExpenseDto = {}) {
    return this.decideExpense(actor, id, "approved", dto.reason ?? null, undefined, dto.approvedAmount);
  }

  rejectExpense(actor: Principal, id: string, reason: string) {
    return this.decideExpense(actor, id, "rejected", reason);
  }

  /** Reimbursement is paid outside the system; this records that it was. */
  reimburseExpense(actor: Principal, id: string, reference?: string) {
    return this.decideExpense(actor, id, "reimbursed", null, reference);
  }

  // ------------------------------------------------------------------ leaves
  listLeaves(actor: Principal, query: LeaveQueryDto) {
    const where = new Where().eq("l.company_id = ?", actor.companyId).eq("l.status = ?", query.status).eq("l.to_date >= ?", query.from).eq("l.from_date <= ?", query.to);
    this.visibility(actor, where, query.employeeId);
    where.search(["e.name", "l.reason"], query.search);
    return paginate(this.sql, {
      select: `l.id, l.employee_id, e.name AS employee_name, l.from_date, l.to_date, l.leave_type, l.reason, l.status, l.approver_id, l.decided_at, l.decision_note, l.created_at,
        (SELECT n.body FROM leads.notifications n WHERE n.company_id = l.company_id AND n.event = 'leave_message' AND n.data->>'entityId' = l.id ORDER BY n.created_at DESC LIMIT 1) AS last_message`,
      from: "leads.leaves l JOIN leads.employees e ON e.id = l.employee_id LEFT JOIN leads.roles r ON r.id = e.role_id",
      where,
      sorts: { fromDate: "l.from_date", createdAt: "l.created_at", status: "l.status" },
      query,
      tiebreak: "l.id",
    });
  }

  async createLeave(actor: Principal, dto: CreateLeaveDto) {
    const employeeId = this.needEmployee(actor);
    if (dto.toDate < dto.fromDate) throw new BadRequestException("The end date is before the start date");
    if (dto.fromDate < todayIst() && dto.leaveType !== "sick") throw new BadRequestException("Leave cannot start in the past (sick leave can be applied late)");
    const leave = await guarded(() =>
      this.sql.tx(async (db) => {
        const clash = await db.one(`SELECT 1 FROM leads.leaves WHERE employee_id = $1 AND status IN ('pending','approved') AND from_date <= $3 AND to_date >= $2`, [employeeId, dto.fromDate, dto.toDate]);
        if (clash) throw new ConflictException("You already have leave that overlaps these dates");
        const row = await db.one<{ id: string }>(`INSERT INTO leads.leaves (id, company_id, employee_id, from_date, to_date, leave_type, reason) VALUES (${NEW_ID}, $1, $2, $3, $4, $5, $6) RETURNING id`, [actor.companyId, employeeId, dto.fromDate, dto.toDate, dto.leaveType, dto.reason ?? null]);
        await this.audit.log(actor, "leave.applied", "leave", row!.id, null, dto, null, db);
        return db.one<{ id: string }>(`SELECT * FROM leads.leaves WHERE id = $1`, [row!.id]);
      }),
    );
    const dates = dto.fromDate === dto.toDate ? dto.fromDate : `${dto.fromDate} to ${dto.toDate}`;
    await this.notifyApprovers(actor, "leaves.approve", { event: "leave_requested", title: `Leave request: ${actor.name}`, body: [`${dto.leaveType.replace(/_/g, " ")} ${dates}`, dto.reason?.slice(0, 80)].filter(Boolean).join(" · "), entity: "leave", entityId: leave!.id });
    return leave;
  }

  private async decideLeave(actor: Principal, id: string, status: "approved" | "rejected", note: string | null) {
    const decided = await this.sql.tx(async (db) => {
      const l = await db.one<any>(`SELECT * FROM leads.leaves WHERE id = $1 AND company_id = $2 FOR UPDATE`, [id, actor.companyId]);
      if (!l) throw new NotFoundException("Leave not found");
      await this.assertCanDecide(db, actor, l.employeeId, "leave");
      if (l.status !== "pending") throw new ConflictException(`A ${l.status} leave cannot be ${status}`);
      await db.exec(`UPDATE leads.leaves SET status = $2, approver_id = $3, decided_at = now(), decision_note = $4 WHERE id = $1`, [id, status, actor.id, note]);
      await this.audit.log(actor, `leave.${status}`, "leave", id, { status: l.status }, { status }, note, db);
      return db.one(`SELECT * FROM leads.leaves WHERE id = $1`, [id]);
    });
    // After the commit: tell the employee (in-app + push).
    const leave = decided as { employeeId?: string; fromDate?: string; toDate?: string; leaveType?: string } | null;
    const userId = leave?.employeeId ? await this.userOf(actor.companyId, leave.employeeId) : null;
    if (userId) {
      const range = leave?.fromDate === leave?.toDate ? leave?.fromDate : `${leave?.fromDate} to ${leave?.toDate}`;
      await this.notifications.notify({
        companyId: actor.companyId,
        userId,
        event: status === "approved" ? "leave_approved" : "leave_rejected",
        title: status === "approved" ? "Leave approved" : "Leave rejected",
        body: [`${(leave?.leaveType ?? "Leave").replace(/_/g, " ")} ${range ?? ""}`.trim(), note ? `Note: ${note}` : null].filter(Boolean).join(" · "),
        entity: "leave",
        entityId: id,
      });
    }
    return decided;
  }

  approveLeave(actor: Principal, id: string, note: string | null) {
    return this.decideLeave(actor, id, "approved", note);
  }

  rejectLeave(actor: Principal, id: string, note: string) {
    return this.decideLeave(actor, id, "rejected", note);
  }

  /** Lists messages sent to the employee about one leave request. */
  async listLeaveMessages(actor: Principal, id: string) {
    const l = await this.sql.one<{ id: string; employeeId: string; userId: string }>(
      `SELECT l.id, l.employee_id, e.user_id FROM leads.leaves l JOIN leads.employees e ON e.id = l.employee_id WHERE l.id = $1 AND l.company_id = $2`,
      [id, actor.companyId],
    );
    if (!l) throw new NotFoundException("Leave not found");
    if (!seesEveryone(actor) && l.employeeId !== actor.employeeId) {
      const owner = await this.sql.one<{ managerId: string | null }>(`SELECT manager_id FROM leads.employees WHERE id = $1`, [l.employeeId]);
      if (!can(actor, "leaves.approve") || !actor.employeeId || owner?.managerId !== actor.employeeId) throw new NotFoundException("Leave not found");
    }
    return this.sql.all(
      `SELECT n.id, n.title, n.body AS message, n.is_read, n.created_at FROM leads.notifications n
        WHERE n.company_id = $1 AND n.event = 'leave_message' AND n.data->>'entityId' = $2
        ORDER BY n.created_at ASC`,
      [actor.companyId, id],
    );
  }

  /** Sends an in-app + push notification to the employee asking for documents, guarantee, or clarification before approval. */
  async messageLeave(actor: Principal, id: string, message: string) {
    const l = await this.sql.one<{ id: string; employeeId: string; userId: string; employeeName: string; fromDate: string; toDate: string; leaveType: string }>(
      `SELECT l.id, l.employee_id, e.user_id, e.name AS employee_name, l.from_date, l.to_date, l.leave_type
         FROM leads.leaves l JOIN leads.employees e ON e.id = l.employee_id
        WHERE l.id = $1 AND l.company_id = $2`,
      [id, actor.companyId],
    );
    if (!l) throw new NotFoundException("Leave not found");
    await this.assertCanDecide(this.sql, actor, l.employeeId, "leave");
    await this.notifications.notify({
      companyId: actor.companyId,
      event: "leave_message",
      userId: l.userId,
      title: `Leave message · ${actor.name}`,
      body: message,
      entity: "leave",
      entityId: id,
    });
    await this.audit.log(actor, "leave.messaged", "leave", id, null, { message, employeeId: l.employeeId, userId: l.userId }, message);
    return { sent: true, message, byName: actor.name, sentAt: new Date().toISOString() };
  }
}
