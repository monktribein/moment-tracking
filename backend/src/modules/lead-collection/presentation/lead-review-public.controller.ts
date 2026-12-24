import { Body, Controller, Get, HttpCode, Param, Post } from "@nestjs/common";
import { ApiTags } from "@nestjs/swagger";
import { Throttle } from "@nestjs/throttler";
import { Public } from "../../../common/decorators/public.decorator";
import { LeadsService } from "../application/leads.service";
import { LeadReviewDto } from "./dtos/lead.dto";

const limit = (n: number) => ({ default: { limit: n, ttl: 900_000 } });

/** Public: the page behind the review link a customer gets on WhatsApp. The signed link is the only key. */
@ApiTags("Lead Collection")
@Public()
@Controller("lead-collection/public/reviews")
export class LeadReviewPublicController {
  constructor(private readonly leads: LeadsService) {}

  @Get(":token")
  @Throttle(limit(60))
  async view(@Param("token") token: string) {
    return { success: true, data: await this.leads.publicReviewView(token) };
  }

  @Post(":token")
  @HttpCode(200)
  @Throttle(limit(20))
  async submit(@Param("token") token: string, @Body() dto: LeadReviewDto) {
    return { success: true, message: "Thank you for your review", data: await this.leads.submitPublicReview(token, dto.rating, dto.comment) };
  }
}
