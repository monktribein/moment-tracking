import { BadRequestException, ConflictException, ForbiddenException, Injectable, Logger } from "@nestjs/common";
import { verifyNobody, verifyPassword } from "../../../common/auth/password";
import { SqlService } from "../../../database/sql/sql.service";
import { AuditService } from "../../audit/application/audit.service";
import { RbacService, type UserRow } from "../../rbac/application/rbac.service";
import type { Principal } from "../../rbac/domain/principal";
import { PrivateStorageService } from "../../uploads/application/private-storage.service";
import { EXPIRED_STAGE } from "../domain/warranty";
import type { UpdateMyProfileDto } from "../presentation/customers.dto";
import { ComplaintClosureService } from "./complaint-closure.service";
import { type ComplaintRow, DELETED_MOBILE, loadComplaint, logComplaintStatus, stopWork } from "./complaint-ledger";

const DELETED_NAME = "Deleted customer";
const REMOVED = "Removed";
const REASON = "The customer deleted their account";

/** Stands in for a mobile number (it must be unique). Letters only, so it can never be read as a real number. */
const formerMobile = (id: string): string => DELETED_MOBILE + id.replace(/\d/g, (d) => "ghijklmnop"[Number(d)]);

/** What customers do with their own account: change their details, and delete it. */
@Injectable()
export class CustomerAccountService {
  private readonly logger = new Logger(CustomerAccountService.name);

  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
    private readonly rbac: RbacService,
    private readonly closure: ComplaintClosureService,
    private readonly storage: PrivateStorageService,
  ) {}

  /** Only what is sent changes; an empty text clears it. The mobile number is the verified sign-in and stays. */
  async update(actor: Principal, dto: UpdateMyProfileDto): Promise<void> {
    if (!actor.customerId) throw new ForbiddenException("This login is not a customer account");
    await this.sql.tx(async (db) => {
      const before = (await db.one<Record<string, string | null>>(`SELECT name, email, address, city, state, pin FROM leads.customers WHERE id = $1 FOR UPDATE`, [actor.customerId]))!;
      const after = { ...before };
      for (const key of ["name", "email", "address", "city", "state", "pin"] as const) if (dto[key] !== undefined) after[key] = dto[key] || null;
      const email = (after.email ?? "").toLowerCase();
      // An email can be used to sign in, so two accounts must not share one.
      if (email && email !== (before.email ?? "").toLowerCase() && (await db.one(`SELECT 1 FROM leads.lead_users WHERE lower(email) = $1 AND id <> $2`, [email, actor.id]))) throw new ConflictException("This email is used by another account");
      await db.exec(`UPDATE leads.customers SET name = $2, email = $3, address = $4, city = $5, state = $6, pin = $7 WHERE id = $1`, [actor.customerId, after.name, after.email, after.address, after.city, after.state, after.pin]);
      await db.exec(`UPDATE leads.lead_users SET name = $2, email = $3 WHERE id = $1`, [actor.id, after.name, email]);
      await this.audit.log(actor, "customer.profile_updated", "customer", actor.customerId, before, after, null, db);
    });
  }

  /** From the app: the signed-in customer confirms with their password. */
  async deleteOwn(actor: Principal, password: string) {
    const user = await this.rbac.userRowById(actor.id);
    if (!(await verifyPassword(password, user?.passwordHash))) throw new BadRequestException("The password is incorrect");
    return this.remove(actor);
  }

  /** From the web page, for someone who no longer has the app: mobile number and password. */
  async deleteByLogin(mobile: string, password: string) {
    const wrong = new BadRequestException("The mobile number or password is incorrect");
    const user: UserRow | undefined = mobile.includes("@") ? undefined : (await this.rbac.userRowByLogin(mobile))[0];
    if (!user?.passwordHash || !user.customerId || user.roleCode !== "customer") {
      await verifyNobody(password);
      throw wrong;
    }
    if (!(await verifyPassword(password, user.passwordHash))) throw wrong;
    return this.remove(await this.rbac.principalFromRow(user));
  }

  /**
   * Deletes the account. Name, mobile number, email, address, messages, uploaded pictures and products
   * without a complaint go; open complaints end. Finished service work stays as the company's record,
   * without who it was for. The mobile number and the serial numbers can be registered again.
   */
  private async remove(actor: Principal): Promise<{ deleted: true }> {
    const customerId = actor.customerId;
    if (!customerId) throw new ForbiddenException("This login is not a customer account");
    const { cancelled, files } = await this.sql.tx(async (db) => {
      const me = (await db.one<{ mobile: string }>(`SELECT mobile FROM leads.customers WHERE id = $1 FOR UPDATE`, [customerId]))!;
      const open = await db.all<{ id: string }>(`SELECT id FROM leads.complaints WHERE customer_id = $1 AND status NOT IN ('closed', 'cancelled') ORDER BY id`, [customerId]);
      const cancelled: ComplaintRow[] = [];
      for (const { id } of open) {
        const c = await loadComplaint(db, actor.companyId, id, true);
        if (c.status === "closed" || c.status === "cancelled") continue;
        // The work was finished: that complaint closes. The others are cancelled.
        const to = c.status === "resolved" ? "closed" : "cancelled";
        await stopWork(db, id);
        await db.exec(`UPDATE leads.complaints SET status = $2, closed_at = ${to === "closed" ? "now()" : "NULL"} WHERE id = $1`, [id, to]);
        await logComplaintStatus(db, actor, c, c.status, to, REASON);
        if (to === "cancelled") cancelled.push({ ...c, customerName: DELETED_NAME });
      }
      const files = await db.all<{ key: string }>(
        `SELECT proof_key AS key FROM leads.customer_products WHERE customer_id = $1 AND proof_key IS NOT NULL
         UNION SELECT warranty_proof_key FROM leads.complaints WHERE customer_id = $1 AND warranty_proof_key IS NOT NULL
         UNION SELECT jsonb_array_elements_text(photos) FROM leads.complaints WHERE customer_id = $1`,
        [customerId],
      );
      await db.exec(`UPDATE leads.complaints SET contact = $2, service_address = $2, photos = '[]'::jsonb, warranty_proof_key = NULL WHERE customer_id = $1`, [customerId, REMOVED]);
      await db.exec(`DELETE FROM leads.customer_products p WHERE p.customer_id = $1 AND NOT EXISTS (SELECT 1 FROM leads.complaints c WHERE c.customer_product_id = p.id)`, [customerId]);
      // The next owner can register the same serial number; no more warranty reminders for this one.
      await db.exec(`UPDATE leads.customer_products SET serial_no = serial_no || ' (deleted ' || right(id, 6) || ')', proof_key = NULL, warranty_reminder_stage = $2 WHERE customer_id = $1`, [customerId, EXPIRED_STAGE]);
      await db.exec(`DELETE FROM leads.push_devices WHERE user_id = $1`, [actor.id]);
      await db.exec(`DELETE FROM leads.notifications WHERE user_id = $1`, [actor.id]);
      await db.exec(`DELETE FROM leads.whatsapp_logs WHERE company_id = $1 AND right(recipient, 10) = $2`, [actor.companyId, me.mobile]);
      await db.exec(`DELETE FROM leads.mobile_otps WHERE company_id = $1 AND mobile = $2`, [actor.companyId, me.mobile]);
      const mobile = formerMobile(customerId);
      await db.exec(`UPDATE leads.customers SET name = $2, mobile = $3, mobile_verified = false, email = NULL, address = NULL, city = NULL, state = NULL, pin = NULL WHERE id = $1`, [customerId, DELETED_NAME, mobile]);
      // The row stays because the complaint history points to it; nobody can sign in with it.
      await db.exec(`UPDATE leads.lead_users SET name = $2, phone = $3, email = '', password_hash = '', is_active = false, status = 'suspended', token_version = token_version + 1 WHERE id = $1`, [actor.id, DELETED_NAME, mobile]);
      await this.audit.log(actor, "customer.account_deleted", "customer", customerId, null, { complaintsEnded: open.length }, null, db);
      return { cancelled, files };
    });
    // Only pictures this customer uploaded themselves: <company>/<scope>/<uploader>/...
    for (const { key } of files) {
      if (key.split("/")[2] !== actor.id) continue;
      await this.storage.remove(key).catch((error: unknown) => this.logger.warn(`A file of a deleted customer account is still stored (${key}): ${(error as Error).message}`));
    }
    for (const c of cancelled) await this.closure.notifyCancelled(c, REASON);
    return { deleted: true };
  }
}
