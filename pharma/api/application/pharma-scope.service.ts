import { BadRequestException, ForbiddenException, Injectable } from "@nestjs/common";
import { type Db, SqlService } from "../../../backend/src/database/sql/sql.service";
import type { Principal } from "../../../backend/src/modules/rbac/domain/principal";
import { type Scope, seesWholeCompany } from "../domain/pharma-rules";

/**
 * The reporting line: an ASM sees their MRs, an RSM their ASMs and those ASMs' MRs, and so on
 * down employees.manager_id. Admin, HR and the NSM see the whole company.
 */
@Injectable()
export class PharmaScopeService {
  constructor(private readonly sql: SqlService) {}

  async scope(actor: Principal, db: Db = this.sql): Promise<Scope> {
    if (seesWholeCompany(actor.role, actor.permissions)) return { all: true };
    if (!actor.employeeId) return { all: false, ids: [] };
    // UNION (not UNION ALL) stops at a repeated row, so a bad manager loop cannot run forever.
    const rows = await db.all<{ id: string }>(
      `WITH RECURSIVE team AS (
         SELECT id FROM leads.employees WHERE id = $1 AND company_id = $2
         UNION
         SELECT e.id FROM leads.employees e JOIN team t ON e.manager_id = t.id WHERE e.company_id = $2
       ) SELECT id FROM team`,
      [actor.employeeId, actor.companyId],
    );
    return { all: false, ids: rows.map((r) => r.id) };
  }

  /** The caller's own employee id, or a 403 (a Super Admin has none and cannot record field work). */
  self(actor: Principal): string {
    if (!actor.employeeId) throw new ForbiddenException("This needs a field employee account. Sign in as the employee to record field work.");
    return actor.employeeId;
  }

  /** An active employee of the company inside the caller's scope, or a 400. */
  async assertEmployee(actor: Principal, scope: Scope, employeeId: string, what = "Employee", db: Db = this.sql): Promise<void> {
    const row = await db.one(`SELECT 1 FROM leads.employees WHERE id = $1 AND company_id = $2 AND is_active`, [employeeId, actor.companyId]);
    if (!row) throw new BadRequestException(`${what} not found or inactive`);
    if (!scope.all && !scope.ids.includes(employeeId)) throw new BadRequestException(`${what} is not in your team`);
  }

  /** An active employee of the company (anyone: a joint-working manager is usually above the caller). */
  async assertCompanyEmployee(actor: Principal, employeeId: string, what = "Employee", db: Db = this.sql): Promise<void> {
    await this.assertCompanyEmployees(actor, [employeeId], what, db);
  }

  async assertCompanyEmployees(actor: Principal, employeeIds: string[], what = "Employee", db: Db = this.sql): Promise<void> {
    const found = await db.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.employees WHERE id = ANY($1::text[]) AND company_id = $2 AND is_active`, [employeeIds, actor.companyId]);
    if (found?.n !== new Set(employeeIds).size) throw new BadRequestException(`${what} not found or inactive`);
  }

  /**
   * Who can join the caller on a call (joint field working): the managers above them up the
   * reporting line, then their own team. Never the caller.
   */
  async jointPartners(actor: Principal, scope: Scope) {
    const above = actor.employeeId
      ? await this.sql.all(
          `WITH RECURSIVE up AS (
             SELECT manager_id AS id, 1 AS depth FROM leads.employees WHERE id = $1 AND company_id = $2 AND manager_id IS NOT NULL
             UNION
             SELECT e.manager_id, up.depth + 1 FROM leads.employees e JOIN up ON e.id = up.id WHERE e.company_id = $2 AND e.manager_id IS NOT NULL AND up.depth < 20
           )
           SELECT e.id, e.name, e.employee_code, e.designation, r.code AS role, true AS is_manager, min(up.depth) AS depth
             FROM up JOIN leads.employees e ON e.id = up.id LEFT JOIN leads.roles r ON r.id = e.role_id
            WHERE e.is_active GROUP BY e.id, r.code ORDER BY min(up.depth)`,
          [actor.employeeId, actor.companyId],
        )
      : [];
    const team = (await this.team(actor, scope)) as { id: string }[];
    const seen = new Set<string>([actor.employeeId ?? ""]);
    return [...above, ...team].filter((e) => !seen.has((e as { id: string }).id) && seen.add((e as { id: string }).id));
  }

  /** The employees the caller may pick in forms and filters: their team, or everyone. */
  team(actor: Principal, scope: Scope) {
    const params: unknown[] = [actor.companyId];
    let filter = "";
    if (!scope.all) {
      params.push(scope.ids);
      filter = "AND e.id = ANY($2::text[])";
    }
    return this.sql.all(
      `SELECT e.id, e.name, e.employee_code, e.designation, r.code AS role, e.manager_id, m.name AS manager_name
         FROM leads.employees e LEFT JOIN leads.roles r ON r.id = e.role_id LEFT JOIN leads.employees m ON m.id = e.manager_id
        WHERE e.company_id = $1 AND e.is_active ${filter}
        ORDER BY e.name`,
      params,
    );
  }
}
