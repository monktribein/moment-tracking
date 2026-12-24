import { Injectable } from "@nestjs/common";
import { type PageQueryDto, paginate, Where } from "../../../common/eco/pagination";
import { SqlService } from "../../../database/sql/sql.service";
import { AuditService } from "../../audit/application/audit.service";
import { tenDigits } from "../../notifications/application/whatsapp.service";
import type { Principal } from "../../rbac/domain/principal";
import type { LeadReview } from "../domain/lead-collection.types";
import type { SubmitVisitReviewDto } from "../presentation/dtos/lead.dto";
import { LeadOtpService } from "./lead-otp.service";
import { LeadsService } from "./leads.service";

/** One visit as the customer app shows it. */
export interface VisitReviewRow {
  id: string;
  shopName: string;
  agentName: string;
  visitedAt: string;
  minutes: number | null;
  status: "waiting" | "done";
  phoneMasked: string;
  rating: number | null;
  comment: string;
  reviewedAt: string | null;
  /** The review was confirmed with an OTP in the app; false when it was given through the WhatsApp link. */
  otpVerified: boolean;
}

/** 9876543210 -> 98••••3210 */
export const maskPhone = (phone: string): string => `${phone.slice(0, 2)}••••${phone.slice(-4)}`;

export const visitReviewRow = (id: string, shopName: string, review: LeadReview): VisitReviewRow => ({
  id,
  shopName,
  agentName: review.requestedByName,
  visitedAt: review.visitedAt ?? review.requestedAt,
  minutes: review.minutes ?? null,
  status: review.rating ? "done" : "waiting",
  phoneMasked: maskPhone(review.phone),
  rating: review.rating ?? null,
  comment: review.comment ?? "",
  reviewedAt: review.reviewedAt ?? null,
  otpVerified: Boolean(review.rating && review.otpVerified),
});

/**
 * The signed-in customer reviews field agents' visits to their shop: the leads whose review was asked for on
 * the customer's own phone number. It is the same review as the one behind the WhatsApp link, confirmed here
 * with an OTP, so it can be given once, in either place.
 */
@Injectable()
export class VisitReviewsService {
  constructor(
    private readonly sql: SqlService,
    private readonly leads: LeadsService,
    private readonly otps: LeadOtpService,
    private readonly audit: AuditService,
  ) {}

  async list(actor: Principal, query: PageQueryDto) {
    const where = new Where().eq("l.company_id = ?", actor.companyId).eq("l.review ->> 'phone' = ?", tenDigits(actor.phone) ?? "none");
    const page = await paginate<{ id: string; name: string; review: LeadReview }>(this.sql, {
      select: "l.id, l.name, l.review",
      from: "leads.leads l",
      where,
      sorts: { requestedAt: "l.review ->> 'requestedAt'" },
      query,
      tiebreak: "l.id",
    });
    return { ...page, items: page.items.map((l) => visitReviewRow(l.id, l.name, l.review)) };
  }

  private mine(actor: Principal, id: string) {
    return this.leads.leadToReview(actor.companyId, id, tenDigits(actor.phone));
  }

  async get(actor: Principal, id: string): Promise<VisitReviewRow> {
    const lead = await this.mine(actor, id);
    return visitReviewRow(id, lead.name, lead.review);
  }

  async sendOtp(actor: Principal, id: string) {
    const lead = await this.mine(actor, id);
    this.leads.assertNotReviewed(lead);
    const sent = await this.otps.send({ companyId: actor.companyId, leadId: id, purpose: "review", mobile: lead.review.phone, userId: actor.id });
    return { ...sent, phoneMasked: maskPhone(lead.review.phone) };
  }

  async submit(actor: Principal, id: string, dto: SubmitVisitReviewDto): Promise<VisitReviewRow> {
    const lead = await this.mine(actor, id);
    // Before the code is used up.
    this.leads.assertNotReviewed(lead);
    await this.otps.verify(id, "review", actor.id, dto.otp);
    const review = await this.leads.saveReview(lead, dto.rating, dto.comment, true);
    await this.audit.logQuietly(actor, "lead.visit_reviewed", "lead", id, null, { rating: review.rating });
    return visitReviewRow(id, lead.name, review);
  }
}
