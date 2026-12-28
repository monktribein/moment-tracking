import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException, UnprocessableEntityException } from "@nestjs/common";
import { todayIst } from "../../../common/eco/http";
import { paginate, Where } from "../../../common/eco/pagination";
import { serviceBlock } from "../../customers-complaints/domain/warranty";
import { type Db, SqlService } from "../../../database/sql/sql.service";
import { AuditService } from "../../audit/application/audit.service";
import { WhatsAppService } from "../../notifications/application/whatsapp.service";
import { enabledModules, moduleDisabled } from "../../platform/domain/company-modules";
import { can, type Principal } from "../../rbac/domain/principal";
import { NON_STAFF_ROLES } from "../../rbac/domain/rbac.constants";
import { AccountService, NEW_ID } from "../../users-employees/application/account.service";
import type { AssignSalesLeadDto, CreateSalesLeadDto, LeadServiceRequestDto, SalesLeadQueryDto, UpdateSalesLeadStatusDto } from "../presentation/sales.dto";

const SALES_AGENT_ROLES = ["field_sales", "tele_sales", "sales_manager", "admin"];

const LEAD_COLS = `l.id, l.name, l.location, l.contact, l.notes, l.interest, l.status,
  l.captured_by, l.captured_by_name, l.captured_at,
  l.assigned_agent_id, l.assigned_agent_name, l.assigned_agent_code,
  l.last_updated_by_name, l.last_updated_by_role, l.created_at, l.updated_at,
  l._extra->>'distributorId' AS distributor_id,
  l._extra->>'distributorName' AS distributor_name,
  l._extra->>'distributorCode' AS distributor_code,
  coalesce(c.id, l._extra->>'complaintId') AS complaint_id,
  coalesce(c.complaint_no, l._extra->>'complaintNo') AS complaint_no,
  c.status AS complaint_status,
  se.name AS service_engineer_name`;

const LEAD_FROM = `leads.leads l
  LEFT JOIN leads.complaints c ON c.id = l._extra->>'complaintId' AND c.company_id = l.company_id
  LEFT JOIN leads.complaint_assignments ca ON ca.complaint_id = c.id AND ca.is_current
  LEFT JOIN leads.employees se ON se.id = ca.engineer_id`;

/** Sales and distributor leads for Tele-Sales, Field Sales, Sales Managers, and Support escalation. */
@Injectable()
export class SalesLeadsService {
  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
    private readonly whatsapp: WhatsAppService,
    private readonly accounts: AccountService,
  ) {}

  private scope(actor: Principal, where: Where): void {
    where.eq("l.company_id = ?", actor.companyId);
    if (actor.role === "field_sales" && !can(actor, "leads.assign")) {
      const emp = where.param(actor.employeeId ?? "none");
      const uid = where.param(actor.id);
      where.raw(`(l.assigned_agent_id = ${emp} OR l.captured_by = ${uid})`);
    }
  }

  private async resolveSalesAgent(db: Db, companyId: string, employeeId: string) {
    const e = await db.one<{ id: string; userId: string | null; name: string; employeeCode: string; role: string }>(
      `SELECT e.id, e.user_id, e.name, e.employee_code, r.code AS role
         FROM leads.employees e
         JOIN leads.roles r ON r.id = e.role_id
        WHERE e.id = $1 AND e.company_id = $2 AND e.is_active`,
      [employeeId, companyId],
    );
    if (!e) throw new BadRequestException("Sales agent not found or inactive");
    if (!SALES_AGENT_ROLES.includes(e.role)) throw new BadRequestException("Only sales team members can be assigned to a lead");
    return e;
  }

  private async getOne(actor: Principal, id: string, db: Db = this.sql) {
    const where = new Where().eq("l.id = ?", id);
    this.scope(actor, where);
    const row = await db.one<any>(`SELECT ${LEAD_COLS} FROM ${LEAD_FROM} ${where.sql}`, where.params);
    if (!row) throw new NotFoundException("Lead not found");
    return row;
  }

  /** Active sales staff that Tele-Sales and Sales Managers can assign leads to. */
  listSalesAgents(actor: Principal) {
    return this.sql.all(
      `SELECT e.id, e.name, e.employee_code, e.mobile, r.code AS role
         FROM leads.employees e
         JOIN leads.roles r ON r.id = e.role_id
        WHERE e.company_id = $1 AND e.is_active AND r.code IN ('field_sales', 'tele_sales', 'sales_manager')
        ORDER BY e.name ASC`,
      [actor.companyId],
    );
  }

  async list(actor: Principal, query: SalesLeadQueryDto) {
    const where = new Where();
    this.scope(actor, where);
    where.eq("l.status = ?", query.status).eq("l.interest = ?", query.interest).eq("l.assigned_agent_id = ?", query.assignedAgentId);
    if (query.distributorId) where.eq("l._extra->>'distributorId' = ?", query.distributorId);
    where.search(["l.name", "l.captured_by_name", "l.assigned_agent_name", "l.notes", "l._extra->>'distributorName'", "l.contact->>'phone'"], query.search);

    const [page, counts, byStatus, byInterest] = await Promise.all([
      paginate(this.sql, {
        select: LEAD_COLS,
        from: LEAD_FROM,
        where,
        sorts: { createdAt: "l.created_at", updatedAt: "l.updated_at", name: "l.name", status: "l.status" },
        query,
        tiebreak: "l.id",
      }),
      this.sql.one<{ total: number; pending: number; assigned: number; unassigned: number; converted: number; serviceRequested: number }>(
        `SELECT count(*)::int AS total,
                count(*) FILTER (WHERE l.status = 'pending')::int AS pending,
                count(*) FILTER (WHERE l.assigned_agent_id IS NOT NULL)::int AS assigned,
                count(*) FILTER (WHERE l.assigned_agent_id IS NULL)::int AS unassigned,
                count(*) FILTER (WHERE l.status = 'converted')::int AS converted,
                count(*) FILTER (WHERE l._extra->>'complaintId' IS NOT NULL)::int AS service_requested
           FROM leads.leads l ${where.sql}`,
        where.params,
      ),
      this.sql.all<{ key: string; n: number }>(
        `SELECT coalesce(l.status, 'pending') AS key, count(*)::int AS n FROM leads.leads l ${where.sql} GROUP BY 1 ORDER BY n DESC`,
        where.params,
      ),
      this.sql.all<{ key: string; n: number }>(
        `SELECT coalesce(nullif(l.interest, ''), 'Interested') AS key, count(*)::int AS n FROM leads.leads l ${where.sql} GROUP BY 1 ORDER BY n DESC`,
        where.params,
      ),
    ]);

    return {
      ...page,
      summary: {
        total: counts?.total ?? page.total,
        pending: counts?.pending ?? 0,
        assigned: counts?.assigned ?? 0,
        unassigned: counts?.unassigned ?? 0,
        converted: counts?.converted ?? 0,
        serviceRequested: counts?.serviceRequested ?? 0,
        byStatus,
        byInterest,
      },
    };
  }

  /** Tells the company's Super Admins that a lead was added or converted. */
  private async notifyAdmins(actor: Principal, lead: { id: string; name: string }, event: "lead_created" | "lead_completed") {
    await this.whatsapp.notifyAdmins(actor.companyId, {
      event,
      title: event === "lead_created" ? "New lead created" : "Lead completed",
      body: `${lead.name} · by ${actor.name}`,
      entity: "lead",
      entityId: lead.id,
    });
  }

  async create(actor: Principal, dto: CreateSalesLeadDto) {
    if (!dto.distributorId && !dto.name?.trim()) throw new BadRequestException("Provide a lead name or choose a distributor");
    let notifyUserId: string | null = null;
    const created = await this.sql.tx(async (db) => {
      let dist: { id: string; firmName: string; distributorCode: string; contactPerson: string; mobile: string; email: string | null; address: string | null; city: string | null; state: string | null } | null = null;
      if (dto.distributorId) {
        dist = await db.one(
          `SELECT id, firm_name, distributor_code, contact_person, mobile, email, address, city, state
             FROM leads.distributors WHERE id = $1 AND company_id = $2`,
          [dto.distributorId, actor.companyId],
        );
        if (!dist) throw new BadRequestException("Distributor not found");
      }

      const name = dto.name?.trim() || dist?.firmName || "Sales Lead";
      const contactPerson = dto.contactPerson?.trim() || dist?.contactPerson || name;
      const phone = dto.mobile ? this.accounts.mobile(dto.mobile) : dist?.mobile ?? "";
      const email = dto.email?.trim() || dist?.email || null;
      const location = {
        address: dto.address?.trim() || dist?.address || null,
        city: dto.city?.trim() || dist?.city || null,
        state: dto.state?.trim() || dist?.state || null,
      };
      const contact = { personName: contactPerson, phone, email };

      let agent: Awaited<ReturnType<SalesLeadsService["resolveSalesAgent"]>> | null = null;
      if (dto.assignedAgentId) {
        agent = await this.resolveSalesAgent(db, actor.companyId, dto.assignedAgentId);
        notifyUserId = agent.userId;
      }

      const extra = {
        source: "eco_sales",
        ...(dist ? { distributorId: dist.id, distributorName: dist.firmName, distributorCode: dist.distributorCode } : {}),
      };

      const row = await db.one<{ id: string }>(
        `INSERT INTO leads.leads (id, company_id, name, location, contact, notes, interest, status, captured_by, captured_by_name, captured_at, assigned_agent_id, assigned_agent_name, assigned_agent_code, last_updated_by_name, last_updated_by_role, created_at, updated_at, _extra)
         VALUES (${NEW_ID}, $1, $2, $3::jsonb, $4::jsonb, $5, $6, 'pending', $7, $8, now(), $9, $10, $11, $8, $12, now(), now(), $13::jsonb)
         RETURNING id`,
        [
          actor.companyId,
          name,
          JSON.stringify(location),
          JSON.stringify(contact),
          dto.notes ?? null,
          dto.interest ?? "Interested",
          actor.id,
          actor.name,
          agent?.id ?? null,
          agent?.name ?? null,
          agent?.employeeCode ?? null,
          actor.role,
          JSON.stringify(extra),
        ],
      );
      const out = await this.getOne(actor, row!.id, db);
      await this.audit.log(actor, "lead.created", "lead", row!.id, null, out, null, db);
      return out;
    });

    if (notifyUserId && notifyUserId !== actor.id) {
      await this.whatsapp.notify({
        companyId: actor.companyId,
        event: "lead_assigned",
        userId: notifyUserId,
        title: `New lead assigned: ${created.name}`,
        body: [created.distributorName, created.notes].filter(Boolean).join(" · "),
        entity: "lead",
        entityId: created.id,
      });
    }
    await this.notifyAdmins(actor, created, "lead_created");
    return created;
  }

  async assign(actor: Principal, id: string, dto: AssignSalesLeadDto) {
    let notifyUserId: string | null = null;
    const updated = await this.sql.tx(async (db) => {
      const before = await db.one<any>(`SELECT * FROM leads.leads WHERE id = $1 AND company_id = $2 FOR UPDATE`, [id, actor.companyId]);
      if (!before) throw new NotFoundException("Lead not found");
      const agent = await this.resolveSalesAgent(db, actor.companyId, dto.employeeId);
      notifyUserId = agent.userId;
      await db.exec(
        `UPDATE leads.leads
            SET assigned_agent_id = $2, assigned_agent_name = $3, assigned_agent_code = $4,
                notes = coalesce($5, notes), last_updated_by_name = $6, last_updated_by_role = $7, updated_at = now()
          WHERE id = $1`,
        [id, agent.id, agent.name, agent.employeeCode, dto.notes ?? null, actor.name, actor.role],
      );
      const out = await this.getOne(actor, id, db);
      await this.audit.log(actor, "lead.assigned", "lead", id, { assignedAgentId: before.assignedAgentId }, { assignedAgentId: agent.id, assignedAgentName: agent.name }, dto.notes ?? null, db);
      return out;
    });

    if (notifyUserId && notifyUserId !== actor.id) {
      await this.whatsapp.notify({
        companyId: actor.companyId,
        event: "lead_assigned",
        userId: notifyUserId,
        title: `Lead assigned: ${updated.name}`,
        body: [updated.distributorName, dto.notes || updated.notes].filter(Boolean).join(" · "),
        entity: "lead",
        entityId: id,
      });
    }
    return updated;
  }

  async updateStatus(actor: Principal, id: string, dto: UpdateSalesLeadStatusDto) {
    let converted = false;
    const updated = await this.sql.tx(async (db) => {
      const before = await db.one<any>(`SELECT * FROM leads.leads WHERE id = $1 AND company_id = $2 FOR UPDATE`, [id, actor.companyId]);
      if (!before) throw new NotFoundException("Lead not found");
      if (actor.role === "field_sales" && !can(actor, "leads.assign") && before.assignedAgentId !== actor.employeeId && before.capturedBy !== actor.id) {
        throw new ForbiddenException("You can only update your own assigned leads");
      }
      await db.exec(
        `UPDATE leads.leads
            SET status = $2, notes = coalesce($3, notes), last_updated_by_name = $4, last_updated_by_role = $5, updated_at = now()
          WHERE id = $1`,
        [id, dto.status, dto.notes ?? null, actor.name, actor.role],
      );
      const out = await this.getOne(actor, id, db);
      await this.audit.log(actor, "lead.status_updated", "lead", id, { status: before.status }, { status: dto.status }, dto.notes ?? null, db);
      converted = dto.status === "converted" && before.status !== "converted";
      return out;
    });
    if (converted) await this.notifyAdmins(actor, updated, "lead_completed");
    return updated;
  }

  /** Raises an open Service complaint from a lead so the Support Manager can assign a Field Service Engineer. */
  async raiseServiceComplaint(actor: Principal, id: string, dto: LeadServiceRequestDto) {
    // Distributors and dealers may assign engineers, but the company's sales leads are not theirs to open.
    if (NON_STAFF_ROLES.includes(actor.role)) throw new ForbiddenException("Not allowed");
    const company = await this.sql.one<{ disabledModules: string[] | null; industry: string | null }>(`SELECT disabled_modules, industry FROM leads.companies WHERE id = $1`, [actor.companyId]);
    if (!enabledModules(company?.disabledModules, company?.industry).includes("service")) throw moduleDisabled("service");

    let converted = false;
    const { complaintNo, complaintId, lead } = await this.sql.tx(async (db) => {
      const l = await db.one<any>(`SELECT * FROM leads.leads WHERE id = $1 AND company_id = $2 FOR UPDATE`, [id, actor.companyId]);
      if (!l) throw new NotFoundException("Lead not found");
      const extra = (l._extra ?? {}) as Record<string, any>;
      if (extra.complaintId) throw new ConflictException(`Service complaint ${extra.complaintNo ?? ""} is already raised for this lead`);

      const contact = (l.contact ?? {}) as Record<string, any>;
      const location = (l.location ?? {}) as Record<string, any>;
      const customerName = dto.customerName?.trim() || String(contact.personName || l.name || "Customer").trim();
      const rawMobile = dto.mobile?.trim() || String(contact.phone || "").trim();
      if (!rawMobile) throw new BadRequestException("A 10-digit customer mobile number is required");
      const mobile = this.accounts.mobile(rawMobile);
      const serviceAddress = dto.serviceAddress?.trim() || [location.address, location.city, location.state].filter(Boolean).join(", ");
      if (!serviceAddress) throw new BadRequestException("Service address is required");

      let customer = await db.one<{ id: string }>(`SELECT id FROM leads.customers WHERE company_id = $1 AND mobile = $2 FOR UPDATE`, [actor.companyId, mobile]);
      if (!customer) {
        customer = await db.one<{ id: string }>(
          `INSERT INTO leads.customers (id, company_id, name, mobile, mobile_verified, address, city, state)
           VALUES (${NEW_ID}, $1, $2, $3, false, $4, $5, $6) RETURNING id`,
          [actor.companyId, customerName, mobile, serviceAddress, dto.city ?? location.city ?? null, dto.state ?? location.state ?? null],
        );
      }

      const serialNo = dto.serialNo?.trim() || `SRV-${Date.now().toString().slice(-6)}`;
      let product = await db.one<{ id: string; customerId: string; warrantyStatus?: string; warrantyEndDate?: string | null; warrantyReason?: string | null }>(
        `SELECT id, customer_id, warranty_status, warranty_end_date, warranty_reason FROM leads.customer_products WHERE company_id = $1 AND model = $2 AND serial_no = $3`,
        [actor.companyId, dto.model, serialNo],
      );
      if (!product) {
        product = await db.one<{ id: string; customerId: string }>(
          `INSERT INTO leads.customer_products (id, company_id, customer_id, category, model, serial_no, distributor_id, warranty_status)
           VALUES (${NEW_ID}, $1, $2, $3, $4, $5, $6, 'pending') RETURNING id, customer_id`,
          [actor.companyId, customer!.id, dto.productCategory, dto.model, serialNo, extra.distributorId ?? null],
        );
      }

      const block = product?.warrantyStatus ? serviceBlock({ ...product, warrantyStatus: product.warrantyStatus }, todayIst()) : null;
      if (block) throw new UnprocessableEntityException(block);

      const no = await db.one<{ n: string }>(`SELECT leads.next_doc_no($1, 'CMP') AS n`, [actor.companyId]);
      const cmp = await db.one<{ id: string }>(
        `INSERT INTO leads.complaints (id, company_id, complaint_no, customer_id, customer_product_id, category, description, service_address, contact, status)
         VALUES (${NEW_ID}, $1, $2, $3, $4, $5, $6, $7, $8, 'open') RETURNING id`,
        [actor.companyId, no!.n, customer!.id, product!.id, dto.category, dto.description, serviceAddress, mobile],
      );
      await db.exec(
        `INSERT INTO leads.complaint_status_logs (company_id, complaint_id, from_status, to_status, actor_id, reason)
         VALUES ($1, $2, NULL, 'open', $3, $4)`,
        [actor.companyId, cmp!.id, actor.id, `Raised from lead: ${l.name}`],
      );

      converted = l.status !== "converted";
      const nextExtra = { ...extra, complaintId: cmp!.id, complaintNo: no!.n };
      await db.exec(
        `UPDATE leads.leads
            SET status = 'converted', last_updated_by_name = $2, last_updated_by_role = $3, updated_at = now(), _extra = $4::jsonb
          WHERE id = $1`,
        [id, actor.name, actor.role, JSON.stringify(nextExtra)],
      );

      const updatedLead = await this.getOne(actor, id, db);
      await this.audit.log(actor, "complaint.created", "complaint", cmp!.id, null, { complaintNo: no!.n, leadId: id, category: dto.category }, null, db);
      await this.audit.log(actor, "lead.service_requested", "lead", id, { status: l.status }, { status: "converted", complaintNo: no!.n }, null, db);
      return { complaintId: cmp!.id, complaintNo: no!.n, lead: updatedLead };
    });
    if (converted) await this.notifyAdmins(actor, lead, "lead_completed");

    const managers = await this.sql.all<{ userId: string }>(
      `SELECT u.id AS user_id FROM leads.lead_users u JOIN leads.roles r ON r.id = u.role_id
        WHERE u.company_id = $1 AND u.is_active AND r.code = 'support_manager'`,
      [actor.companyId],
    );
    for (const m of managers) {
      if (m.userId === actor.id) continue;
      await this.whatsapp.notify({
        companyId: actor.companyId,
        event: "complaint_registered",
        userId: m.userId,
        title: `New service request: ${complaintNo}`,
        body: `${lead.name} · Assign a Field Service Engineer`,
        entity: "complaint",
        entityId: complaintId,
      }).catch(() => undefined);
    }

    return { complaintId, complaintNo, lead };
  }
}
