import { createHmac, timingSafeEqual } from "node:crypto";
import { BadRequestException, ConflictException, ForbiddenException, HttpException, HttpStatus, Injectable, Logger, NotFoundException } from "@nestjs/common";
import { Cron, CronExpression } from "@nestjs/schedule";
import { generateOtp, hashOtp, otpPolicy, otpUsable } from "../../../common/eco/otp";
import { JobsService } from "../../../common/jobs/jobs.service";
import { type Db, SqlService } from "../../../database/sql/sql.service";
import { type AuditActor, AuditService } from "../../audit/application/audit.service";
import { WhatsAppService } from "../../notifications/application/whatsapp.service";
import { enabledModules, moduleDisabled } from "../../platform/domain/company-modules";
import { can, type Principal } from "../../rbac/domain/principal";
import { NEW_ID } from "../../users-employees/application/account.service";
import { autoCloseAt, autoCloseDays, ratingGiven } from "../domain/complaint-state";
import { assertCanSeeComplaint, type ComplaintRow, isComplaintPartner, loadComplaint, logComplaintStatus } from "./complaint-ledger";

const MAX_RATING_REQUESTS_PER_HOUR = 5;

/** What the customer is told about the code after rating. */
export interface OtpNotice {
  sent: boolean;
  message: string;
  expiresInMinutes?: number;
}

/**
 * Closing a complaint: resolved -> the customer rates the service -> the OTP goes to the customer's
 * WhatsApp at once -> the customer tells it to the engineer, distributor or dealer, who enters it ->
 * closed (ServiceService.verifyOtp / close). The rating is given in the customer app, or on the web
 * page behind the link sent by WhatsApp for customers without the app. When the customer rated but
 * the OTP is never entered, the complaint closes by itself after COMPLAINT_AUTO_CLOSE_DAYS (2).
 */
@Injectable()
export class ComplaintClosureService {
  private readonly logger = new Logger(ComplaintClosureService.name);
  private closing = false;
  private readonly policy = otpPolicy();
  private readonly secret = process.env.JWT_SECRET || "development-only-secret";

  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
    private readonly whatsapp: WhatsAppService,
    private readonly jobs: JobsService,
  ) {}

  /** Who may work on this complaint: support managers, its engineer, and its distributor or dealer. */
  assertHandler(actor: Principal, c: ComplaintRow): void {
    assertCanSeeComplaint(actor, c);
    if (can(actor, "complaints.assign") || isComplaintPartner(actor, c)) return;
    if (!actor.employeeId || c.engineerId !== actor.employeeId) throw new ForbiddenException("This complaint is not assigned to you");
  }

  /** The customer does not need the service any more: its engineer, the distributor or dealer, and the support managers hear it. */
  async notifyCancelled(c: ComplaintRow, reason: string): Promise<void> {
    const note = { event: "complaint_cancelled" as const, title: `Complaint cancelled: ${c.complaintNo}`, body: `${c.customerName} · ${reason.slice(0, 80)}`, entity: "complaint", entityId: c.id };
    const partners = await this.sql.all<{ userId: string }>(`SELECT user_id FROM leads.distributors WHERE id = ANY($1::text[]) AND is_active AND user_id IS NOT NULL`, [[c.distributorId, c.sellerId].filter(Boolean)]);
    await this.whatsapp.notifyUsers([c.engineerUserId ?? "", ...partners.map((p) => p.userId)], { ...note, companyId: c.companyId });
    await this.whatsapp.notifySupportManagers(c.companyId, note);
  }

  // -------------------------------------------------------------- rating link
  /** The link's secret part. It needs no storage, stays the same when sent again, and changes when the complaint is reopened. */
  private signature(c: Pick<ComplaintRow, "id" | "reopenCount">): string {
    return createHmac("sha256", this.secret).update(`complaint-rating:${c.id}:${Number(c.reopenCount) || 0}`).digest("base64url").slice(0, 32);
  }

  ratingToken(c: Pick<ComplaintRow, "id" | "reopenCount">): string {
    return `${c.id}.${this.signature(c)}`;
  }

  private ratingUrl(c: ComplaintRow): string | null {
    const base = (process.env.DASHBOARD_URL || (process.env.CORS_ORIGINS ?? "").split(",")[0] || "").trim().replace(/\/+$/, "");
    return base ? `${base}/rate/${this.ratingToken(c)}` : null;
  }

  private async byToken(db: Db, token: string, lock = false): Promise<ComplaintRow> {
    const invalid = new NotFoundException("This rating link is not valid any more. Ask for a new one.");
    const [id, signature] = token.split(".");
    const owner = id && signature ? await db.one<{ companyId: string }>(`SELECT company_id FROM leads.complaints WHERE id = $1`, [id]) : null;
    if (!owner) throw invalid;
    const c = await loadComplaint(db, owner.companyId, id, lock);
    const expected = Buffer.from(this.signature(c));
    const given = Buffer.from(signature);
    if (given.length !== expected.length || !timingSafeEqual(given, expected)) throw invalid;
    return c;
  }

  /**
   * Asks the customer to rate the finished service: WhatsApp with the link, plus the app when they use it.
   * With `wait`, false means it could not be delivered; without, it is sent in the background.
   */
  async askForRating(c: ComplaintRow, wait = false): Promise<boolean> {
    const sent = await this.whatsapp.notify({
      companyId: c.companyId,
      event: "complaint_rating_request",
      mobile: c.customerMobile,
      userId: c.customerUserId,
      title: `Rate the service: ${c.complaintNo}`,
      body: "The service is done. Give your rating to receive the OTP that closes the complaint.",
      params: [c.customerName, c.complaintNo, this.ratingUrl(c) ?? "the customer app"],
      entity: "complaint",
      entityId: c.id,
      wait,
    });
    return sent.status === "sent" || sent.status === "queued";
  }

  /** The engineer, support, distributor or dealer sends the rating request again. */
  async requestRating(actor: Principal, id: string) {
    const c = await loadComplaint(this.sql, actor.companyId, id);
    this.assertHandler(actor, c);
    if (c.status !== "resolved") throw new ConflictException("The rating is asked for once the service report marks the complaint resolved");
    if (ratingGiven(c)) throw new ConflictException("The customer has already rated this service. Enter their OTP to close it.");
    const recent = await this.sql.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.whatsapp_logs WHERE event = 'complaint_rating_request' AND entity_id = $1 AND created_at > now() - interval '1 hour'`, [id]);
    if ((recent?.n ?? 0) >= MAX_RATING_REQUESTS_PER_HOUR) throw new HttpException("The rating request was already sent several times in the last hour. Try again later.", HttpStatus.TOO_MANY_REQUESTS);
    if (!(await this.askForRating(c, true))) throw new HttpException("The rating request could not be delivered to the customer's WhatsApp. Try again.", HttpStatus.BAD_GATEWAY);
    await this.audit.log(actor, "complaint.rating_requested", "complaint", id);
    return { sent: true };
  }

  // ------------------------------------------------------------------- rating
  /** The signed-in customer rates their complaint. On a closed one it only changes the review. */
  async rateAsCustomer(actor: Principal, id: string, rating: number, comment?: string): Promise<OtpNotice | null> {
    if (actor.role !== "customer" || !actor.customerId) throw new ForbiddenException("Only the customer can review a complaint");
    return this.saveRating(actor, rating, comment, true, async (db) => {
      const c = await loadComplaint(db, actor.companyId, id, true);
      assertCanSeeComplaint(actor, c);
      return c;
    });
  }

  /** The customer rates through the link, without signing in. */
  async rateByLink(token: string, rating: number, comment?: string, ip?: string) {
    const c = await this.byToken(this.sql, token);
    await this.assertServiceOn(c.companyId);
    const otp = await this.saveRating({ id: null, role: "customer", companyId: c.companyId, ip }, rating, comment, false, (db) => this.byToken(db, token, true));
    return { ...(await this.publicView(token)), otp };
  }

  private async saveRating(actor: AuditActor, rating: number, comment: string | undefined, editClosed: boolean, load: (db: Db) => Promise<ComplaintRow>): Promise<OtpNotice | null> {
    const text = comment?.trim() || null;
    const { c, first } = await this.sql.tx(async (db) => {
      const c = await load(db);
      if (c.status === "closed" && !editClosed) throw new ConflictException("This complaint is already closed");
      if (c.status !== "resolved" && c.status !== "closed") throw new ConflictException("You can rate the service after the work is done");
      await db.exec(`UPDATE leads.complaints SET feedback_rating = $2, feedback_comment = $3, feedback_at = now() WHERE id = $1`, [c.id, rating, text]);
      const before = c.feedbackRating == null ? null : { feedbackRating: c.feedbackRating, feedbackComment: c.feedbackComment };
      await this.audit.log(actor, "complaint.feedback", "complaint", c.id, before, { feedbackRating: rating, feedbackComment: text }, null, db);
      return { c, first: !ratingGiven(c) };
    });
    if (c.status !== "resolved") return null;
    // Rated: the code goes out at once. The rating stays saved even when it cannot be sent now.
    let notice: OtpNotice;
    try {
      const sent = await this.sendOtp(c.companyId, c.id, actor, { keepLive: true });
      notice = { sent: true, expiresInMinutes: sent.expiresInMinutes, message: "An OTP was sent to your WhatsApp. Tell it to the service engineer or your dealer to close the complaint." };
    } catch (error) {
      if (!(error instanceof HttpException)) throw error;
      notice = { sent: false, message: error.message };
    }
    if (first) await this.tellHandlers(c, rating);
    return notice;
  }

  /** The engineer and the distributor or dealer hear that the customer has rated and gets the OTP. */
  private async tellHandlers(c: ComplaintRow, rating: number) {
    const partners = await this.sql.all<{ userId: string }>(`SELECT user_id FROM leads.distributors WHERE id = ANY($1::text[]) AND user_id IS NOT NULL AND portal_access`, [[c.distributorId, c.sellerId].filter(Boolean)]);
    await this.whatsapp.notifyUsers([c.engineerUserId ?? "", ...partners.map((p) => p.userId)], {
      companyId: c.companyId,
      event: "complaint_rated",
      title: `${c.complaintNo}: customer rated ${rating}/5`,
      body: "Ask the customer for the OTP they received on WhatsApp and enter it to close the complaint.",
      entity: "complaint",
      entityId: c.id,
    });
  }

  // ---------------------------------------------------------------------- OTP
  /**
   * Creates a single-use code for a resolved and rated complaint and sends it to the customer by
   * WhatsApp. The code is stored only as a bcrypt hash and is never returned by the API. At most
   * OTP_MAX_SENDS_PER_HOUR codes an hour per complaint; a new code replaces the previous one, except
   * with `keepLive`, where a code that can still be used is kept.
   */
  async sendOtp(companyId: string, id: string, actor: AuditActor, options: { keepLive?: boolean; check?: (c: ComplaintRow) => void } = {}) {
    const p = this.policy;
    const otp = generateOtp(p.length);
    const otpHash = await hashOtp(otp, p.bcryptRounds);
    const out = await this.sql.tx(async (db) => {
      const c = await loadComplaint(db, companyId, id, true);
      options.check?.(c);
      if (c.status !== "resolved") throw new ConflictException("The OTP can be requested only after the service report marks the complaint resolved");
      if (!ratingGiven(c)) throw new ConflictException("The customer must rate the service first. The OTP is sent as soon as they do.");
      if (options.keepLive) {
        const live = await db.one<any>(`SELECT * FROM leads.otp_verifications WHERE complaint_id = $1 AND verified_at IS NULL AND invalidated_at IS NULL`, [id]);
        if (live && otpUsable(live) === "ok") return { c, otpId: null, expiresAt: live.expiresAt as Date };
      }
      const recent = await db.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.otp_verifications WHERE complaint_id = $1 AND created_at > now() - interval '1 hour'`, [id]);
      const sends = (recent?.n ?? 0) + 1;
      if (sends > p.maxSendsPerHour) throw new HttpException(`The OTP was already sent ${p.maxSendsPerHour} times in the last hour. Try again later.`, HttpStatus.TOO_MANY_REQUESTS);
      await db.exec(`UPDATE leads.otp_verifications SET invalidated_at = now() WHERE complaint_id = $1 AND verified_at IS NULL AND invalidated_at IS NULL`, [id]);
      const row = await db.one<{ id: string; expiresAt: Date }>(
        `INSERT INTO leads.otp_verifications (id, company_id, complaint_id, otp_hash, expires_at, max_attempts, sent_count, requested_by)
         VALUES (${NEW_ID}, $1, $2, $3, now() + ($4::double precision * interval '1 minute'), $5, $6, $7) RETURNING id, expires_at`,
        [companyId, id, otpHash, p.ttlMinutes, p.maxAttempts, sends, actor.id],
      );
      await this.audit.log(actor, "complaint.otp_sent", "complaint", id, null, { otpId: row!.id, sendsLastHour: sends }, null, db);
      return { c, otpId: row!.id, expiresAt: row!.expiresAt };
    });
    if (out.otpId) {
      const sent = await this.whatsapp.notify({ companyId, event: "service_otp", mobile: out.c.customerMobile, otp, entity: "complaint", entityId: id });
      const status = sent.status === "sent" ? "sent" : "failed";
      await this.sql.exec(`UPDATE leads.otp_verifications SET delivery_status = $2 WHERE id = $1`, [out.otpId, status]);
      if (status === "failed") throw new HttpException("The OTP could not be delivered to the customer's WhatsApp. Try again.", HttpStatus.BAD_GATEWAY);
    }
    const minutesLeft = Math.max(1, Math.round((new Date(out.expiresAt).getTime() - Date.now()) / 60_000));
    return { sent: true, expiresAt: out.expiresAt, expiresInMinutes: minutesLeft, deliveryStatus: "sent" };
  }

  // --------------------------------------------------------------- auto-close
  /**
   * Closes complaints the customer rated but gave no OTP for within COMPLAINT_AUTO_CLOSE_DAYS of the
   * rating. A complaint that was never rated stays open: the rating is always required.
   */
  @Cron(CronExpression.EVERY_10_MINUTES)
  async closeUnanswered(): Promise<number> {
    const days = autoCloseDays();
    if (this.closing || days <= 0) return 0;
    this.closing = true;
    try {
      return (await this.jobs.onOneServer("complaint-auto-close", 600, () => this.closeRated(days))) ?? 0;
    } catch (error) {
      this.logger.error(`auto-close job failed: ${(error as Error).message}`);
      return 0;
    } finally {
      this.closing = false;
    }
  }

  private async closeRated(days: number): Promise<number> {
    let closed = 0;
    const due = await this.sql.all<{ id: string; companyId: string }>(
      `SELECT id, company_id FROM leads.complaints
        WHERE status = 'resolved' AND feedback_rating IS NOT NULL AND feedback_at >= resolved_at AND feedback_at <= now() - ($1::double precision * interval '1 day')
        ORDER BY feedback_at LIMIT 200`,
      [days],
    );
    for (const { id, companyId } of due) {
      try {
        if (await this.autoClose(companyId, id, days)) closed++;
      } catch (error) {
        this.logger.error(`auto-close of complaint ${id} failed: ${(error as Error).message}`);
      }
    }
    return closed;
  }

  private async autoClose(companyId: string, id: string, days: number): Promise<boolean> {
    const reason = `Closed automatically: rated, but no OTP was given within ${days} day${days === 1 ? "" : "s"}`;
    const c = await this.sql.tx(async (db) => {
      const c = await loadComplaint(db, companyId, id, true);
      // Checked again under the lock: it may have been closed, reopened or rated again meanwhile.
      const due = autoCloseAt(c);
      if (!due || due.getTime() > Date.now()) return null;
      await db.exec(`UPDATE leads.complaints SET status = 'closed', closed_at = now() WHERE id = $1`, [id]);
      await db.exec(`UPDATE leads.otp_verifications SET invalidated_at = now() WHERE complaint_id = $1 AND invalidated_at IS NULL`, [id]);
      await logComplaintStatus(db, { id: null }, c, c.status, "closed", reason);
      await this.audit.log({ id: null, role: "system", companyId }, "complaint.auto_closed", "complaint", id, { status: c.status }, { status: "closed" }, reason, db);
      return c;
    });
    if (!c) return false;
    await this.whatsapp.notify({ companyId, event: "complaint_closed", mobile: c.customerMobile, userId: c.customerUserId, title: `Complaint ${c.complaintNo}`, body: "Status: closed automatically. Reopen it in the app if the problem is back.", params: [c.customerName, c.complaintNo, "closed"], entity: "complaint", entityId: id });
    return true;
  }

  // -------------------------------------------------------------- public page
  /** What the rating page shows: enough to recognise the job, no phone number or address. */
  async publicView(token: string) {
    const c = await this.byToken(this.sql, token);
    await this.assertServiceOn(c.companyId);
    const x = await this.sql.one<any>(
      `SELECT co.name AS company_name, cp.category AS product_category, cp.model, en.name AS engineer_name
         FROM leads.complaints c JOIN leads.companies co ON co.id = c.company_id JOIN leads.customer_products cp ON cp.id = c.customer_product_id
         LEFT JOIN leads.complaint_assignments a ON a.complaint_id = c.id AND a.is_current LEFT JOIN leads.employees en ON en.id = a.engineer_id
        WHERE c.id = $1`,
      [c.id],
    );
    const rated = ratingGiven(c);
    return { complaintNo: c.complaintNo, status: c.status, category: c.category, ...x, rated, rating: rated ? c.feedbackRating : null, autoCloseAt: autoCloseAt(c) };
  }

  async resendOtpByLink(token: string, ip?: string) {
    const c = await this.byToken(this.sql, token);
    await this.assertServiceOn(c.companyId);
    return this.sendOtp(c.companyId, c.id, { id: null, role: "customer", companyId: c.companyId, ip });
  }

  private async assertServiceOn(companyId: string) {
    const company = await this.sql.one<{ status: string; disabledModules: string[] | null; industry: string | null }>(`SELECT status, disabled_modules, industry FROM leads.companies WHERE id = $1`, [companyId]);
    if (company?.status !== "active") throw new BadRequestException("This company is not active");
    if (!enabledModules(company.disabledModules, company.industry).includes("service")) throw moduleDisabled("service");
  }
}
