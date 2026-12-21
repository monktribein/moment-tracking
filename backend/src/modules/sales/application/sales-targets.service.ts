import { BadRequestException, Injectable } from "@nestjs/common";
import { todayIst } from "../../../common/eco/http";
import { SqlService } from "../../../database/sql/sql.service";
import { AuditService } from "../../audit/application/audit.service";
import { can, type Principal } from "../../rbac/domain/principal";
import type { TargetQueryDto, UpsertTargetDto } from "../presentation/sales.dto";

export interface EmployeeTargetEntry {
  targetUnits: number;
  targetAmount: number;
  targetVisits: number;
  targetLeads: number;
  /** Set on the Weekly performance page only. */
  targetCalls?: number;
  targetJobs?: number;
  targetAttendance?: number;
  notes?: string | null;
  updatedBy?: string;
  updatedAt?: string;
}

export const TARGET_SETTING_PREFIX = "sales.targets.";
export const targetSettingKey = (month: string): string => `${TARGET_SETTING_PREFIX}${month.replace("-", "_")}`;
const pct = (actual: number, target: number): number => (target > 0 ? Math.round((actual / target) * 100) : actual > 0 ? 100 : 0);

/** Monthly sales & order targets vs actuals for sales team members and managers. */
@Injectable()
export class SalesTargetsService {
  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
  ) {}

  async overview(actor: Principal, query: TargetQueryDto) {
    const month = query.month ?? todayIst().slice(0, 7);
    const manage = can(actor, "targets.manage");
    const filterEmp = manage ? query.employeeId ?? null : actor.employeeId ?? "none";

    const [staff, setting, orderAgg, visitAgg, leadAgg, orders] = await Promise.all([
      this.sql.all<{ id: string; userId: string | null; name: string; employeeCode: string; role: string }>(
        `SELECT e.id, e.user_id, e.name, e.employee_code, r.code AS role
           FROM leads.employees e
           JOIN leads.roles r ON r.id = e.role_id
          WHERE e.company_id = $1 AND e.is_active AND r.code IN ('sales_manager', 'tele_sales', 'field_sales')
            AND ($2::text IS NULL OR e.id = $2)
          ORDER BY e.name ASC`,
        [actor.companyId, filterEmp],
      ),
      this.sql.one<{ value: Record<string, EmployeeTargetEntry> | null }>(
        `SELECT value FROM leads.system_settings WHERE company_id = $1 AND key = $2`,
        [actor.companyId, targetSettingKey(month)],
      ),
      this.sql.all<{ ownerId: string; ordersCount: number; actualUnits: number; actualAmount: number }>(
        `SELECT coalesce(d.assigned_executive_id, ce.id) AS owner_id,
                count(DISTINCT pr.id)::int AS orders_count,
                coalesce(sum(items.units), 0)::int AS actual_units,
                coalesce(sum(pay.amount), 0)::float AS actual_amount
           FROM leads.purchase_requests pr
           JOIN leads.distributors d ON d.id = pr.distributor_id
           LEFT JOIN leads.employees ce ON ce.user_id = pr.creator_user_id AND ce.company_id = pr.company_id
           LEFT JOIN (SELECT request_id, sum(quantity)::int AS units FROM leads.purchase_request_items GROUP BY request_id) items ON items.request_id = pr.id
           LEFT JOIN leads.purchase_payments pay ON pay.request_id = pr.id AND pay.is_active AND pay.status <> 'rejected'
          WHERE pr.company_id = $1
            AND to_char(pr.created_at AT TIME ZONE 'Asia/Kolkata', 'YYYY-MM') = $2
            AND pr.status NOT IN ('cancelled', 'rejected')
          GROUP BY 1`,
        [actor.companyId, month],
      ),
      this.sql.all<{ employeeId: string; actualVisits: number }>(
        `SELECT employee_id, count(*)::int AS actual_visits
           FROM leads.sales_visits
          WHERE company_id = $1 AND substr(visit_date, 1, 7) = $2 AND status IN ('checked_in', 'report_submitted', 'completed')
          GROUP BY employee_id`,
        [actor.companyId, month],
      ),
      this.sql.all<{ ownerId: string; actualLeads: number }>(
        `SELECT coalesce(l.assigned_agent_id, cap.id) AS owner_id, count(*)::int AS actual_leads
           FROM leads.leads l
           LEFT JOIN leads.employees cap ON cap.user_id = l.captured_by AND cap.company_id = l.company_id
          WHERE l.company_id = $1 AND to_char(l.created_at AT TIME ZONE 'Asia/Kolkata', 'YYYY-MM') = $2
          GROUP BY 1`,
        [actor.companyId, month],
      ),
      this.sql.all<any>(
        `SELECT pr.id, pr.request_no, pr.created_at, pr.status, pr.payment_status, pr.source,
                d.firm_name AS distributor_name, d.distributor_code,
                coalesce(ex.name, ce.name, '—') AS owner_name,
                coalesce(items.units, 0)::int AS units,
                coalesce(pay.amount, 0)::float AS amount
           FROM leads.purchase_requests pr
           JOIN leads.distributors d ON d.id = pr.distributor_id
           LEFT JOIN leads.employees ex ON ex.id = d.assigned_executive_id
           LEFT JOIN leads.employees ce ON ce.user_id = pr.creator_user_id AND ce.company_id = pr.company_id
           LEFT JOIN (SELECT request_id, sum(quantity)::int AS units FROM leads.purchase_request_items GROUP BY request_id) items ON items.request_id = pr.id
           LEFT JOIN leads.purchase_payments pay ON pay.request_id = pr.id AND pay.is_active
          WHERE pr.company_id = $1
            AND to_char(pr.created_at AT TIME ZONE 'Asia/Kolkata', 'YYYY-MM') = $2
            AND ($3::text IS NULL OR coalesce(d.assigned_executive_id, ce.id) = $3)
          ORDER BY pr.created_at DESC
          LIMIT 50`,
        [actor.companyId, month, filterEmp],
      ),
    ]);

    const targets = setting?.value ?? {};
    const orderByEmp = new Map(orderAgg.filter((r) => r.ownerId).map((r) => [r.ownerId, r]));
    const visitByEmp = new Map(visitAgg.map((r) => [r.employeeId, r.actualVisits]));
    const leadByEmp = new Map(leadAgg.filter((r) => r.ownerId).map((r) => [r.ownerId, r.actualLeads]));

    const rows = staff.map((e) => {
      const t = targets[e.id] ?? { targetUnits: 0, targetAmount: 0, targetVisits: 0, targetLeads: 0, notes: null };
      const o = orderByEmp.get(e.id);
      const actualUnits = o?.actualUnits ?? 0;
      const actualAmount = o?.actualAmount ?? 0;
      const ordersCount = o?.ordersCount ?? 0;
      const actualVisits = visitByEmp.get(e.id) ?? 0;
      const actualLeads = leadByEmp.get(e.id) ?? 0;
      return {
        employeeId: e.id,
        employeeName: e.name,
        employeeCode: e.employeeCode,
        role: e.role,
        targetUnits: Number(t.targetUnits) || 0,
        actualUnits,
        targetAmount: Number(t.targetAmount) || 0,
        actualAmount,
        targetVisits: Number(t.targetVisits) || 0,
        actualVisits,
        targetLeads: Number(t.targetLeads) || 0,
        actualLeads,
        ordersCount,
        unitPct: pct(actualUnits, Number(t.targetUnits) || 0),
        amountPct: pct(actualAmount, Number(t.targetAmount) || 0),
        notes: t.notes ?? null,
        updatedAt: t.updatedAt ?? null,
      };
    });

    const totalTargetUnits = rows.reduce((s, r) => s + r.targetUnits, 0);
    const totalActualUnits = rows.reduce((s, r) => s + r.actualUnits, 0);
    const totalTargetAmount = rows.reduce((s, r) => s + r.targetAmount, 0);
    const totalActualAmount = rows.reduce((s, r) => s + r.actualAmount, 0);
    const totalTargetVisits = rows.reduce((s, r) => s + r.targetVisits, 0);
    const totalActualVisits = rows.reduce((s, r) => s + r.actualVisits, 0);
    const totalTargetLeads = rows.reduce((s, r) => s + r.targetLeads, 0);
    const totalActualLeads = rows.reduce((s, r) => s + r.actualLeads, 0);

    return {
      month,
      summary: {
        totalTargetUnits,
        totalActualUnits,
        totalTargetAmount,
        totalActualAmount,
        totalTargetVisits,
        totalActualVisits,
        totalTargetLeads,
        totalActualLeads,
        totalOrders: orders.filter((o) => !["cancelled", "rejected"].includes(o.status)).length,
        verifiedOrders: orders.filter((o) => o.paymentStatus === "verified").length,
        unitPct: pct(totalActualUnits, totalTargetUnits),
        amountPct: pct(totalActualAmount, totalTargetAmount),
        visitPct: pct(totalActualVisits, totalTargetVisits),
      },
      rows,
      orders,
    };
  }

  async upsert(actor: Principal, dto: UpsertTargetDto) {
    const emp = await this.sql.one<{ id: string; name: string; role: string }>(
      `SELECT e.id, e.name, r.code AS role
         FROM leads.employees e
         JOIN leads.roles r ON r.id = e.role_id
        WHERE e.id = $1 AND e.company_id = $2 AND e.is_active`,
      [dto.employeeId, actor.companyId],
    );
    if (!emp) throw new BadRequestException("Employee not found or inactive");
    if (!["sales_manager", "tele_sales", "field_sales"].includes(emp.role)) {
      throw new BadRequestException("Targets can only be set for sales team members");
    }
    return this.saveEntry(actor, dto.month, emp, {
      targetUnits: dto.targetUnits,
      targetAmount: dto.targetAmount,
      targetVisits: dto.targetVisits,
      targetLeads: dto.targetLeads,
      notes: dto.notes?.trim() || null,
    });
  }

  /** Stores one person's monthly target; fields left out of `patch` keep their saved value. */
  async saveEntry(actor: Principal, month: string, person: { id: string; name: string }, patch: Partial<EmployeeTargetEntry>) {
    const key = targetSettingKey(month);
    return this.sql.tx(async (db) => {
      const existing = await db.one<{ value: Record<string, EmployeeTargetEntry> | null }>(
        `SELECT value FROM leads.system_settings WHERE company_id = $1 AND key = $2 FOR UPDATE`,
        [actor.companyId, key],
      );
      const before = existing?.value?.[person.id] ?? null;
      // A new month starts from the person's last target, so saving one page's fields does not drop the other's.
      const last = before
        ? null
        : await db.one<{ entry: EmployeeTargetEntry }>(
            `SELECT value -> $3 AS entry FROM leads.system_settings
              WHERE company_id = $1 AND starts_with(key, $4) AND key < $2 AND value -> $3 IS NOT NULL ORDER BY key DESC LIMIT 1`,
            [actor.companyId, key, person.id, TARGET_SETTING_PREFIX],
          );
      const nextEntry: EmployeeTargetEntry = {
        targetUnits: 0,
        targetAmount: 0,
        targetVisits: 0,
        targetLeads: 0,
        ...(before ?? { ...last?.entry, notes: null }),
        ...patch,
        updatedBy: actor.name,
        updatedAt: new Date().toISOString(),
      };
      const merged = { ...(existing?.value ?? {}), [person.id]: nextEntry };

      await db.exec(
        `INSERT INTO leads.system_settings (company_id, key, value, description, updated_by)
         VALUES ($1, $2, $3::jsonb, $4, $5)
         ON CONFLICT (company_id, key)
         DO UPDATE SET value = $3::jsonb, updated_by = $5, updated_at = now()`,
        [actor.companyId, key, JSON.stringify(merged), `Monthly sales targets for ${month}`, actor.id],
      );
      await this.audit.log(actor, "target.saved", "sales_target", `${month}:${person.id}`, before, nextEntry, patch.notes ?? null, db);
      return { month, employeeId: person.id, employeeName: person.name, ...nextEntry };
    });
  }
}
