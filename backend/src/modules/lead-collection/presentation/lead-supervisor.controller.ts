import {
  Body,
  Controller,
  Delete,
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
import { LeadUsersService } from "../application/lead-users.service";
import { LeadsService } from "../application/leads.service";
import { LeadAttendanceService } from "../application/lead-attendance.service";
import { LeadTrackingService } from "../application/lead-tracking.service";
import type { AuthenticatedLeadUser } from "../domain/lead-collection.types";
import { CurrentLeadAgent } from "./decorators/current-lead-agent.decorator";
import {
  CreateLeadUserDto,
  LeadUserQueryDto,
  ResetLeadUserPasswordDto,
  UpdateLeadUserDto,
} from "./dtos/lead-user.dto";
import { LeadQueryDto, SaveLeadDto } from "./dtos/lead.dto";
import { AttendanceQueryDto } from "./dtos/lead-attendance.dto";
import {
  TrackingDayQueryDto,
  TrackingHistoryQueryDto,
} from "./dtos/lead-tracking.dto";
import { LeadAgentGuard } from "./guards/lead-agent.guard";
import { LeadSupervisorGuard } from "./guards/lead-supervisor.guard";
import { CacheFor } from "../../../common/cache/cache.interceptor";

@ApiTags("Lead Collection")
@Public()
@UseGuards(LeadAgentGuard, LeadSupervisorGuard)
@SkipThrottle({ default: true, ipAbuse: true })
@Controller("lead-collection/supervisor")
export class LeadSupervisorController {
  constructor(
    private readonly leadUsers: LeadUsersService,
    private readonly leads: LeadsService,
    private readonly attendance: LeadAttendanceService,
    private readonly tracking: LeadTrackingService,
  ) { }

  @Get("dashboard")
  @CacheFor(30)
  async dashboard(@CurrentLeadAgent() supervisor: AuthenticatedLeadUser) {
    const [stats, agents] = await Promise.all([
      this.leads.statsByDistrict(supervisor.companyId, supervisor.state, supervisor.district),
      this.leadUsers.listByDistrict(supervisor.companyId, supervisor.state, supervisor.district, {
        page: 1,
        limit: 1000,
      }),
    ]);

    return {
      success: true,
      data: {
        supervisor: {
          id: supervisor.id,
          name: supervisor.name,
          state: supervisor.state,
          district: supervisor.district,
        },
        totalAgents: agents.total,
        ...stats,
      },
    };
  }

  @Get("agents")
  async listAgents(
    @CurrentLeadAgent() supervisor: AuthenticatedLeadUser,
    @Query() query: LeadUserQueryDto,
  ) {
    return {
      success: true,
      data: await this.leadUsers.listByDistrict(
        supervisor.companyId,
        supervisor.state,
        supervisor.district,
        query,
      ),
    };
  }

  @Get("agents/:agentId")
  async getAgent(
    @CurrentLeadAgent() supervisor: AuthenticatedLeadUser,
    @Param("agentId") agentId: string,
  ) {
    const agent = await this.leadUsers.findOneInDistrict(
      supervisor.companyId,
      agentId,
      supervisor.state,
      supervisor.district,
    );
    const stats = await this.leads.stats(supervisor.companyId, {
      capturedBy: agent._id.toString(),
      state: supervisor.state,
      district: supervisor.district,
    });

    return {
      success: true,
      data: { ...agent, stats },
    };
  }

  @Get("agents/:agentId/leads")
  async getAgentLeads(
    @CurrentLeadAgent() supervisor: AuthenticatedLeadUser,
    @Param("agentId") agentId: string,
    @Query() query: LeadQueryDto,
  ) {
    await this.leadUsers.findOneInDistrict(
      supervisor.companyId,
      agentId,
      supervisor.state,
      supervisor.district,
    );

    return {
      success: true,
      data: await this.leads.listByDistrict(
        supervisor.companyId,
        query,
        supervisor.state,
        supervisor.district,
        agentId,
      ),
    };
  }

  @Get("agents/:agentId/leads/:leadId")
  async getAgentLead(
    @CurrentLeadAgent() supervisor: AuthenticatedLeadUser,
    @Param("agentId") agentId: string,
    @Param("leadId") leadId: string,
  ) {
    await this.leadUsers.findOneInDistrict(
      supervisor.companyId,
      agentId,
      supervisor.state,
      supervisor.district,
    );

    return {
      success: true,
      data: await this.leads.findOne(supervisor.companyId, leadId, {
        capturedBy: agentId,
        state: supervisor.state,
        district: supervisor.district,
      }),
    };
  }

  @Put("agents/:agentId/leads/:leadId")
  async updateAgentLead(
    @CurrentLeadAgent() supervisor: AuthenticatedLeadUser,
    @Param("agentId") agentId: string,
    @Param("leadId") leadId: string,
    @Body() dto: SaveLeadDto,
  ) {
    await this.leadUsers.findOneInDistrict(
      supervisor.companyId,
      agentId,
      supervisor.state,
      supervisor.district,
    );

    return {
      success: true,
      message: "Lead updated successfully",
      data: await this.leads.update(
        supervisor.companyId,
        leadId,
        dto,
        {
          capturedBy: agentId,
          state: supervisor.state,
          district: supervisor.district,
        },
        // The supervisor is the editor: recorded on the lead, and may reassign it.
        supervisor,
      ),
    };
  }

  @Post("agents")
  async createAgent(
    @CurrentLeadAgent() supervisor: AuthenticatedLeadUser,
    @Body() dto: CreateLeadUserDto,
  ) {
    return {
      success: true,
      message: "Field agent account created",
      data: await this.leadUsers.createForSupervisor(dto, {
        id: supervisor.id,
        name: supervisor.name,
        companyId: supervisor.companyId,
        state: supervisor.state,
        district: supervisor.district,
      }),
    };
  }

  @Put("agents/:agentId")
  async updateAgent(
    @CurrentLeadAgent() supervisor: AuthenticatedLeadUser,
    @Param("agentId") agentId: string,
    @Body() dto: UpdateLeadUserDto,
  ) {
    await this.leadUsers.findOneInDistrict(
      supervisor.companyId,
      agentId,
      supervisor.state,
      supervisor.district,
    );

    delete dto.state;
    delete dto.district;
    if (dto.role && dto.role !== "field_agent" && dto.role !== "lead_executive" && dto.role !== "document_verifier") {
      delete dto.role;
    }

    return {
      success: true,
      message: "Agent updated successfully",
      data: await this.leadUsers.update(supervisor.companyId, agentId, dto),
    };
  }

  @Post("agents/:agentId/reset-password")
  @HttpCode(200)
  async resetAgentPassword(
    @CurrentLeadAgent() supervisor: AuthenticatedLeadUser,
    @Param("agentId") agentId: string,
    @Body() dto: ResetLeadUserPasswordDto,
  ) {
    await this.leadUsers.findOneInDistrict(
      supervisor.companyId,
      agentId,
      supervisor.state,
      supervisor.district,
    );

    return {
      success: true,
      message: "Password reset. The agent's existing sessions were signed out.",
      data: await this.leadUsers.resetPassword(supervisor.companyId, agentId, dto),
    };
  }

  @Delete("agents/:agentId")
  async deleteAgent(
    @CurrentLeadAgent() supervisor: AuthenticatedLeadUser,
    @Param("agentId") agentId: string,
  ) {
    await this.leadUsers.findOneInDistrict(
      supervisor.companyId,
      agentId,
      supervisor.state,
      supervisor.district,
    );

    return {
      success: true,
      message: "Field agent deleted. Their captured leads were retained.",
      data: await this.leadUsers.remove(supervisor.companyId, agentId),
    };
  }

  /** Attendance of this supervisor's company only. */
  @Get("attendance/summary")
  @CacheFor(30)
  async getAttendanceSummary(@CurrentLeadAgent() supervisor: AuthenticatedLeadUser) {
    return {
      success: true,
      data: await this.attendance.getAllAgentsAttendanceSummary(supervisor.companyId),
    };
  }

  @Get("agents/:agentId/attendance")
  async getAgentAttendance(
    @CurrentLeadAgent() supervisor: AuthenticatedLeadUser,
    @Param("agentId") agentId: string,
    @Query() query: AttendanceQueryDto,
  ) {
    await this.leadUsers.findOneInDistrict(
      supervisor.companyId,
      agentId,
      supervisor.state,
      supervisor.district,
    );

    const history = await this.attendance.getAgentAttendanceHistory(supervisor.companyId, agentId, query);
    return {
      success: true,
      data: await this.tracking.withAttendanceDistances(agentId, history, query),
    };
  }

  /** The full route of one shift. `findOneInDistrict` keeps it to this supervisor's agents. */
  @Get("agents/:agentId/shifts/:attendanceId/route")
  async getShiftRoute(
    @CurrentLeadAgent() supervisor: AuthenticatedLeadUser,
    @Param("agentId") agentId: string,
    @Param("attendanceId") attendanceId: string,
  ) {
    const agent = await this.leadUsers.findOneInDistrict(
      supervisor.companyId,
      agentId,
      supervisor.state,
      supervisor.district,
    );
    return {
      success: true,
      data: {
        agent: {
          id: String(agent._id),
          name: agent.name,
          phone: agent.phone,
          district: agent.district,
        },
        shift: await this.tracking.shiftRoute(agentId, attendanceId),
      },
    };
  }

  /**
   * Movement tracking for one agent. `findOneInDistrict` is the authorisation
   * gate every other agent-scoped route here uses: it throws unless the agent
   * belongs to this supervisor's own state and district.
   */
  @Get("agents/:agentId/tracking")
  async getAgentTracking(
    @CurrentLeadAgent() supervisor: AuthenticatedLeadUser,
    @Param("agentId") agentId: string,
    @Query() query: TrackingDayQueryDto,
  ) {
    const agent = await this.leadUsers.findOneInDistrict(
      supervisor.companyId,
      agentId,
      supervisor.state,
      supervisor.district,
    );

    return {
      success: true,
      data: {
        agent: {
          id: String(agent._id),
          name: agent.name,
          phone: agent.phone,
          district: agent.district,
          consent: await this.tracking.getConsent(agentId),
        },
        day: await this.tracking.day(agentId, query.date),
      },
    };
  }

  @Get("agents/:agentId/tracking/history")
  async getAgentTrackingHistory(
    @CurrentLeadAgent() supervisor: AuthenticatedLeadUser,
    @Param("agentId") agentId: string,
    @Query() query: TrackingHistoryQueryDto,
  ) {
    await this.leadUsers.findOneInDistrict(
      supervisor.companyId,
      agentId,
      supervisor.state,
      supervisor.district,
    );

    return {
      success: true,
      data: await this.tracking.history(agentId, query),
    };
  }

  /** Latest known position of every agent in this supervisor's district. */
  @Get("tracking/live")
  async liveTracking(@CurrentLeadAgent() supervisor: AuthenticatedLeadUser) {
    return {
      success: true,
      data: await this.tracking.liveBoard(supervisor.companyId, {
        state: supervisor.state,
        district: supervisor.district,
      }),
    };
  }
}
