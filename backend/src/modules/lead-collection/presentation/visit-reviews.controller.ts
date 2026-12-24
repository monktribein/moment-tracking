import { Body, Get, HttpCode, Param, Post, Query } from "@nestjs/common";
import { Throttle } from "@nestjs/throttler";
import { ok, paged } from "../../../common/eco/http";
import { PageQueryDto } from "../../../common/eco/pagination";
import { IdParam } from "../../../common/eco/params";
import type { Principal } from "../../rbac/domain/principal";
import { Actor, Permissions, RequireModule, RequireRoles } from "../../rbac/presentation/decorators";
import { EcoController } from "../../rbac/presentation/eco-controller.decorator";
import { VisitReviewsService } from "../application/visit-reviews.service";
import { SubmitVisitReviewDto } from "./dtos/lead.dto";

/** Customer app: the field agents' visits this customer was asked to review, by the phone they signed in with. */
@RequireModule("field_tracking")
@RequireRoles("customer")
@Permissions("customers.self")
@EcoController("visit-reviews", "Eco Sor - Visit reviews")
export class VisitReviewsController {
  constructor(private readonly reviews: VisitReviewsService) {}

  /** Newest first; `status` is waiting or done. */
  @Get()
  async list(@Actor() actor: Principal, @Query() query: PageQueryDto) {
    const r = await this.reviews.list(actor, query);
    return paged(r.items, r.page, r.limit, r.total);
  }

  @Get(":id")
  async get(@Actor() actor: Principal, @Param() { id }: IdParam) {
    return ok(await this.reviews.get(actor, id));
  }

  /** Sends a 6-digit code to the customer's own WhatsApp. The code itself is never in the response. */
  @Post(":id/send-otp")
  @HttpCode(200)
  @Throttle({ default: { limit: 10, ttl: 3_600_000 } })
  async sendOtp(@Actor() actor: Principal, @Param() { id }: IdParam) {
    return ok(await this.reviews.sendOtp(actor, id));
  }

  /** Saves the review once the code is right. */
  @Post(":id/submit")
  @HttpCode(200)
  @Throttle({ default: { limit: 20, ttl: 900_000 } })
  async submit(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: SubmitVisitReviewDto) {
    return ok(await this.reviews.submit(actor, id, dto));
  }
}
