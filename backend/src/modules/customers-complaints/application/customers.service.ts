import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException, UnprocessableEntityException } from "@nestjs/common";
import { guarded, todayIst } from "../../../common/eco/http";
import { paginate, Where } from "../../../common/eco/pagination";
import { type Db, SqlService } from "../../../database/sql/sql.service";
import { AuditService } from "../../audit/application/audit.service";
import { WhatsAppService } from "../../notifications/application/whatsapp.service";
import { MobileOtpService } from "../../rbac/application/mobile-otp.service";
import { RbacService } from "../../rbac/application/rbac.service";
import type { Principal } from "../../rbac/domain/principal";
import { AccountService, NEW_ID } from "../../users-employees/application/account.service";
import { categoryFitsProduct } from "../domain/complaint-state";
import { addMonths, serviceBlock, startWarranty, warrantyView, type WarrantyFields } from "../domain/warranty";
import type { AdminCreateCustomerDto, ComplaintFeedbackDto, ComplaintQueryDto, CreateComplaintDto, CreateCustomerComplaintDto, CustomerProductDto, CustomerProductQueryDto, CustomerQueryDto, RegisterCustomerDto, WarrantyBillDto, WarrantyReviewDto } from "../presentation/customers.dto";
import { ComplaintClosureService } from "./complaint-closure.service";
import { assertCanSeeComplaint, complaintDetail, DELETED_MOBILE, loadComplaint, logComplaintStatus } from "./complaint-ledger";
import { checkIdempotencyKey, findIdempotent, rememberIdempotent } from "../../../common/eco/idempotency";
import { enabledModules, moduleDisabled } from "../../platform/domain/company-modules";

const SYSTEM = { id: "", name: "Customer registration" };

@Injectable()
export class CustomersService {
  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
    private readonly accounts: AccountService,
    private readonly otp: MobileOtpService,
    private readonly rbac: RbacService,
    private readonly whatsapp: WhatsAppService,
    private readonly closure: ComplaintClosureService,
  ) {}

  private async resolveCompany(requested?: string): Promise<string> {
    const wanted = requested ?? process.env.CUSTOMER_COMPANY_ID;
    if (wanted) {
      const c = await this.sql.one(`SELECT 1 FROM leads.companies WHERE id = $1 AND status = 'active'`, [wanted]);
      if (!c) throw new BadRequestException("Unknown company");
      return wanted;
    }
    const all = await this.sql.all<{ id: string }>(`SELECT id FROM leads.companies WHERE status = 'active' LIMIT 2`);
    if (all.length !== 1) throw new BadRequestException("companyId is required");
    return all[0].id;
  }

  /**
   * Creates the customer account and sends a WhatsApp code to the mobile number. The account
   * cannot sign in until the code is confirmed (POST /customers/register/verify). Calling this
   * again for a number that is not yet verified updates the details and sends a fresh code.
   */
  async register(dto: RegisterCustomerDto) {
    const mobile = this.accounts.mobile(dto.mobile);
    const companyId = await this.resolveCompany(dto.companyId);
    // The customer app is part of the Service module.
    const company = await this.sql.one<{ disabledModules: string[] | null; industry: string | null }>(`SELECT disabled_modules, industry FROM leads.companies WHERE id = $1`, [companyId]);
    if (!enabledModules(company?.disabledModules, company?.industry).includes("service")) throw moduleDisabled("service");
    await this.rbac.ensureCompanyRoles(companyId);
    const customerId = await guarded(
      () =>
        this.sql.tx(async (db) => {
          const existing = await db.one<{ id: string; userId: string | null; mobileVerified: boolean; companyId: string }>(`SELECT id, user_id, mobile_verified, company_id FROM leads.customers WHERE company_id = $1 AND mobile = $2 FOR UPDATE`, [companyId, mobile]);
          if (existing?.mobileVerified) throw new ConflictException("This mobile number is already registered. Sign in instead.");
          if (!existing && (await db.one(`SELECT 1 FROM leads.lead_users WHERE phone = $1`, [mobile]))) throw new ConflictException("This mobile number is already registered");
          if (existing) {
            await db.exec(`UPDATE leads.customers SET name = $2, email = coalesce($3, email), address = coalesce($4, address), city = coalesce($5, city), state = coalesce($6, state), pin = coalesce($7, pin) WHERE id = $1`, [existing.id, dto.name, dto.email ?? null, dto.address ?? null, dto.city ?? null, dto.state ?? null, dto.pin ?? null]);
            if (existing.userId) await this.accounts.setPassword(db, existing.userId, dto.password);
            else {
              // Known from a complaint a dealer or staff member raised for them: now they get their own login.
              const userId = await this.accounts.createLogin(db, { companyId, name: dto.name, mobile, email: dto.email, password: dto.password, roleCode: "customer", createdBy: { ...SYSTEM, id: "self-registration" }, active: false });
              await db.exec(`UPDATE leads.customers SET user_id = $2 WHERE id = $1`, [existing.id, userId]);
            }
            return existing.id;
          }
          const userId = await this.accounts.createLogin(db, { companyId, name: dto.name, mobile, email: dto.email, password: dto.password, roleCode: "customer", createdBy: { ...SYSTEM, id: "self-registration" }, active: false });
          const row = await db.one<{ id: string }>(
            `INSERT INTO leads.customers (id, company_id, name, mobile, mobile_verified, email, address, city, state, pin, user_id) VALUES (${NEW_ID}, $1, $2, $3, false, $4, $5, $6, $7, $8, $9) RETURNING id`,
            [companyId, dto.name, mobile, dto.email ?? null, dto.address ?? null, dto.city ?? null, dto.state ?? null, dto.pin ?? null, userId],
          );
          await this.audit.log({ id: null, role: "customer", companyId }, "customer.registered", "customer", row!.id, null, { mobile, name: dto.name }, null, db);
          return row!.id;
        }),
      "This mobile number is already registered",
    );
    const sent = await this.otp.issue(companyId, mobile, "register");
    return { customerId, otpSent: sent.delivered, message: sent.delivered ? "A verification code was sent to your WhatsApp number." : "We could not send the code. Try again in a few minutes." };
  }

  /** Admin / Support Manager creates a verified customer directly without OTP self-registration. */
  async adminCreateCustomer(actor: Principal, dto: AdminCreateCustomerDto) {
    const mobile = this.accounts.mobile(dto.mobile);
    const password = dto.password ?? `Cust@${mobile.slice(-4)}12`;
    return guarded(
      () =>
        this.sql.tx(async (db) => {
          if (await db.one(`SELECT 1 FROM leads.lead_users WHERE phone = $1`, [mobile])) {
            throw new ConflictException("This mobile number is already registered");
          }
          const userId = await this.accounts.createLogin(db, {
            companyId: actor.companyId,
            name: dto.name,
            mobile,
            email: dto.email,
            password,
            roleCode: "customer",
            createdBy: actor,
            active: true,
          });
          const row = await db.one<{ id: string }>(
            `INSERT INTO leads.customers (id, company_id, name, mobile, mobile_verified, email, address, city, state, pin, user_id)
             VALUES (${NEW_ID}, $1, $2, $3, true, $4, $5, $6, $7, $8, $9) RETURNING id`,
            [actor.companyId, dto.name, mobile, dto.email ?? null, dto.address ?? null, dto.city ?? null, dto.state ?? null, dto.pin ?? null, userId],
          );
          await this.audit.log(actor, "customer.created_by_admin", "customer", row!.id, null, { mobile, name: dto.name }, null, db);
          return db.one(`SELECT id, name, mobile, mobile_verified, email, city, state, created_at FROM leads.customers WHERE id = $1`, [row!.id]);
        }),
      "This mobile number is already registered",
    );
  }

  async verifyMobile(mobileInput: string, code: string) {
    const mobile = this.accounts.mobile(mobileInput);
    const { companyId } = await this.otp.verify(mobile, "register", code);
    await this.sql.tx(async (db) => {
      const c = await db.one<{ id: string; userId: string }>(`SELECT id, user_id FROM leads.customers WHERE company_id = $1 AND mobile = $2 FOR UPDATE`, [companyId, mobile]);
      if (!c) throw new NotFoundException("Customer not found");
      await db.exec(`UPDATE leads.customers SET mobile_verified = true WHERE id = $1`, [c.id]);
      await this.accounts.setLoginActive(db, c.userId, true);
      await this.audit.log({ id: null, role: "customer", companyId }, "customer.mobile_verified", "customer", c.id, { mobileVerified: false }, { mobileVerified: true }, null, db);
    });
    return { verified: true };
  }

  async me(actor: Principal) {
    if (!actor.customerId) throw new ForbiddenException("This login is not a customer account");
    const profile = await this.sql.one(`SELECT id, name, mobile, mobile_verified, email, address, city, state, pin, created_at FROM leads.customers WHERE id = $1`, [actor.customerId]);
    const counts = await this.sql.one(
      `SELECT (SELECT count(*)::int FROM leads.customer_products WHERE customer_id = $1) AS products,
              (SELECT count(*)::int FROM leads.complaints WHERE customer_id = $1) AS complaints,
              (SELECT count(*)::int FROM leads.complaints WHERE customer_id = $1 AND status NOT IN ('closed', 'cancelled')) AS open_complaints`,
      [actor.customerId],
    );
    return { ...profile, ...counts };
  }

  async listCustomers(actor: Principal, query: CustomerQueryDto) {
    const where = new Where().eq("c.company_id = ?", actor.companyId).raw(`c.mobile NOT LIKE '${DELETED_MOBILE}%'`).search(["c.name", "c.mobile", "c.email"], query.search);
    const [page, counts, byCity] = await Promise.all([
      paginate(this.sql, {
        select: `c.id, c.name, c.mobile, c.mobile_verified, c.email, c.city, c.state, c.created_at, (SELECT count(*)::int FROM leads.customer_products p WHERE p.customer_id = c.id) AS product_count, (SELECT count(*)::int FROM leads.complaints k WHERE k.customer_id = c.id) AS complaint_count`,
        from: "leads.customers c",
        where,
        sorts: { createdAt: "c.created_at", name: "c.name" },
        query,
        tiebreak: "c.id",
      }),
      this.sql.one<{ total: number; verified: number; withProducts: number; withComplaints: number }>(
        `SELECT count(*)::int AS total,
                count(*) FILTER (WHERE c.mobile_verified)::int AS verified,
                count(*) FILTER (WHERE EXISTS (SELECT 1 FROM leads.customer_products p WHERE p.customer_id = c.id))::int AS with_products,
                count(*) FILTER (WHERE EXISTS (SELECT 1 FROM leads.complaints k WHERE k.customer_id = c.id))::int AS with_complaints
           FROM leads.customers c ${where.sql}`,
        where.params,
      ),
      this.sql.all<{ key: string; n: number }>(
        `SELECT coalesce(nullif(c.city, ''), nullif(c.state, ''), 'Other') AS key, count(*)::int AS n
           FROM leads.customers c ${where.sql} GROUP BY 1 ORDER BY n DESC, key ASC LIMIT 8`,
        where.params,
      ),
    ]);
    return {
      ...page,
      summary: {
        total: counts?.total ?? page.total,
        verified: counts?.verified ?? 0,
        withProducts: counts?.withProducts ?? 0,
        withComplaints: counts?.withComplaints ?? 0,
        byCity,
      },
    };
  }

  /** Active distributors a customer can name as the seller of a product (name and city only). */
  distributorChoices(actor: Principal, search?: string) {
    const where = new Where().eq("company_id = ?", actor.companyId).raw("is_active").search(["firm_name", "city"], search);
    return this.sql.all(`SELECT id, firm_name, city, state FROM leads.distributors ${where.sql} ORDER BY firm_name LIMIT 50`, where.params);
  }

  // ---------------------------------------------------------------- products
  /** Adds what the apps show: whether the warranty is running and how many days are left. */
  private withWarranty<T extends WarrantyFields>(p: T) {
    return { ...p, ...warrantyView(p, todayIst()), serviceBlockedReason: serviceBlock(p, todayIst())?.message ?? null };
  }

  private async warrantyMonthsOf(db: Db, companyId: string, category: string, model: string): Promise<number | null> {
    const row = await db.one<{ warrantyMonths: number | null }>(
      `SELECT warranty_months FROM leads.products WHERE company_id = $1 AND category = $2 AND lower(trim(model)) = lower(trim($3)) AND warranty_months IS NOT NULL ORDER BY is_active DESC, created_at DESC LIMIT 1`,
      [companyId, category, model],
    );
    return row?.warrantyMonths ?? null;
  }

  /** A customer's own products, those a dealer or distributor sold, or (for support staff) all of them. */
  async listProducts(actor: Principal, query: CustomerProductQueryDto) {
    const where = new Where().eq("p.company_id = ?", actor.companyId).eq("p.category = ?", query.category).eq("p.warranty_status = ?", query.warrantyStatus).eq("p.warranty_reason = ?", query.warrantyReason);
    if (actor.role === "customer") where.eq("p.customer_id = ?", actor.customerId ?? "none");
    else if (actor.role === "distributor") where.eq("p.distributor_id = ?", actor.distributorId ?? "none");
    else where.eq("p.customer_id = ?", query.customerId);
    if (query.warrantyState === "pending") where.raw("p.warranty_status = 'pending'");
    else if (query.warrantyState === "not_covered") where.raw("p.warranty_status = 'not_eligible'");
    else if (query.warrantyState === "active") where.eq("p.warranty_status = 'eligible' AND coalesce(p.warranty_end_date, '9999-12-31') >= ?", todayIst());
    else if (query.warrantyState === "expired") where.eq("p.warranty_status = 'eligible' AND p.warranty_end_date < ?", todayIst());
    where.search(["p.model", "p.serial_no", "c.name"], query.search);
    const page = await paginate<WarrantyFields>(this.sql, {
      select: "p.id, p.customer_id, c.name AS customer_name, c.mobile AS customer_mobile, p.category, p.model, p.serial_no, p.purchase_date, p.distributor_id, p.proof_key, p.warranty_status, p.warranty_end_date, p.warranty_reason, p.warranty_note, p.warranty_reviewed_at, p.created_at",
      from: "leads.customer_products p JOIN leads.customers c ON c.id = p.customer_id",
      where,
      sorts: { createdAt: "p.created_at", model: "p.model", warrantyEndDate: "p.warranty_end_date" },
      query,
      tiebreak: "p.id",
    });
    return { ...page, items: page.items.map((p) => this.withWarranty(p)) };
  }

  /** Registering a product is also the warranty claim: see startWarranty for when it starts at once. */
  async addProduct(actor: Principal, dto: CustomerProductDto) {
    if (!actor.customerId) throw new ForbiddenException("Only customers can register their products");
    if (dto.purchaseDate && dto.purchaseDate > todayIst()) throw new BadRequestException("The purchase date cannot be in the future");
    if (dto.proofKey && !dto.proofKey.startsWith(`${actor.companyId}/`)) throw new BadRequestException("The proof file key is not valid");
    const product = await guarded(
      () =>
        this.sql.tx(async (db) => {
          if (dto.distributorId && !(await db.one(`SELECT 1 FROM leads.distributors WHERE id = $1 AND company_id = $2`, [dto.distributorId, actor.companyId]))) throw new BadRequestException("Distributor not found");
          const start = startWarranty({ purchaseDate: dto.purchaseDate, hasBill: Boolean(dto.proofKey), warrantyMonths: await this.warrantyMonthsOf(db, actor.companyId, dto.category, dto.model), today: todayIst() });
          const row = await db.one<{ id: string }>(
            `INSERT INTO leads.customer_products (id, company_id, customer_id, category, model, serial_no, purchase_date, distributor_id, proof_key, warranty_status, warranty_end_date, warranty_reason) VALUES (${NEW_ID}, $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11) RETURNING id`,
            [actor.companyId, actor.customerId, dto.category, dto.model, dto.serialNo, dto.purchaseDate ?? null, dto.distributorId ?? null, dto.proofKey ?? null, start.warrantyStatus, start.warrantyEndDate, start.warrantyReason],
          );
          await this.audit.log(actor, "customer_product.registered", "customer_product", row!.id, null, { ...dto, ...start }, null, db);
          return (await db.one<any>(`SELECT * FROM leads.customer_products WHERE id = $1`, [row!.id]))!;
        }),
      "This product (model and serial number) is already registered",
    );
    if (product.warrantyStatus === "eligible") {
      const partner = dto.distributorId ? await this.sql.one<{ userId: string | null }>(`SELECT user_id FROM leads.distributors WHERE id = $1`, [dto.distributorId]) : null;
      const about = { companyId: actor.companyId, event: "warranty_started" as const, entity: "customer_product", entityId: product.id as string };
      await this.whatsapp.notify({ ...about, userId: actor.id, title: "Warranty started", body: `${product.model}: covered until ${product.warrantyEndDate}.` });
      await this.whatsapp.notify({ ...about, userId: partner?.userId, title: "Customer warranty started", body: `${actor.name} · ${product.model} · covered until ${product.warrantyEndDate}.` });
    }
    return this.withWarranty(product);
  }

  /** The customer sends their bill when the product shows as out of warranty (or is still unchecked). */
  async submitBill(actor: Principal, id: string, dto: WarrantyBillDto) {
    if (!actor.customerId) throw new ForbiddenException("Only customers can send their bill");
    // Only a file this person uploaded.
    const [company, , owner] = dto.billKey.split("/");
    if (company !== actor.companyId || owner !== actor.id) throw new BadRequestException("The bill file key is not valid");
    const product = await this.sql.tx(async (db) => {
      const p = await db.one<any>(`SELECT * FROM leads.customer_products WHERE id = $1 AND company_id = $2 AND customer_id = $3 FOR UPDATE`, [id, actor.companyId, actor.customerId]);
      if (!p) throw new NotFoundException("Product not found");
      if (p.warrantyReason === "bill_review") throw new ConflictException("Your bill is already being checked");
      if (warrantyView(p, todayIst()).warrantyState === "active") throw new ConflictException("This product is under warranty; no bill is needed");
      await db.exec(`UPDATE leads.customer_products SET proof_key = $2, warranty_status = 'pending', warranty_reason = 'bill_review', warranty_note = NULL WHERE id = $1`, [id, dto.billKey]);
      await this.audit.log(actor, "customer_product.bill_submitted", "customer_product", id, { warrantyStatus: p.warrantyStatus, proofKey: p.proofKey }, { proofKey: dto.billKey }, null, db);
      return (await db.one<any>(`SELECT * FROM leads.customer_products WHERE id = $1`, [id]))!;
    });
    const about = { companyId: actor.companyId, entity: "customer_product", entityId: id, title: "Bill to check", body: `${actor.name} · ${product.model} (S/N ${product.serialNo})` };
    await this.whatsapp.notifySupportManagers(actor.companyId, { ...about, event: "warranty_bill_submitted" });
    await this.whatsapp.notifyAdmins(actor.companyId, { ...about, event: "warranty_bill_submitted" });
    return this.withWarranty(product);
  }

  /** Support reviews the warranty proof or bill by hand and records the result. */
  async reviewWarranty(actor: Principal, id: string, dto: WarrantyReviewDto) {
    if (dto.purchaseDate && dto.purchaseDate > todayIst()) throw new BadRequestException("The purchase date cannot be in the future");
    const { product, customerUserId, partnerUserId } = await this.sql.tx(async (db) => {
      const p = await db.one<any>(`SELECT * FROM leads.customer_products WHERE id = $1 AND company_id = $2 FOR UPDATE`, [id, actor.companyId]);
      if (!p) throw new NotFoundException("Product not found");
      const purchaseDate: string | null = dto.purchaseDate ?? p.purchaseDate ?? null;
      let endDate: string | null = null;
      if (dto.status === "eligible") {
        const months = purchaseDate ? await this.warrantyMonthsOf(db, actor.companyId, p.category, p.model) : null;
        endDate = dto.warrantyEndDate ?? (months && purchaseDate ? addMonths(purchaseDate, months) : p.warrantyEndDate ?? null);
      }
      await db.exec(
        `UPDATE leads.customer_products SET warranty_status = $2, warranty_end_date = $3, warranty_reviewed_by = $4, warranty_reviewed_at = now(), purchase_date = $5, warranty_reason = 'reviewed', warranty_note = $6, warranty_reminder_stage = NULL WHERE id = $1`,
        [id, dto.status, endDate, actor.id, purchaseDate, dto.note ?? null],
      );
      await this.audit.log(actor, "customer_product.warranty_reviewed", "customer_product", id, { warrantyStatus: p.warrantyStatus, warrantyEndDate: p.warrantyEndDate }, { warrantyStatus: dto.status, warrantyEndDate: endDate }, dto.note ?? null, db);
      const who = await db.one<{ customerUserId: string | null; partnerUserId: string | null }>(
        `SELECT c.user_id AS customer_user_id, d.user_id AS partner_user_id FROM leads.customer_products p JOIN leads.customers c ON c.id = p.customer_id LEFT JOIN leads.distributors d ON d.id = p.distributor_id WHERE p.id = $1`,
        [id],
      );
      return { product: (await db.one<any>(`SELECT * FROM leads.customer_products WHERE id = $1`, [id]))!, ...who! };
    });
    const view = this.withWarranty(product);
    const covered = view.warrantyState === "active";
    const until = product.warrantyEndDate ? ` until ${product.warrantyEndDate}` : "";
    const about = { companyId: actor.companyId, event: "warranty_reviewed" as const, entity: "customer_product", entityId: id };
    await this.whatsapp.notify({
      ...about,
      userId: customerUserId,
      title: covered ? "Service is available for your product" : "Your product is out of warranty",
      body: covered ? `${product.model} is under warranty${until}. You can raise a service request.` : `${product.model}: we can't give service.${dto.note ? ` ${dto.note}` : ""}`,
    });
    await this.whatsapp.notify({ ...about, userId: partnerUserId, title: covered ? "Customer product under warranty" : "Customer product out of warranty", body: `${product.model} (S/N ${product.serialNo})${covered ? ` · covered${until}` : ""}` });
    return view;
  }

  /** No new service request for a product that is out of warranty. */
  private assertServiceable(product: WarrantyFields): void {
    const block = serviceBlock(product, todayIst());
    if (block) throw new UnprocessableEntityException(block);
  }

  // -------------------------------------------------------------- complaints
  listComplaints(actor: Principal, query: ComplaintQueryDto) {
    const where = new Where().eq("c.company_id = ?", actor.companyId).eq("c.status = ?", query.status).eq("c.category = ?", query.category);
    where.eq("c.created_at >= (?::date)::timestamptz", query.from).eq("c.created_at < ((?::date) + 1)::timestamptz", query.to);
    if (actor.role === "customer") where.eq("c.customer_id = ?", actor.customerId ?? "none");
    else if (actor.role === "distributor") where.eq("? IN (c.distributor_id, cp.distributor_id)", actor.distributorId ?? "none").eq("a.engineer_id = ?", query.engineerId);
    else if (actor.role === "field_support") where.eq("a.engineer_id = ?", actor.employeeId ?? "none");
    else where.eq("c.customer_id = ?", query.customerId).eq("a.engineer_id = ?", query.engineerId);
    where.eq("a.scheduled_date = ?", query.scheduledDate);
    where.search(["c.complaint_no", "cu.name", "cp.model", "cp.serial_no"], query.search);
    return paginate(this.sql, {
      select: `c.id, c.complaint_no, c.customer_id, cu.name AS customer_name, cu.mobile AS customer_mobile, cu.city, cp.category AS product_category, cp.model, cp.serial_no, c.category, c.description, c.status, c.service_address, a.engineer_id, en.name AS engineer_name, en.mobile AS engineer_mobile, a.scheduled_date, a.note AS assignment_note, c.feedback_rating, c.distributor_id, d.firm_name AS distributor_name, coalesce(d.partner_type, 'distributor') AS distributor_type, c.created_at, c.updated_at`,
      from: `leads.complaints c JOIN leads.customers cu ON cu.id = c.customer_id JOIN leads.customer_products cp ON cp.id = c.customer_product_id
             LEFT JOIN leads.distributors d ON d.id = c.distributor_id
             LEFT JOIN leads.complaint_assignments a ON a.complaint_id = c.id AND a.is_current LEFT JOIN leads.employees en ON en.id = a.engineer_id`,
      where,
      sorts: { createdAt: "c.created_at", status: "c.status", complaintNo: "c.complaint_no" },
      query,
      tiebreak: "c.id",
    });
  }

  /** The field support engineers a complaint can be given to, the least busy first. */
  engineers(actor: Principal) {
    return this.sql.all<{ engineerId: string; name: string; mobile: string | null; activeJobs: number }>(
      `SELECT e.id AS engineer_id, e.name, e.mobile, count(c.id)::int AS active_jobs
         FROM leads.employees e JOIN leads.roles r ON r.id = e.role_id AND r.code = 'field_support'
         LEFT JOIN leads.complaint_assignments a ON a.engineer_id = e.id AND a.is_current
         LEFT JOIN leads.complaints c ON c.id = a.complaint_id AND c.status IN ('assigned', 'in_progress', 'pending')
        WHERE e.company_id = $1 AND e.is_active
        GROUP BY e.id ORDER BY active_jobs, e.name LIMIT 200`,
      [actor.companyId],
    );
  }

  async getComplaint(actor: Principal, id: string, db: Db = this.sql) {
    const c = await loadComplaint(db, actor.companyId, id);
    assertCanSeeComplaint(actor, c);
    return complaintDetail(db, actor.companyId, id);
  }

  /**
   * The customer rates the finished service (1-5 stars and a few lines). On a resolved complaint this
   * sends the closing OTP to their WhatsApp (`otp` says whether it went out); on a closed one it
   * only changes the review.
   */
  async saveFeedback(actor: Principal, id: string, dto: ComplaintFeedbackDto) {
    const otp = await this.closure.rateAsCustomer(actor, id, dto.rating, dto.comment);
    return { ...(await this.getComplaint(actor, id)), otp };
  }

  /** Only a signed-in customer can raise a complaint, for one of their own registered products. */
  /** A retried request with the same Idempotency-Key returns the complaint created the first time. */
  async createComplaint(actor: Principal, dto: CreateComplaintDto, idempotencyKey?: string) {
    if (actor.role !== "customer" || !actor.customerId) throw new ForbiddenException("Only customers can raise a complaint");
    const key = checkIdempotencyKey(idempotencyKey);
    for (const key of [...(dto.photos ?? []), ...(dto.warrantyProofKey ? [dto.warrantyProofKey] : [])]) if (!key.startsWith(`${actor.companyId}/`)) throw new BadRequestException("A file key is not valid");
    const out = await this.sql.tx(async (db) => {
      const replay = await findIdempotent(db, "complaints", "customer_id", actor.customerId!, key);
      if (replay) return { id: replay, complaintNo: "", mobile: "", sellerId: null, replayed: true };
      const product = await db.one<any>(`SELECT p.*, c.address, c.mobile, c.name AS customer_name FROM leads.customer_products p JOIN leads.customers c ON c.id = p.customer_id WHERE p.id = $1 AND p.customer_id = $2`, [dto.customerProductId, actor.customerId]);
      if (!product) throw new BadRequestException("That product is not registered to you");
      this.assertServiceable(product);
      if (!categoryFitsProduct(dto.category, product.category)) throw new BadRequestException(`This issue category does not apply to a ${product.category}`);
      const address = dto.serviceAddress ?? product.address;
      if (!address) throw new BadRequestException("A service address is required");
      const no = await db.one<{ n: string }>(`SELECT leads.next_doc_no($1, 'CMP') AS n`, [actor.companyId]);
      const row = await db.one<{ id: string }>(
        `INSERT INTO leads.complaints (id, company_id, complaint_no, customer_id, customer_product_id, category, description, photos, warranty_proof_key, service_address, contact, status)
         VALUES (${NEW_ID}, $1, $2, $3, $4, $5, $6, $7::jsonb, $8, $9, $10, 'open') RETURNING id`,
        [actor.companyId, no!.n, actor.customerId, dto.customerProductId, dto.category, dto.description, JSON.stringify(dto.photos ?? []), dto.warrantyProofKey ?? null, address, dto.contact ?? product.mobile],
      );
      await rememberIdempotent(db, "complaints", row!.id, key);
      await logComplaintStatus(db, actor, { id: row!.id, companyId: actor.companyId }, null, "open", "Complaint registered");
      await this.audit.log(actor, "complaint.created", "complaint", row!.id, null, { complaintNo: no!.n, category: dto.category, customerProductId: dto.customerProductId }, null, db);
      return { id: row!.id, complaintNo: no!.n, mobile: product.mobile as string, sellerId: product.distributorId as string | null, replayed: false };
    });
    if (!out.replayed) {
      await this.whatsapp.notify({ companyId: actor.companyId, event: "complaint_registered", mobile: out.mobile, userId: actor.id, title: "Complaint registered", body: out.complaintNo, params: [out.complaintNo], entity: "complaint", entityId: out.id });
      const news = { title: `New complaint: ${out.complaintNo}`, body: `${dto.category} · ${dto.description.slice(0, 80)}`, entity: "complaint", entityId: out.id };
      await this.whatsapp.notifySupportManagers(actor.companyId, { ...news, event: "complaint_registered" });
      await this.whatsapp.notifyAdmins(actor.companyId, news);
      // The distributor or dealer who sold the product, if they have a login.
      const seller = out.sellerId ? await this.sql.one<{ userId: string | null }>(`SELECT user_id FROM leads.distributors WHERE id = $1 AND is_active`, [out.sellerId]) : null;
      await this.whatsapp.notifyUsers([seller?.userId ?? ""], { ...news, title: `New complaint from your customer: ${out.complaintNo}`, companyId: actor.companyId, event: "complaint_registered" });
    }
    return this.getComplaint(actor, out.id);
  }

  /**
   * A distributor or dealer raises a complaint for their customer (or for their own stock, with their
   * own details). The customer is found by mobile number or added; the product by model and serial
   * number. The rating request and the closing OTP go to that mobile number.
   */
  async createForCustomer(actor: Principal, dto: CreateCustomerComplaintDto, idempotencyKey?: string) {
    if (actor.role !== "distributor" || !actor.distributorId) throw new ForbiddenException("Only a distributor or dealer can raise a complaint for a customer");
    const { companyId, distributorId } = actor;
    const key = checkIdempotencyKey(idempotencyKey);
    const mobile = this.accounts.mobile(dto.customerMobile);
    if (!categoryFitsProduct(dto.category, dto.productCategory)) throw new BadRequestException(`This issue category does not apply to a ${dto.productCategory}`);
    if (dto.purchaseDate && dto.purchaseDate > todayIst()) throw new BadRequestException("The purchase date cannot be in the future");
    for (const k of dto.photos ?? []) if (!k.startsWith(`${companyId}/`)) throw new BadRequestException("A file key is not valid");
    const out = await guarded(
      () =>
        this.sql.tx(async (db) => {
          const replay = await findIdempotent(db, "complaints", "distributor_id", distributorId, key);
          if (replay) return { id: replay, complaintNo: "", customerUserId: null, replayed: true };
          const customer =
            (await db.one<{ id: string; userId: string | null }>(`SELECT id, user_id FROM leads.customers WHERE company_id = $1 AND mobile = $2 FOR UPDATE`, [companyId, mobile])) ??
            (await db.one<{ id: string; userId: string | null }>(
              `INSERT INTO leads.customers (id, company_id, name, mobile, mobile_verified, address, city, state, pin) VALUES (${NEW_ID}, $1, $2, $3, false, $4, $5, $6, $7) RETURNING id, user_id`,
              [companyId, dto.customerName, mobile, dto.serviceAddress, dto.city ?? null, dto.state ?? null, dto.pin ?? null],
            ))!;
          const known = await db.one<{ id: string; customerId: string; category: string } & WarrantyFields>(`SELECT id, customer_id, category, warranty_status, warranty_end_date, warranty_reason FROM leads.customer_products WHERE company_id = $1 AND model = $2 AND serial_no = $3`, [companyId, dto.model, dto.serialNo]);
          if (known && known.customerId !== customer.id) throw new ConflictException("This product (model and serial number) is registered to a different mobile number. Use that customer's number, or contact support.");
          if (known && known.category !== dto.productCategory) throw new BadRequestException(`This product is registered as a ${known.category}`);
          if (known) this.assertServiceable(known);
          const productId =
            known?.id ??
            (await db.one<{ id: string }>(
              `INSERT INTO leads.customer_products (id, company_id, customer_id, category, model, serial_no, purchase_date, distributor_id) VALUES (${NEW_ID}, $1, $2, $3, $4, $5, $6, $7) RETURNING id`,
              [companyId, customer.id, dto.productCategory, dto.model, dto.serialNo, dto.purchaseDate ?? null, distributorId],
            ))!.id;
          const no = (await db.one<{ n: string }>(`SELECT leads.next_doc_no($1, 'CMP') AS n`, [companyId]))!.n;
          const row = await db.one<{ id: string }>(
            `INSERT INTO leads.complaints (id, company_id, complaint_no, customer_id, customer_product_id, category, description, photos, service_address, contact, status, distributor_id)
             VALUES (${NEW_ID}, $1, $2, $3, $4, $5, $6, $7::jsonb, $8, $9, 'open', $10) RETURNING id`,
            [companyId, no, customer.id, productId, dto.category, dto.description, JSON.stringify(dto.photos ?? []), dto.serviceAddress, dto.contact ?? mobile, distributorId],
          );
          await rememberIdempotent(db, "complaints", row!.id, key);
          await logComplaintStatus(db, actor, { id: row!.id, companyId }, null, "open", `Raised by ${actor.name} for the customer`);
          await this.audit.log(actor, "complaint.created", "complaint", row!.id, null, { complaintNo: no, category: dto.category, customerProductId: productId, distributorId }, null, db);
          return { id: row!.id, complaintNo: no, customerUserId: customer.userId, replayed: false };
        }),
      "This customer or product was just added by someone else. Try again.",
    );
    if (!out.replayed) {
      const about = { companyId, event: "complaint_registered" as const, entity: "complaint", entityId: out.id };
      await this.whatsapp.notify({ ...about, mobile, userId: out.customerUserId, title: "Complaint registered", body: out.complaintNo, params: [out.complaintNo] });
      await this.whatsapp.notifySupportManagers(companyId, { ...about, title: `New complaint: ${out.complaintNo}`, body: `Raised by ${actor.name}. Assign an engineer.` });
    }
    return this.getComplaint(actor, out.id);
  }
}
