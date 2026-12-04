import { Body, Get, HttpCode, Param, Patch, Post, Query } from "@nestjs/common";
import { ok, paged } from "../../../common/eco/http";
import { IdParam } from "../../../common/eco/params";
import type { Principal } from "../../rbac/domain/principal";
import { Actor, Permissions, RequireModule } from "../../rbac/presentation/decorators";
import { EcoController } from "../../rbac/presentation/eco-controller.decorator";
import { SalesLeadsService } from "../application/sales-leads.service";
import { AssignSalesLeadDto, CreateSalesLeadDto, LeadServiceRequestDto, SalesLeadQueryDto, UpdateSalesLeadStatusDto } from "./sales.dto";

@RequireModule("sales")
@EcoController("sales/leads", "Eco Sor - Sales Leads")
export class SalesLeadsController {
  constructor(private readonly leads: SalesLeadsService) {}

  @Get("agents")
  @Permissions("leads.view", "leads.assign", "distributors.manage")
  async agents(@Actor() actor: Principal) {
    return ok(await this.leads.listSalesAgents(actor));
  }

  @Get()
  @Permissions("leads.view")
  async list(@Actor() actor: Principal, @Query() query: SalesLeadQueryDto) {
    const r = await this.leads.list(actor, query);
    return { ...paged(r.items, r.page, r.limit, r.total), summary: r.summary };
  }

  @Post()
  @Permissions("leads.create")
  async create(@Actor() actor: Principal, @Body() dto: CreateSalesLeadDto) {
    return ok(await this.leads.create(actor, dto));
  }

  @Post(":id/assign")
  @HttpCode(200)
  @Permissions("leads.assign")
  async assign(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: AssignSalesLeadDto) {
    return ok(await this.leads.assign(actor, id, dto));
  }

  @Patch(":id/status")
  @Permissions("leads.view")
  async status(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: UpdateSalesLeadStatusDto) {
    return ok(await this.leads.updateStatus(actor, id, dto));
  }

  @Post(":id/service-request")
  @HttpCode(200)
  @Permissions("complaints.raise", "complaints.assign")
  async serviceRequest(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: LeadServiceRequestDto) {
    return ok(await this.leads.raiseServiceComplaint(actor, id, dto));
  }
}
