import { BadRequestException, Injectable, NotFoundException } from "@nestjs/common";
import { guarded } from "../../../backend/src/common/eco/http";
import { paginate, Where } from "../../../backend/src/common/eco/pagination";
import { type Db, SqlService } from "../../../backend/src/database/sql/sql.service";
import { AuditService } from "../../../backend/src/modules/audit/application/audit.service";
import type { Principal } from "../../../backend/src/modules/rbac/domain/principal";
import { NEW_ID } from "../../../backend/src/modules/users-employees/application/account.service";
import type { MasterQueryDto } from "../presentation/pharma.dto";
import type { Scope } from "../domain/pharma-rules";
import { PharmaScopeService } from "./pharma-scope.service";

/**
 * One master table (doctors, chemists, stockists, products): its columns as the API names
 * them, and who sees which rows.
 */
interface MasterDef {
  table: string;
  entity: string;
  label: string;
  /** API field -> column. */
  columns: Record<string, string>;
  /** Columns searched by ?search=. */
  search: string[];
  sorts: Record<string, string>;
  /** Doctors and chemists: a field employee sees only those assigned to their team (or added by them). */
  teamScoped: boolean;
  /** The row has an assigned_employee_id. */
  assigned: boolean;
  /** Extra SELECT expressions and joins (alias m is the master row). */
  extraSelect?: string;
  extraJoin?: string;
}

const ADDRESS = { address: "address", city: "city", state: "state", pin: "pin", lat: "lat", lng: "lng", assignedEmployeeId: "assigned_employee_id", notes: "notes", isActive: "is_active" };

export const DOCTORS: MasterDef = {
  table: "pharma_doctors",
  entity: "pharma_doctor",
  label: "Doctor",
  columns: { name: "name", qualification: "qualification", specialization: "specialization", clinicName: "clinic_name", registrationNo: "registration_no", mobile: "mobile", email: "email", category: "category", visitsPerMonth: "visits_per_month", preferredTime: "preferred_time", ...ADDRESS },
  search: ["m.name", "m.clinic_name", "m.specialization", "m.mobile", "m.city"],
  sorts: { name: "m.name", createdAt: "m.created_at", city: "m.city", category: "m.category" },
  teamScoped: true,
  assigned: true,
};

export const CHEMISTS: MasterDef = {
  table: "pharma_chemists",
  entity: "pharma_chemist",
  label: "Chemist",
  columns: { firmName: "firm_name", contactPerson: "contact_person", mobile: "mobile", email: "email", drugLicenceNo: "drug_licence_no", gstin: "gstin", category: "category", stockistId: "stockist_id", ...ADDRESS },
  search: ["m.firm_name", "m.contact_person", "m.mobile", "m.city"],
  sorts: { firmName: "m.firm_name", createdAt: "m.created_at", city: "m.city" },
  teamScoped: true,
  assigned: true,
  extraSelect: "s.firm_name AS stockist_name",
  extraJoin: "LEFT JOIN leads.pharma_stockists s ON s.id = m.stockist_id",
};

/** Stockists serve a whole territory, so every field employee sees all of them (to link chemists and record visits). */
export const STOCKISTS: MasterDef = {
  table: "pharma_stockists",
  entity: "pharma_stockist",
  label: "Stockist",
  columns: { firmName: "firm_name", kind: "kind", contactPerson: "contact_person", mobile: "mobile", email: "email", gstin: "gstin", drugLicenceNo: "drug_licence_no", territory: "territory", ...ADDRESS },
  search: ["m.firm_name", "m.contact_person", "m.mobile", "m.city", "m.territory"],
  sorts: { firmName: "m.firm_name", createdAt: "m.created_at", city: "m.city" },
  teamScoped: false,
  assigned: true,
};

export const PRODUCTS: MasterDef = {
  table: "pharma_products",
  entity: "pharma_product",
  label: "Product",
  columns: { productCode: "product_code", name: "name", composition: "composition", strength: "strength", dosageForm: "dosage_form", therapeuticCategory: "therapeutic_category", packSize: "pack_size", mrp: "mrp", ptr: "ptr", description: "description", isActive: "is_active" },
  search: ["m.name", "m.product_code", "m.composition", "m.therapeutic_category"],
  sorts: { name: "m.name", productCode: "m.product_code", createdAt: "m.created_at" },
  teamScoped: false,
  assigned: false,
};

const selectOf = (def: MasterDef): string =>
  [
    "m.id",
    ...Object.values(def.columns).map((c) => `m.${c}`),
    ...(def.assigned ? ["ae.name AS assigned_employee_name"] : []),
    ...(def.extraSelect ? [def.extraSelect] : []),
    "m.created_at",
    "m.updated_at",
  ].join(", ");

const fromOf = (def: MasterDef): string =>
  [`leads.${def.table} m`, def.assigned ? "LEFT JOIN leads.employees ae ON ae.id = m.assigned_employee_id" : "", def.extraJoin ?? ""].filter(Boolean).join(" ");

@Injectable()
export class PharmaMastersService {
  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
    private readonly scopes: PharmaScopeService,
  ) {}

  /** Limits `where` to the rows the caller may see. */
  private visible(def: MasterDef, actor: Principal, scope: Scope, where: Where): void {
    if (!def.teamScoped || scope.all) return;
    where.raw(`(m.assigned_employee_id = ANY(${where.param(scope.ids)}::text[]) OR m.created_by = ${where.param(actor.id)})`);
  }

  async list(def: MasterDef, actor: Principal, query: MasterQueryDto) {
    const scope = await this.scopes.scope(actor);
    const where = new Where().eq("m.company_id = ?", actor.companyId);
    if (query.active !== undefined) where.eq("m.is_active = ?", query.active);
    if (def.assigned) where.eq("m.assigned_employee_id = ?", query.assignedEmployeeId);
    if ("city" in def.columns) where.eq("m.city ILIKE ?", query.city);
    if ("category" in def.columns) where.eq("m.category = ?", query.category);
    if ("specialization" in def.columns) where.eq("m.specialization ILIKE ?", query.specialization);
    if ("stockistId" in def.columns) where.eq("m.stockist_id = ?", query.stockistId);
    where.search(def.search, query.search);
    this.visible(def, actor, scope, where);
    return paginate(this.sql, { select: selectOf(def), from: fromOf(def), where, sorts: def.sorts, query, defaultOrder: "asc", tiebreak: "m.id" });
  }

  async get(def: MasterDef, actor: Principal, id: string, db: Db = this.sql, scope?: Scope) {
    const where = new Where().eq("m.company_id = ?", actor.companyId).eq("m.id = ?", id);
    this.visible(def, actor, scope ?? (await this.scopes.scope(actor, db)), where);
    const row = await db.one(`SELECT ${selectOf(def)} FROM ${fromOf(def)} ${where.sql}`, where.params);
    if (!row) throw new NotFoundException(`${def.label} not found`);
    return row;
  }

  /** Checks the links a row points at (assigned employee, supplying stockist) before it is saved. */
  private async checkLinks(def: MasterDef, actor: Principal, scope: Scope, values: Record<string, unknown>, db: Db): Promise<void> {
    if (def.assigned && typeof values.assignedEmployeeId === "string") await this.scopes.assertEmployee(actor, scope, values.assignedEmployeeId, "Assigned employee", db);
    if (typeof values.stockistId === "string") {
      const s = await db.one(`SELECT 1 FROM leads.pharma_stockists WHERE id = $1 AND company_id = $2`, [values.stockistId, actor.companyId]);
      if (!s) throw new BadRequestException("Stockist not found");
    }
    if ((values.lat === null) !== (values.lng === null) || (values.lat === undefined) !== (values.lng === undefined))
      throw new BadRequestException("Send both latitude and longitude, or neither");
  }

  async create(def: MasterDef, actor: Principal, dto: object) {
    const values: Record<string, unknown> = { ...dto };
    return guarded(
      () =>
        this.sql.tx(async (db) => {
          const scope = await this.scopes.scope(actor, db);
          // A field employee's new doctor or chemist is theirs unless they give it to someone in their team.
          if (def.assigned && def.teamScoped && values.assignedEmployeeId == null && !scope.all && actor.employeeId) values.assignedEmployeeId = actor.employeeId;
          await this.checkLinks(def, actor, scope, values, db);
          const keys = Object.keys(def.columns).filter((k) => values[k] !== undefined);
          const cols = ["company_id", "created_by", ...keys.map((k) => def.columns[k])];
          const params = [actor.companyId, actor.id, ...keys.map((k) => values[k])];
          const row = await db.one<{ id: string }>(
            `INSERT INTO leads.${def.table} (id, ${cols.join(", ")}) VALUES (${NEW_ID}, ${params.map((_, i) => `$${i + 1}`).join(", ")}) RETURNING id`,
            params,
          );
          const created = await this.get(def, actor, row!.id, db, scope);
          await this.audit.log(actor, `${def.entity}.created`, def.entity, row!.id, null, created, null, db);
          return created;
        }),
      `A ${def.label.toLowerCase()} with this code already exists`,
    );
  }

  async update(def: MasterDef, actor: Principal, id: string, dto: object) {
    const values: Record<string, unknown> = { ...dto };
    const keys = Object.keys(def.columns).filter((k) => values[k] !== undefined);
    if (!keys.length) throw new BadRequestException("Nothing to update");
    return guarded(
      () =>
        this.sql.tx(async (db) => {
          const scope = await this.scopes.scope(actor, db);
          const before = await this.get(def, actor, id, db, scope);
          if ("lat" in values || "lng" in values) {
            values.lat = values.lat === undefined ? before.lat : values.lat;
            values.lng = values.lng === undefined ? before.lng : values.lng;
            if (!keys.includes("lat")) keys.push("lat");
            if (!keys.includes("lng")) keys.push("lng");
          }
          await this.checkLinks(def, actor, scope, values, db);
          const sets = keys.map((k, i) => `${def.columns[k]} = $${i + 3}`);
          await db.exec(`UPDATE leads.${def.table} SET ${sets.join(", ")} WHERE id = $1 AND company_id = $2`, [id, actor.companyId, ...keys.map((k) => values[k])]);
          const after = await this.get(def, actor, id, db, scope);
          await this.audit.log(actor, `${def.entity}.updated`, def.entity, id, before, after, null, db);
          return after;
        }),
      `A ${def.label.toLowerCase()} with this code already exists`,
    );
  }
}
