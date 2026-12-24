import { BadGatewayException, BadRequestException, HttpException, HttpStatus, Injectable, ServiceUnavailableException } from "@nestjs/common";
import { generateOtp, hashOtp, matchesOtp, otpPolicy, otpUsable } from "../../../common/eco/otp";
import { SqlService } from "../../../database/sql/sql.service";
import { WhatsAppService } from "../../notifications/application/whatsapp.service";

/** visit: the customer reads the code out to the agent. review: the customer types it in their own app. One never works as the other. */
export type LeadOtpPurpose = "visit" | "review";

/** The apps have six boxes, whatever OTP_LENGTH says for the other codes. */
const LEAD_OTP_LENGTH = 6;
export const LEAD_OTP_RESEND_SECONDS = 30;
/** Codes one phone can get in an hour over all leads (an owner may have several shops). */
const MAX_PER_PHONE_PER_HOUR = 10;

const EVENTS = { visit: "lead_visit_otp", review: "lead_review_otp" } as const;

/** One-time codes sent to a lead's customer. Hash only, tied to one lead, one purpose and the person who asked. */
@Injectable()
export class LeadOtpService {
  private readonly policy = otpPolicy();

  constructor(
    private readonly sql: SqlService,
    private readonly whatsapp: WhatsAppService,
  ) {}

  /** Sends a new code to the customer's WhatsApp; an earlier one stops working. */
  async send(input: { companyId: string; leadId: string; purpose: LeadOtpPurpose; mobile: string; userId: string }): Promise<{ sent: true; resendAfterSeconds: number }> {
    if (!this.whatsapp.delivers) throw new ServiceUnavailableException("WhatsApp messages are not set up on the server yet, so the OTP cannot be sent.");
    const { companyId, leadId, purpose, mobile, userId } = input;
    const p = this.policy;
    const otp = generateOtp(LEAD_OTP_LENGTH);
    const otpHash = await hashOtp(otp, p.bcryptRounds);
    const id = await this.sql.tx(async (db) => {
      // One at a time per lead, so two taps cannot both pass the limits.
      await db.one(`SELECT 1 FROM leads.leads WHERE id = $1 FOR UPDATE`, [leadId]);
      const recent = await db.one<{ forLead: number; forPhone: number; age: number | null }>(
        `SELECT count(*) FILTER (WHERE lead_id = $1 AND purpose = $2 AND delivery_status <> 'failed')::int AS for_lead,
                count(*) FILTER (WHERE mobile = $3)::int AS for_phone,
                extract(epoch FROM now() - max(created_at) FILTER (WHERE lead_id = $1 AND purpose = $2 AND delivery_status <> 'failed'))::double precision AS age
           FROM leads.lead_otps WHERE (lead_id = $1 OR mobile = $3) AND created_at > now() - interval '1 hour'`,
        [leadId, purpose, mobile],
      );
      const wait = recent?.age == null ? 0 : Math.ceil(LEAD_OTP_RESEND_SECONDS - recent.age);
      if (wait > 0) throw new HttpException(`An OTP was just sent. You can send it again in ${wait} seconds.`, HttpStatus.TOO_MANY_REQUESTS);
      if ((recent?.forLead ?? 0) >= p.maxSendsPerHour || (recent?.forPhone ?? 0) >= MAX_PER_PHONE_PER_HOUR)
        throw new HttpException("Too many OTPs were sent to this phone. Try again in an hour.", HttpStatus.TOO_MANY_REQUESTS);
      await db.exec(`UPDATE leads.lead_otps SET invalidated_at = now() WHERE lead_id = $1 AND purpose = $2 AND verified_at IS NULL AND invalidated_at IS NULL`, [leadId, purpose]);
      const row = await db.one<{ id: string }>(
        `INSERT INTO leads.lead_otps (company_id, lead_id, purpose, mobile, requested_by, otp_hash, expires_at, max_attempts)
         VALUES ($1, $2, $3, $4, $5, $6, now() + ($7::double precision * interval '1 minute'), $8) RETURNING id`,
        [companyId, leadId, purpose, mobile, userId, otpHash, p.ttlMinutes, p.maxAttempts],
      );
      return row!.id;
    });
    const delivered = (await this.whatsapp.notify({ companyId, event: EVENTS[purpose], mobile, otp, entity: "lead", entityId: leadId })).status === "sent";
    await this.sql.exec(`UPDATE leads.lead_otps SET delivery_status = $2 WHERE id = $1`, [id, delivered ? "sent" : "failed"]);
    if (!delivered) throw new BadGatewayException("The OTP could not be delivered on WhatsApp. Check the phone number and try again.");
    return { sent: true, resendAfterSeconds: LEAD_OTP_RESEND_SECONDS };
  }

  /** Accepts the right code, once. Every wrong guess counts, even though the request then fails. */
  async verify(leadId: string, purpose: LeadOtpPurpose, userId: string, otp: string): Promise<void> {
    const outcome = await this.sql.tx(async (db) => {
      const row = await db.one<any>(
        `SELECT * FROM leads.lead_otps WHERE lead_id = $1 AND purpose = $2 AND requested_by = $3 AND verified_at IS NULL AND invalidated_at IS NULL FOR UPDATE`,
        [leadId, purpose, userId],
      );
      if (!row) return { result: "none" as const, left: 0 };
      const state = otpUsable(row);
      if (state !== "ok") return { result: state, left: 0 };
      const match = await matchesOtp(otp, row.otpHash);
      await db.exec(`UPDATE leads.lead_otps SET attempts = attempts + 1, verified_at = ${match ? "now()" : "NULL"} WHERE id = $1`, [row.id]);
      return { result: match ? ("match" as const) : ("wrong" as const), left: row.maxAttempts - row.attempts - 1 };
    });
    if (outcome.result === "match") return;
    const text = {
      none: "No OTP is waiting. Send a new one.",
      expired: "This OTP has expired. Send a new one.",
      locked: "Too many wrong attempts. Send a new OTP.",
      used: "This OTP was already used. Send a new one.",
      undelivered: "The OTP could not be delivered. Send a new one.",
      wrong: outcome.left > 0 ? `That OTP is not correct. ${outcome.left} attempt${outcome.left === 1 ? "" : "s"} left.` : "That OTP is not correct. Send a new one.",
    };
    throw new BadRequestException(text[outcome.result]);
  }

  /** Whether this person had a code for this lead accepted since then. */
  async verifiedSince(leadId: string, purpose: LeadOtpPurpose, userId: string, since: Date): Promise<boolean> {
    return Boolean(await this.sql.one(`SELECT 1 AS ok FROM leads.lead_otps WHERE lead_id = $1 AND purpose = $2 AND requested_by = $3 AND verified_at >= $4 LIMIT 1`, [leadId, purpose, userId, since]));
  }
}
