import { BadRequestException, Body, Delete, Get, HttpCode, NotFoundException, Param, Patch, Post, Put } from "@nestjs/common";
import { Transform } from "class-transformer";
import { ArrayMaxSize, ArrayMinSize, ArrayUnique, IsArray, IsNotEmpty, IsOptional, IsString, MaxLength, ValidateIf } from "class-validator";
import { ok } from "../../../common/eco/http";
import { AuditService } from "../../audit/application/audit.service";
import { SqlService } from "../../../database/sql/sql.service";
import { IsEntityId } from "../../../common/decorators/is-entity-id.decorator";
import { RoleHierarchyService } from "../application/role-hierarchy.service";
import { PERMISSIONS } from "../domain/rbac.constants";
import type { Principal } from "../domain/principal";
import { Actor, Permissions, RequireRoles } from "./decorators";
import { EcoController } from "./eco-controller.decorator";

const trim = ({ value }: { value: unknown }) => (typeof value === "string" ? value.trim() : value);

class SetPermissionsDto {
  @IsArray() @ArrayUnique() @ArrayMaxSize(100) @IsString({ each: true }) permissions!: string[];
}

class RoleIdParam {
  @IsEntityId() id!: string;
}

class CreateRoleDto {
  @Transform(trim) @IsString() @IsNotEmpty() @MaxLength(60) name!: string;
  @IsOptional() @Transform(trim) @IsString() @MaxLength(300) description?: string;
  /** The role it reports to; null or left out = a top-level role. */
  @IsOptional() @IsEntityId() parentRoleId?: string | null;
  /** Start with the permissions of this role (ignored when `permissions` is given). */
  @IsOptional() @IsEntityId() copyFromRoleId?: string;
  @IsOptional() @IsArray() @ArrayUnique() @ArrayMaxSize(100) @IsString({ each: true }) permissions?: string[];
}

class UpdateRoleDto {
  @IsOptional() @Transform(trim) @IsString() @IsNotEmpty() @MaxLength(60) name?: string;
  @IsOptional() @Transform(trim) @IsString() @MaxLength(300) description?: string;
  /** Move the role under another one; null makes it top-level. */
  @ValidateIf((_, v) => v !== null && v !== undefined) @IsEntityId() parentRoleId?: string | null;
}

class AssignMembersDto {
  @IsArray() @ArrayMinSize(1) @ArrayMaxSize(500) @ArrayUnique() @IsEntityId({ each: true }) employeeIds!: string[];
}

class ReportingLineDto {
  @IsEntityId() employeeId!: string;
  /** Who they report to; null = nobody. */
  @ValidateIf((_, v) => v !== null) @IsEntityId() managerId!: string | null;
}

@EcoController("roles", "Eco Sor - Roles")
export class RolesAdminController {
  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
    private readonly hierarchy: RoleHierarchyService,
  ) {}

  @Get()
  @Permissions("roles.manage", "users.manage", "employees.manage")
  async list(@Actor() actor: Principal) {
    const roles = await this.sql.all(
      `SELECT r.id, r.code, r.name, r.description, r.is_active, r.is_system, r.parent_role_id,
              coalesce(array_agg(p.code ORDER BY p.code) FILTER (WHERE p.code IS NOT NULL), '{}') AS permissions
         FROM leads.roles r LEFT JOIN leads.role_permissions rp ON rp.role_id = r.id LEFT JOIN leads.permissions p ON p.id = rp.permission_id
        WHERE r.company_id = $1 GROUP BY r.id ORDER BY r.name`,
      [actor.companyId],
    );
    return ok({ roles, catalogue: PERMISSIONS });
  }

  /** The Roles & hierarchy page: the role tree, headcounts, and every employee with their role and manager. */
  @Get("hierarchy")
  @RequireRoles("admin")
  @Permissions("roles.manage")
  async overview(@Actor() actor: Principal) {
    return ok(await this.hierarchy.overview(actor));
  }

  /** A new custom role, placed under a parent role. */
  @Post()
  @RequireRoles("admin")
  @Permissions("roles.manage")
  async create(@Actor() actor: Principal, @Body() dto: CreateRoleDto) {
    return ok(await this.hierarchy.create(actor, dto));
  }

  /** Sets who reports to whom (the manager's role must be above the employee's). */
  @Post("reporting-line")
  @HttpCode(200)
  @RequireRoles("admin")
  @Permissions("roles.manage")
  async reportingLine(@Actor() actor: Principal, @Body() dto: ReportingLineDto) {
    return ok(await this.hierarchy.setManager(actor, dto.employeeId, dto.managerId));
  }

  @Patch(":id")
  @RequireRoles("admin")
  @Permissions("roles.manage")
  async update(@Actor() actor: Principal, @Param() { id }: RoleIdParam, @Body() dto: UpdateRoleDto) {
    return ok(await this.hierarchy.update(actor, id, dto));
  }

  @Delete(":id")
  @RequireRoles("admin")
  @Permissions("roles.manage")
  async remove(@Actor() actor: Principal, @Param() { id }: RoleIdParam) {
    return ok(await this.hierarchy.remove(actor, id));
  }

  /** Gives the role to these employees. */
  @Post(":id/members")
  @HttpCode(200)
  @RequireRoles("admin")
  @Permissions("roles.manage")
  async assign(@Actor() actor: Principal, @Param() { id }: RoleIdParam, @Body() dto: AssignMembersDto) {
    return ok(await this.hierarchy.assign(actor, id, dto.employeeIds));
  }

  /** Replaces a role's permissions. The admin role always keeps everything. */
  @Put(":id/permissions")
  @RequireRoles("admin")
  @Permissions("roles.manage")
  @HttpCode(200)
  async setPermissions(@Actor() actor: Principal, @Param() { id }: RoleIdParam, @Body() dto: SetPermissionsDto) {
    const unknown = dto.permissions.filter((p) => !(p in PERMISSIONS));
    if (unknown.length) throw new BadRequestException(`Unknown permission: ${unknown[0]}`);
    const role = await this.sql.one<{ code: string }>(`SELECT code FROM leads.roles WHERE id = $1 AND company_id = $2`, [id, actor.companyId]);
    if (!role) throw new NotFoundException("Role not found");
    if (role.code === "admin") throw new BadRequestException("The admin role always has every permission.");
    await this.sql.tx(async (db) => {
      const before = await db.all<{ code: string }>(`SELECT p.code FROM leads.role_permissions rp JOIN leads.permissions p ON p.id = rp.permission_id WHERE rp.role_id = $1 ORDER BY p.code`, [id]);
      await db.exec(`DELETE FROM leads.role_permissions WHERE role_id = $1`, [id]);
      await db.exec(
        `INSERT INTO leads.role_permissions (company_id, role_id, permission_id) SELECT $1, $2, p.id FROM leads.permissions p WHERE p.code = ANY($3::text[])`,
        [actor.companyId, id, dto.permissions],
      );
      await this.audit.log(actor, "role.permissions_changed", "role", id, { permissions: before.map((b) => b.code) }, { permissions: [...dto.permissions].sort() }, null, db);
    });
    return ok({ roleId: id, permissions: [...dto.permissions].sort() });
  }
}
