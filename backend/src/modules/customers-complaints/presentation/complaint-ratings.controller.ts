import { Body, Get, HttpCode, Ip, Param, Post } from "@nestjs/common";
import { Throttle } from "@nestjs/throttler";
import { ok } from "../../../common/eco/http";
import { OpenRoute } from "../../rbac/presentation/decorators";
import { EcoController } from "../../rbac/presentation/eco-controller.decorator";
import { ComplaintClosureService } from "../application/complaint-closure.service";
import { ComplaintFeedbackDto, RatingTokenParam } from "./customers.dto";

const limit = (n: number) => ({ default: { limit: n, ttl: 900_000 } });

/** Public: the page behind the rating link a customer gets on WhatsApp. The signed token is the only key. */
@EcoController("complaint-ratings", "Eco Sor - Complaints")
export class ComplaintRatingsController {
  constructor(private readonly closure: ComplaintClosureService) {}

  @Get(":token")
  @OpenRoute()
  @Throttle(limit(60))
  async view(@Param() { token }: RatingTokenParam) {
    return ok(await this.closure.publicView(token));
  }

  /** Saves the rating and sends the closing OTP to the customer's WhatsApp (never in the response). */
  @Post(":token")
  @HttpCode(200)
  @OpenRoute()
  @Throttle(limit(20))
  async rate(@Param() { token }: RatingTokenParam, @Body() dto: ComplaintFeedbackDto, @Ip() ip: string) {
    return ok(await this.closure.rateByLink(token, dto.rating, dto.comment, ip));
  }

  @Post(":token/resend-otp")
  @HttpCode(200)
  @OpenRoute()
  @Throttle(limit(10))
  async resend(@Param() { token }: RatingTokenParam, @Ip() ip: string) {
    return ok(await this.closure.resendOtpByLink(token, ip));
  }
}
