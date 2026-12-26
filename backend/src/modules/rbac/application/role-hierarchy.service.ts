import { BadRequestException, Injectable, NotFoundException } from "@nestjs/common";
import { guarded } from "../../../common/eco/http";
import { type Db, SqlService } from "../../../database/sql/sql.service";
import { AuditService } from "../../audit/application/audit.service";
import { CUSTOM_ROLE_BASE_GRANTS, NON_STAFF_ROLES, PERMISSIONS, RESERVED_ROLE_CODES } from "../domain/rbac.constants";
import type { Principal } from "../domain/principal";
import { RbacService } from "./rbac.service";

interface RoleNode {
  id: string;
  code: string;
  name: string;
  parentRoleId: string | null;
  isSystem: boolean;
  isActive: boolean;
}

/** The longest chain of roles or managers walked before giving up (guards against bad data). */
const MAX_DEPTH = 50;

/**
 * The company's chain of command, managed by the Super Admin: roles (built-in and custom) arranged in
 * a tree (each role reports to a parent role), who holds each role, and who reports to whom. A
 * manager must hold a role above their report's role, so the people follow the role tree.
 */
@Injectable()
export class RoleHierarchyService {
  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
    private readonly rbac: RbacService,
  ) {}

  private roles(db: Db, companyId: string): Promise<RoleNode[]> {
    return db.all<RoleNode>(`SELECT id, code, name, parent_role_id, is_system, is_active FROM leads.roles WHERE company_id = $1`, [companyId]);
  }

  private async role(db: Db, companyId: string, id: string): Promise<RoleNode> {
    const role = await db.one<RoleNode>(`SELECT id, code, name, parent_role_id, is_system, is_active FROM leads.roles WHERE id = $1 AND company_id = $2`, [id, companyId]);
    if (!role) throw new NotFoundException("Role not found");
    return role;
  }

  /** Every role above `roleId` (its parent, the parent's parent ... up to the top). */
  private ancestors(all: RoleNode[], roleId: string | null): Set<string> {
    const byId = new Map(all.map((r) => [r.id, r]));
    const out = new Set<string>();
    let cursor = roleId ? (byId.get(roleId)?.parentRoleId ?? null) : null;
    for (let i = 0; cursor && i < MAX_DEPTH && !out.has(cursor); i++) {
      out.add(cursor);
      cursor = byId.get(cursor)?.parentRoleId ?? null;
    }
    return out;
  }

  /** A role that may be a parent: same company, active, and staff (not the distributor or customer login). */
  private assertParent(parent: RoleNode) {
    if (NON_STAFF_ROLES.includes(parent.code)) throw new BadRequestException(`${parent.name} logins are outside the hierarchy and cannot have roles under them`);
    if (!parent.isActive) throw new BadRequestException(`${parent.name} is disabled`);
  }

  /** Roles with their parent, permissions and headcount, plus every employee with their role and manager. */
  async overview(actor: Principal) {
    await this.rbac.ensureCompanyRoles(actor.companyId);
    const [roles, employees] = await Promise.all([
      this.sql.all(
        `SELECT r.id, r.code, r.name, r.description, r.is_system, r.is_active, r.parent_role_id,
                coalesce(array_agg(p.code ORDER BY p.code) FILTER (WHERE p.code IS NOT NULL), '{}') AS permissions,
                (SELECT count(*)::int FROM leads.employees e WHERE e.role_id = r.id AND e.is_active) AS member_count
           FROM leads.roles r
           LEFT JOIN leads.role_permissions rp ON rp.role_id = r.id
           LEFT JOIN leads.permissions p ON p.id = rp.permission_id
          WHERE r.company_id = $1
          GROUP BY r.id ORDER BY r.name`,
        [actor.companyId],
      ),
      this.sql.all(
        `SELECT e.id, e.name, e.employee_code, e.mobile, e.designation, e.department, e.role_id, e.manager_id, e.is_active
           FROM leads.employees e WHERE e.company_id = $1 ORDER BY e.name`,
        [actor.companyId],
      ),
    ]);
    return {
      roles: roles.map((r) => ({ ...r, staff: !NON_STAFF_ROLES.includes(String(r.code)) })),
      employees,
      catalogue: PERMISSIONS,
    };
  }

  /** A free code from the role's name: "Team Lead" -> team_lead (team_lead_2 when taken or reserved). */
  private async codeFor(db: Db, companyId: string, name: string): Promise<string> {
    let base = name
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, "_")
      .replace(/^_+|_+$/g, "")
      .slice(0, 40);
    if (!/^[a-z]/.test(base)) base = `role_${base}`.replace(/_+$/, "");
    const taken = new Set((await db.all<{ code: string }>(`SELECT code FROM leads.roles WHERE company_id = $1`, [companyId])).map((r) => r.code));
    const free = (c: string) => !taken.has(c) && !RESERVED_ROLE_CODES.includes(c);
    if (free(base)) return base;
    for (let n = 2; n < 1000; n++) if (free(`${base}_${n}`)) return `${base}_${n}`;
    throw new BadRequestException("Choose a different role name");
  }

  async create(actor: Principal, dto: { name: string; description?: string; parentRoleId?: string | null; copyFromRoleId?: string; permissions?: string[] }) {
    await this.rbac.ensureCompanyRoles(actor.companyId);
    const unknown = (dto.permissions ?? []).filter((p) => !(p in PERMISSIONS));
    if (unknown.length) throw new BadRequestException(`Unknown permission: ${unknown[0]}`);
    return guarded(
      () =>
        this.sql.tx(async (db) => {
          const dup = await db.one(`SELECT 1 FROM leads.roles WHERE company_id = $1 AND lower(name) = lower($2)`, [actor.companyId, dto.name]);
          if (dup) throw new BadRequestException(`A role named "${dto.name}" already exists`);
          if (dto.parentRoleId) this.assertParent(await this.role(db, actor.companyId, dto.parentRoleId));
          let grants = dto.permissions;
          if (!grants && dto.copyFromRoleId) {
            const source = await this.role(db, actor.companyId, dto.copyFromRoleId);
            grants = await this.rbac.permissionsOf(source.id);
          }
          grants ??= CUSTOM_ROLE_BASE_GRANTS;
          const code = await this.codeFor(db, actor.companyId, dto.name);
          const row = await db.one<{ id: string }>(
            `INSERT INTO leads.roles (company_id, code, name, description, is_system, is_active, parent_role_id) VALUES ($1, $2, $3, $4, false, true, $5) RETURNING id`,
            [actor.companyId, code, dto.name, dto.description ?? "", dto.parentRoleId ?? null],
          );
          await db.exec(
            `INSERT INTO leads.role_permissions (company_id, role_id, permission_id) SELECT $1, $2, p.id FROM leads.permissions p WHERE p.code = ANY($3::text[]) ON CONFLICT (role_id, permission_id) DO NOTHING`,
            [actor.companyId, row!.id, grants],
          );
          const created = { id: row!.id, code, name: dto.name, description: dto.description ?? "", parentRoleId: dto.parentRoleId ?? null, permissions: [...grants].sort() };
          await this.audit.log(actor, "role.created", "role", row!.id, null, created, null, db);
          return created;
        }),
      "A role with that name already exists",
    );
  }

  /** Renames a role, edits its description, or moves it under another role (never under itself or its own sub-roles). */
  async update(actor: Principal, id: string, dto: { name?: string; description?: string; parentRoleId?: string | null }) {
    return this.sql.tx(async (db) => {
      const role = await this.role(db, actor.companyId, id);
      if (dto.parentRoleId !== undefined) {
        if (role.code === "admin" && dto.parentRoleId) throw new BadRequestException("Admin is the top of the hierarchy and reports to nobody");
        if (NON_STAFF_ROLES.includes(role.code) && dto.parentRoleId) throw new BadRequestException(`${role.name} logins are outside the hierarchy`);
        if (dto.parentRoleId) {
          if (dto.parentRoleId === id) throw new BadRequestException("A role cannot report to itself");
          const parent = await this.role(db, actor.companyId, dto.parentRoleId);
          this.assertParent(parent);
          if (this.ancestors(await this.roles(db, actor.companyId), parent.id).has(id) || parent.parentRoleId === id)
            throw new BadRequestException(`${parent.name} is under ${role.name}: that would make the hierarchy circular`);
        }
      }
      if (dto.name && dto.name.toLowerCase() !== role.name.toLowerCase()) {
        const dup = await db.one(`SELECT 1 FROM leads.roles WHERE company_id = $1 AND lower(name) = lower($2) AND id <> $3`, [actor.companyId, dto.name, id]);
        if (dup) throw new BadRequestException(`A role named "${dto.name}" already exists`);
      }
      const before = await db.one(`SELECT name, description, parent_role_id FROM leads.roles WHERE id = $1`, [id]);
      await db.exec(
        `UPDATE leads.roles SET name = coalesce($2, name), description = coalesce($3, description),
                parent_role_id = CASE WHEN $4::boolean THEN $5 ELSE parent_role_id END WHERE id = $1`,
        [id, dto.name ?? null, dto.description ?? null, dto.parentRoleId !== undefined, dto.parentRoleId ?? null],
      );
      const after = await db.one(`SELECT id, code, name, description, parent_role_id FROM leads.roles WHERE id = $1`, [id]);
      await this.audit.log(actor, "role.updated", "role", id, before, after, null, db);
      return after;
    });
  }

  /** Deletes a custom role nobody holds; its sub-roles move up to its parent. */
  async remove(actor: Principal, id: string) {
    return this.sql.tx(async (db) => {
      const role = await this.role(db, actor.companyId, id);
      if (role.isSystem) throw new BadRequestException("Built-in roles cannot be deleted");
      const held = await db.one<{ n: number }>(
        `SELECT (SELECT count(*) FROM leads.employees WHERE role_id = $1)::int + (SELECT count(*) FROM leads.lead_users WHERE role_id = $1)::int AS n`,
        [id],
      );
      if (Number(held?.n) > 0) throw new BadRequestException(`${role.name} is still assigned to ${held!.n} account(s). Move them to another role first.`);
      await db.exec(`UPDATE leads.roles SET parent_role_id = $2 WHERE parent_role_id = $1 AND company_id = $3`, [id, role.parentRoleId, actor.companyId]);
      await db.exec(`DELETE FROM leads.role_permissions WHERE role_id = $1`, [id]);
      await db.exec(`DELETE FROM leads.roles WHERE id = $1`, [id]);
      await this.audit.log(actor, "role.deleted", "role", id, role, null, null, db);
      return { deleted: true, id };
    });
  }

  /** Gives these employees the role. Each one is signed out so their next sign-in carries the new access. */
  async assign(actor: Principal, roleId: string, employeeIds: string[]) {
    return this.sql.tx(async (db) => {
      const role = await this.role(db, actor.companyId, roleId);
      if (NON_STAFF_ROLES.includes(role.code)) throw new BadRequestException(`${role.name} is not a staff role`);
      if (!role.isActive) throw new BadRequestException(`${role.name} is disabled`);
      const rows = await db.all<{ id: string; userId: string; roleId: string | null; name: string }>(
        `SELECT id, user_id, role_id, name FROM leads.employees WHERE company_id = $1 AND id = ANY($2::text[]) FOR UPDATE`,
        [actor.companyId, employeeIds],
      );
      if (rows.length !== new Set(employeeIds).size) throw new BadRequestException("One or more employees were not found");
      const changed = rows.filter((e) => e.roleId !== roleId);
      await db.exec(`UPDATE leads.employees SET role_id = $2 WHERE id = ANY($1::text[])`, [changed.map((e) => e.id), roleId]);
      await db.exec(`UPDATE leads.lead_users SET role = $2, role_id = $3, token_version = token_version + 1 WHERE id = ANY($1::text[])`, [changed.map((e) => e.userId), role.code, roleId]);
      await this.audit.logEach(actor, "employee.role_changed", "employee", changed.map((e) => ({ id: e.id, old: { roleId: e.roleId }, new: { roleId, role: role.code } })), db);
      return { roleId, assigned: changed.length };
    });
  }

  /**
   * Sets who an employee reports to (or nobody). The manager must be an active employee whose role
   * is above the employee's role in the hierarchy, and the reporting line may not loop back.
   */
  async setManager(actor: Principal, employeeId: string, managerId: string | null) {
    return this.sql.tx(async (db) => {
      type Emp = { id: string; name: string; roleId: string | null; managerId: string | null; isActive: boolean };
      const find = (id: string) => db.one<Emp>(`SELECT id, name, role_id, manager_id, is_active FROM leads.employees WHERE id = $1 AND company_id = $2`, [id, actor.companyId]);
      const employee = await find(employeeId);
      if (!employee) throw new NotFoundException("Employee not found");
      if (managerId) {
        if (managerId === employeeId) throw new BadRequestException("An employee cannot report to themselves");
        const manager = await find(managerId);
        if (!manager) throw new BadRequestException("Manager not found in this company");
        if (!manager.isActive) throw new BadRequestException(`${manager.name} is deactivated`);
        const roles = await this.roles(db, actor.companyId);
        const name = (id: string | null) => roles.find((r) => r.id === id)?.name ?? "no role";
        if (!manager.roleId || !this.ancestors(roles, employee.roleId).has(manager.roleId))
          throw new BadRequestException(`${manager.name} (${name(manager.roleId)}) is not above ${employee.name} (${name(employee.roleId)}) in the role hierarchy`);
        // Everyone above the manager: finding the employee there would make the line circular.
        const loop = await db.one(
          `WITH RECURSIVE above AS (
             SELECT manager_id AS id, 1 AS depth FROM leads.employees WHERE id = $1
             UNION ALL
             SELECT e.manager_id, above.depth + 1 FROM leads.employees e JOIN above ON e.id = above.id WHERE above.depth < $3
           ) SELECT 1 FROM above WHERE id = $2 LIMIT 1`,
          [managerId, employeeId, MAX_DEPTH],
        );
        if (loop) throw new BadRequestException("That would make the reporting line circular");
      }
      await db.exec(`UPDATE leads.employees SET manager_id = $2 WHERE id = $1`, [employeeId, managerId]);
      await this.audit.log(actor, "employee.manager_changed", "employee", employeeId, { managerId: employee.managerId }, { managerId }, null, db);
      return { employeeId, managerId };
    });
  }
}
