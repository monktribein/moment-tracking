import { Body, Delete, Get, Header, HttpCode, Param, Patch, Post, Query } from "@nestjs/common";
import { ok, paged } from "../../../common/eco/http";
import { IdParam } from "../../../common/eco/params";
import type { Principal } from "../../rbac/domain/principal";
import { Actor, Permissions, RequireModule } from "../../rbac/presentation/decorators";
import { EcoController } from "../../rbac/presentation/eco-controller.decorator";
import { DialerService } from "../application/dialer.service";
import {
  AssignDialerLeadsDto,
  AuthorizeCallDto,
  ConsumePermitDto,
  CreateCampaignDto,
  CreateDncDto,
  CreateOpportunityDto,
  CreatePipelineDto,
  DialerCallQueryDto,
  DialerLeadItemDto,
  DialerLeadQueryDto,
  ImportDialerLeadsDto,
  PresenceHeartbeatDto,
  SaveDispositionDto,
  SaveRecordingDto,
  SyncEventsBatchDto,
  UpdateCampaignDto,
  UpdateOpportunityStageDto,
} from "./dialer.dto";

@RequireModule("sales")
@EcoController("dialer", "Eco Sor - Dialer")
export class DialerController {
  constructor(private readonly dialer: DialerService) {}

  @Get("summary")
  @Permissions("dialer.use", "dialer.manage")
  async summary(@Actor() actor: Principal) {
    return ok(await this.dialer.summary(actor));
  }

  @Get("campaigns")
  @Permissions("dialer.use", "dialer.manage")
  async campaigns(@Actor() actor: Principal) {
    return ok(await this.dialer.listCampaigns(actor));
  }

  @Post("campaigns")
  @Permissions("dialer.manage")
  async createCampaign(@Actor() actor: Principal, @Body() dto: CreateCampaignDto) {
    return ok(await this.dialer.createCampaign(actor, dto));
  }

  @Patch("campaigns/:id")
  @Permissions("dialer.manage")
  async updateCampaign(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: UpdateCampaignDto) {
    return ok(await this.dialer.updateCampaign(actor, id, dto));
  }

  @Get("queue")
  @Permissions("dialer.use")
  async queue(@Actor() actor: Principal, @Query("campaignId") campaignId?: string) {
    return ok(await this.dialer.agentQueue(actor, campaignId));
  }

  @Get("leads")
  @Permissions("dialer.use", "dialer.manage")
  async leads(@Actor() actor: Principal, @Query() query: DialerLeadQueryDto) {
    const r = await this.dialer.listLeads(actor, query);
    return paged(r.items, r.page, r.limit, r.total);
  }

  @Post("leads/import")
  @Permissions("dialer.manage")
  async importLeads(@Actor() actor: Principal, @Body() dto: ImportDialerLeadsDto) {
    return ok(await this.dialer.importLeads(actor, dto));
  }

  @Post("leads/assign")
  @HttpCode(200)
  @Permissions("dialer.manage")
  async assignLeads(@Actor() actor: Principal, @Body() dto: AssignDialerLeadsDto) {
    return ok(await this.dialer.assignLeads(actor, dto));
  }

  @Get("dnc")
  @Permissions("dialer.manage")
  async listDnc(@Actor() actor: Principal) {
    return ok(await this.dialer.listDnc(actor));
  }

  @Post("dnc")
  @Permissions("dialer.manage")
  async addDnc(@Actor() actor: Principal, @Body() dto: CreateDncDto) {
    return ok(await this.dialer.addDnc(actor, dto));
  }

  @Delete("dnc/:id")
  @Permissions("dialer.manage")
  async removeDnc(@Actor() actor: Principal, @Param() { id }: IdParam) {
    return ok(await this.dialer.removeDnc(actor, id));
  }

  @Post("calls/authorize")
  @Permissions("dialer.use")
  async authorize(@Actor() actor: Principal, @Body() dto: AuthorizeCallDto) {
    return ok(await this.dialer.authorizeCall(actor, dto));
  }

  @Post("calls/:permitId/consume")
  @HttpCode(200)
  @Permissions("dialer.use")
  async consume(@Actor() actor: Principal, @Param("permitId") permitId: string, @Body() dto: ConsumePermitDto) {
    return ok(await this.dialer.consumePermit(actor, permitId, dto));
  }

  @Post("sync/events")
  @HttpCode(200)
  @Permissions("dialer.use")
  async syncEvents(@Actor() actor: Principal, @Body() dto: SyncEventsBatchDto) {
    return ok(await this.dialer.syncEvents(actor, dto));
  }

  @Post("calls/:attemptId/dispositions")
  @HttpCode(200)
  @Permissions("dialer.use")
  async saveDisposition(@Actor() actor: Principal, @Param("attemptId") attemptId: string, @Body() dto: SaveDispositionDto) {
    return ok(await this.dialer.saveDisposition(actor, attemptId, dto));
  }

  @Get("calls")
  @Permissions("dialer.use", "dialer.manage")
  async listCalls(@Actor() actor: Principal, @Query() query: DialerCallQueryDto) {
    const r = await this.dialer.listCalls(actor, query);
    return paged(r.items, r.page, r.limit, r.total);
  }

  @Get("calls/export")
  @Header("Content-Type", "text/csv; charset=utf-8")
  @Header("Content-Disposition", "attachment; filename=\"dialer-calls.csv\"")
  @Permissions("dialer.manage", "reports.export")
  async exportCalls(@Actor() actor: Principal, @Query() query: DialerCallQueryDto) {
    return this.dialer.exportCallsCsv(actor, query);
  }

  @Post("presence/heartbeat")
  @HttpCode(200)
  @Permissions("dialer.use")
  async heartbeat(@Actor() actor: Principal, @Body() dto: PresenceHeartbeatDto) {
    return ok(await this.dialer.presenceHeartbeat(actor, dto));
  }

  @Get("presence")
  @Permissions("dialer.manage")
  async presence(@Actor() actor: Principal) {
    return ok(await this.dialer.listPresence(actor));
  }

  @Get("pipelines")
  @Permissions("dialer.use", "dialer.manage")
  async pipelines(@Actor() actor: Principal) {
    return ok(await this.dialer.listPipelines(actor));
  }

  @Post("pipelines")
  @Permissions("dialer.manage")
  async createPipeline(@Actor() actor: Principal, @Body() dto: CreatePipelineDto) {
    return ok(await this.dialer.createPipeline(actor, dto));
  }

  @Get("opportunities")
  @Permissions("dialer.use", "dialer.manage")
  async opportunities(@Actor() actor: Principal) {
    return ok(await this.dialer.listOpportunities(actor));
  }

  @Post("opportunities")
  @Permissions("dialer.use")
  async createOpportunity(@Actor() actor: Principal, @Body() dto: CreateOpportunityDto) {
    return ok(await this.dialer.createOpportunity(actor, dto));
  }

  @Patch("opportunities/:id/stage")
  @Permissions("dialer.use", "dialer.manage")
  async updateOpportunityStage(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: UpdateOpportunityStageDto) {
    return ok(await this.dialer.updateOpportunityStage(actor, id, dto));
  }

  @Post("calls/:attemptId/recording")
  @HttpCode(200)
  @Permissions("dialer.use")
  async saveRecording(@Actor() actor: Principal, @Param("attemptId") attemptId: string, @Body() dto: SaveRecordingDto) {
    return ok(await this.dialer.saveRecording(actor, attemptId, dto));
  }

  @Get("recordings")
  @Permissions("dialer.manage")
  async recordings(@Actor() actor: Principal) {
    return ok(await this.dialer.listRecordings(actor));
  }

  @Post("webhooks/:campaignId/leads")
  @Permissions("dialer.manage")
  async webhookLead(@Actor() actor: Principal, @Param("campaignId") campaignId: string, @Body() dto: DialerLeadItemDto) {
    return ok(await this.dialer.webhookImportLead(actor, campaignId, dto));
  }
}
