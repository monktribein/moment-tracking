import {
  Body,
  Controller,
  Delete,
  ForbiddenException,
  Get,
  HttpCode,
  Param,
  Post,
  Put,
  Query,
  UseGuards,
} from "@nestjs/common";
import { ApiTags } from "@nestjs/swagger";
import { SkipThrottle } from "@nestjs/throttler";
import { Public } from "../../../common/decorators/public.decorator";
import { LeadsService } from "../application/leads.service";
import { LeadUsersService } from "../application/lead-users.service";
import type { AuthenticatedLeadUser } from "../domain/lead-collection.types";
import { CurrentLeadAgent } from "./decorators/current-lead-agent.decorator";
import { AssignLeadDto, CompleteLeadDto, LeadOtpDto, LeadQueryDto, LeadVisitDto, SaveLeadDto } from "./dtos/lead.dto";
import { LeadAgentGuard } from "./guards/lead-agent.guard";
import { CacheFor } from "../../../common/cache/cache.interceptor";

@ApiTags("Lead Collection")
@Public()
@UseGuards(LeadAgentGuard)
@SkipThrottle({ default: true, ipAbuse: true })
@Controller("lead-collection/agent/leads")
export class LeadAgentController {
  constructor(
    private readonly leads: LeadsService,
    private readonly leadUsers: LeadUsersService,
  ) { }

  private scope(agent: AuthenticatedLeadUser) {
    return {
      capturedBy: agent.id,
      role: agent.role,
      employeeCode: agent.employeeCode,
      state: agent.state,
      district: agent.district,
    };
  }

  @Get()
  async list(
    @CurrentLeadAgent() agent: AuthenticatedLeadUser,
    @Query() query: LeadQueryDto,
  ) {
    return {
      success: true,
      data: await this.leads.list(agent.companyId, query, this.scope(agent)),
    };
  }

  @Get("stats")
  @CacheFor(30)
  async stats(@CurrentLeadAgent() agent: AuthenticatedLeadUser) {
    return {
      success: true,
      data: await this.leads.stats(agent.companyId, this.scope(agent)),
    };
  }

  @Get("field-agents")
  async listDistrictFieldAgents(@CurrentLeadAgent() agent: AuthenticatedLeadUser) {
    const result = await this.leadUsers.listByDistrict(
      agent.companyId,
      agent.state || "",
      agent.district || "",
      {
        role: "field_agent",
        limit: 1000,
      },
    );
    return {
      success: true,
      data: result.items,
    };
  }

  @Get(":id")
  async one(
    @CurrentLeadAgent() agent: AuthenticatedLeadUser,
    @Param("id") id: string,
  ) {
    return {
      success: true,
      data: await this.leads.findOne(agent.companyId, id, this.scope(agent)),
    };
  }

  @Post()
  async create(
    @CurrentLeadAgent() agent: AuthenticatedLeadUser,
    @Body() dto: SaveLeadDto,
  ) {
    return {
      success: true,
      message: "Lead submitted for review",
      data: await this.leads.create(dto, agent),
    };
  }

  @Put(":id")
  async update(
    @CurrentLeadAgent() agent: AuthenticatedLeadUser,
    @Param("id") id: string,
    @Body() dto: SaveLeadDto,
  ) {
    return {
      success: true,
      message: "Lead updated",
      data: await this.leads.update(agent.companyId, id, dto, this.scope(agent), agent),
    };
  }

  /**
   * Lead executives and supervisors: assign a pending lead to a field agent of
   * their own district (`{ agentId: null }` unassigns).
   */
  @Post(":id/assign")
  @HttpCode(200)
  async assign(
    @CurrentLeadAgent() agent: AuthenticatedLeadUser,
    @Param("id") id: string,
    @Body() dto: AssignLeadDto,
  ) {
    if (!LeadsService.canAssign(agent.role))
      throw new ForbiddenException("Only lead executives and supervisors can assign leads");
    return {
      success: true,
      message: dto.agentId ? "Lead assigned" : "Lead unassigned",
      data: await this.leads.assign(
        agent.companyId,
        id,
        dto.agentId,
        { name: agent.name, role: agent.role },
        { scope: this.scope(agent), district: agent.district },
      ),
    };
  }

  /** Field agents: send the customer (the phone on the lead) the link to review the visit. */
  @Post(":id/review-request")
  @HttpCode(200)
  async requestReview(@CurrentLeadAgent() agent: AuthenticatedLeadUser, @Param("id") id: string) {
    return { success: true, data: await this.leads.requestReview(agent.companyId, id, this.scope(agent), agent) };
  }

  /** Field agents: arrive at the shop. Starts a visit (the agent's position is saved). */
  @Post(":id/check-in")
  @HttpCode(200)
  async visitCheckIn(@CurrentLeadAgent() agent: AuthenticatedLeadUser, @Param("id") id: string, @Body() dto: LeadVisitDto) {
    return { success: true, data: await this.leads.visitCheckIn(agent.companyId, id, dto, this.scope(agent), agent) };
  }

  /** Field agents: leave the shop again. Ends the open visit. */
  @Post(":id/check-out")
  @HttpCode(200)
  async visitCheckOut(@CurrentLeadAgent() agent: AuthenticatedLeadUser, @Param("id") id: string, @Body() dto: LeadVisitDto) {
    return { success: true, data: await this.leads.visitCheckOut(agent.companyId, id, dto, this.scope(agent), agent) };
  }

  /** Field agents: send the customer (the phone on the lead) an OTP, which they tell the agent. It is never in the response. */
  @Post(":id/send-otp")
  @HttpCode(200)
  async sendOtp(@CurrentLeadAgent() agent: AuthenticatedLeadUser, @Param("id") id: string) {
    return { success: true, data: await this.leads.sendVisitOtp(agent.companyId, id, this.scope(agent), agent) };
  }

  /** Field agents: the OTP the customer told them. A wrong one is a 400; five wrong ones lock the code. */
  @Post(":id/verify-otp")
  @HttpCode(200)
  async verifyOtp(@CurrentLeadAgent() agent: AuthenticatedLeadUser, @Param("id") id: string, @Body() dto: LeadOtpDto) {
    return { success: true, data: await this.leads.verifyVisitOtp(agent.companyId, id, dto.otp, this.scope(agent), agent) };
  }

  /** Field agents: has the customer reviewed yet? */
  @Get(":id/review-status")
  async reviewStatus(@CurrentLeadAgent() agent: AuthenticatedLeadUser, @Param("id") id: string) {
    return { success: true, data: await this.leads.reviewStatus(agent.companyId, id, this.scope(agent), agent) };
  }

  /** Field agents: finish an own or assigned lead with a GPS position and photos, after updating it. */
  @Post(":id/complete")
  @HttpCode(200)
  async complete(
    @CurrentLeadAgent() agent: AuthenticatedLeadUser,
    @Param("id") id: string,
    @Body() dto: CompleteLeadDto,
  ) {
    return {
      success: true,
      message: "Lead completed",
      data: await this.leads.complete(agent.companyId, id, dto, this.scope(agent), agent),
    };
  }

  @Delete(":id")
  async remove(
    @CurrentLeadAgent() agent: AuthenticatedLeadUser,
    @Param("id") id: string,
  ) {
    return {
      success: true,
      message: "Lead deleted",
      data: await this.leads.remove(agent.companyId, id, this.scope(agent)),
    };
  }
}
