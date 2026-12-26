import { Body, Get, HttpCode, Param, Post, Put, Query } from "@nestjs/common";
import { ok, paged } from "../../../backend/src/common/eco/http";
import { IdParam } from "../../../backend/src/common/eco/params";
import type { Principal } from "../../../backend/src/modules/rbac/domain/principal";
import { Actor, Permissions, RequireModule } from "../../../backend/src/modules/rbac/presentation/decorators";
import { PHARMA_MODULES } from "../../../backend/src/modules/platform/domain/company-modules";
import { EcoController } from "../../../backend/src/modules/rbac/presentation/eco-controller.decorator";
import { CHEMISTS, DOCTORS, PharmaMastersService, PRODUCTS, STOCKISTS } from "../application/pharma-masters.service";
import { PharmaFieldService } from "../application/pharma-field.service";
import { PharmaScopeService } from "../application/pharma-scope.service";
import {
  ChemistDto,
  DashboardQueryDto,
  DcrDayQueryDto,
  DcrQueryDto,
  DoctorDto,
  MasterQueryDto,
  MonthQueryDto,
  PharmaProductDto,
  RecordVisitDto,
  RejectDto,
  ReviewDto,
  SaveTourPlanDto,
  StockistDto,
  SubmitDcrDto,
  TourPlanQueryDto,
  UpdateChemistDto,
  UpdateDoctorDto,
  UpdatePharmaProductDto,
  UpdateStockistDto,
  VisitQueryDto,
} from "./pharma.dto";
import { CacheFor } from "../../../backend/src/common/cache/cache.interceptor";

/**
 * Pharma edition, phase 1 (/api/v1/pharma/...): Doctor, Chemist and Stockist CRM, the product
 * master, GPS visits, the Daily Call Report and the Monthly Tour Plan. Only companies whose
 * industry is pharma have the `pharma` module, so every other company gets 403 MODULE_DISABLED.
 * Field employees see their reporting line; admin, HR and the NSM see the whole company.
 */
// The pharma home and team list open with any pharma module; each route below names its own.
@RequireModule(...PHARMA_MODULES)
@EcoController("pharma", "Eco Sor - Pharma field force")
export class PharmaController {
  constructor(
    private readonly masters: PharmaMastersService,
    private readonly field: PharmaFieldService,
    private readonly scopes: PharmaScopeService,
  ) {}

  @Get("dashboard")
  @CacheFor(30)
  @Permissions("dashboard.view")
  async dashboard(@Actor() actor: Principal, @Query() query: DashboardQueryDto) {
    return ok(await this.field.dashboard(actor, query));
  }

  /** The employees the caller may pick (assignee, filters): their reporting line, or everyone. */
  @Get("team")
  @Permissions("doctors.view", "pharma_visits.view", "dcr.approve", "tour_plans.approve")
  async team(@Actor() actor: Principal) {
    return ok(await this.scopes.team(actor, await this.scopes.scope(actor)));
  }

  /** Who can be picked for joint field working: the caller's managers up the line, then their team. */
  @Get("joint-partners")
  @RequireModule("pharma_visits", "pharma_tour_plans")
  @Permissions("pharma_visits.record", "tour_plans.submit")
  async jointPartners(@Actor() actor: Principal) {
    return ok(await this.scopes.jointPartners(actor, await this.scopes.scope(actor)));
  }

  // ------------------------------------------------------------------ doctors
  @Get("doctors")
  @RequireModule("pharma_doctors")
  @Permissions("doctors.view")
  async doctors(@Actor() actor: Principal, @Query() query: MasterQueryDto) {
    const r = await this.masters.list(DOCTORS, actor, query);
    return paged(r.items, r.page, r.limit, r.total);
  }

  @Post("doctors")
  @RequireModule("pharma_doctors")
  @Permissions("doctors.manage")
  async createDoctor(@Actor() actor: Principal, @Body() dto: DoctorDto) {
    return ok(await this.masters.create(DOCTORS, actor, dto));
  }

  @Get("doctors/:id")
  @RequireModule("pharma_doctors")
  @Permissions("doctors.view")
  async doctor(@Actor() actor: Principal, @Param() { id }: IdParam) {
    return ok(await this.masters.get(DOCTORS, actor, id));
  }

  @Put("doctors/:id")
  @RequireModule("pharma_doctors")
  @Permissions("doctors.manage")
  async updateDoctor(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: UpdateDoctorDto) {
    return ok(await this.masters.update(DOCTORS, actor, id, dto));
  }

  // ------------------------------------------------------------------ chemists
  @Get("chemists")
  @RequireModule("pharma_trade")
  @Permissions("chemists.view")
  async chemists(@Actor() actor: Principal, @Query() query: MasterQueryDto) {
    const r = await this.masters.list(CHEMISTS, actor, query);
    return paged(r.items, r.page, r.limit, r.total);
  }

  @Post("chemists")
  @RequireModule("pharma_trade")
  @Permissions("chemists.manage")
  async createChemist(@Actor() actor: Principal, @Body() dto: ChemistDto) {
    return ok(await this.masters.create(CHEMISTS, actor, dto));
  }

  @Get("chemists/:id")
  @RequireModule("pharma_trade")
  @Permissions("chemists.view")
  async chemist(@Actor() actor: Principal, @Param() { id }: IdParam) {
    return ok(await this.masters.get(CHEMISTS, actor, id));
  }

  @Put("chemists/:id")
  @RequireModule("pharma_trade")
  @Permissions("chemists.manage")
  async updateChemist(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: UpdateChemistDto) {
    return ok(await this.masters.update(CHEMISTS, actor, id, dto));
  }

  // ------------------------------------------------------------------ stockists
  @Get("stockists")
  @RequireModule("pharma_trade")
  @Permissions("stockists.view")
  async stockists(@Actor() actor: Principal, @Query() query: MasterQueryDto) {
    const r = await this.masters.list(STOCKISTS, actor, query);
    return paged(r.items, r.page, r.limit, r.total);
  }

  @Post("stockists")
  @RequireModule("pharma_trade")
  @Permissions("stockists.manage")
  async createStockist(@Actor() actor: Principal, @Body() dto: StockistDto) {
    return ok(await this.masters.create(STOCKISTS, actor, dto));
  }

  @Get("stockists/:id")
  @RequireModule("pharma_trade")
  @Permissions("stockists.view")
  async stockist(@Actor() actor: Principal, @Param() { id }: IdParam) {
    return ok(await this.masters.get(STOCKISTS, actor, id));
  }

  @Put("stockists/:id")
  @RequireModule("pharma_trade")
  @Permissions("stockists.manage")
  async updateStockist(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: UpdateStockistDto) {
    return ok(await this.masters.update(STOCKISTS, actor, id, dto));
  }

  // ------------------------------------------------------------------ products
  @Get("products")
  @RequireModule("pharma_products")
  @Permissions("products.view", "pharma_products.manage")
  async products(@Actor() actor: Principal, @Query() query: MasterQueryDto) {
    const r = await this.masters.list(PRODUCTS, actor, query);
    return paged(r.items, r.page, r.limit, r.total);
  }

  @Post("products")
  @RequireModule("pharma_products")
  @Permissions("pharma_products.manage")
  async createProduct(@Actor() actor: Principal, @Body() dto: PharmaProductDto) {
    return ok(await this.masters.create(PRODUCTS, actor, dto));
  }

  @Put("products/:id")
  @RequireModule("pharma_products")
  @Permissions("pharma_products.manage")
  async updateProduct(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: UpdatePharmaProductDto) {
    return ok(await this.masters.update(PRODUCTS, actor, id, dto));
  }

  // ------------------------------------------------------------------ visits
  @Get("visits")
  @RequireModule("pharma_visits")
  @Permissions("pharma_visits.view")
  async visits(@Actor() actor: Principal, @Query() query: VisitQueryDto) {
    const r = await this.field.listVisits(actor, query);
    return paged(r.items, r.page, r.limit, r.total);
  }

  /** Records a call on the spot with the phone's GPS fix. */
  @Post("visits")
  @RequireModule("pharma_visits")
  @Permissions("pharma_visits.record")
  async recordVisit(@Actor() actor: Principal, @Body() dto: RecordVisitDto) {
    return ok(await this.field.recordVisit(actor, dto));
  }

  @Get("visits/:id")
  @RequireModule("pharma_visits")
  @Permissions("pharma_visits.view")
  async visit(@Actor() actor: Principal, @Param() { id }: IdParam) {
    return ok(await this.field.getVisit(actor, id));
  }

  // ------------------------------------------------------------------ DCR
  /** One employee's day (default: the caller, today): visits, the DCR and the planned day. */
  @Get("dcr/day")
  @RequireModule("pharma_dcr")
  @Permissions("dcr.submit", "dcr.approve")
  async dcrDay(@Actor() actor: Principal, @Query() query: DcrDayQueryDto) {
    return ok(await this.field.dcrDay(actor, query));
  }

  @Get("dcr")
  @RequireModule("pharma_dcr")
  @Permissions("dcr.submit", "dcr.approve")
  async dcrs(@Actor() actor: Principal, @Query() query: DcrQueryDto) {
    const r = await this.field.listDcrs(actor, query);
    return paged(r.items, r.page, r.limit, r.total);
  }

  @Post("dcr")
  @RequireModule("pharma_dcr")
  @Permissions("dcr.submit")
  async submitDcr(@Actor() actor: Principal, @Body() dto: SubmitDcrDto) {
    return ok(await this.field.submitDcr(actor, dto));
  }

  @Post("dcr/:id/approve")
  @RequireModule("pharma_dcr")
  @HttpCode(200)
  @Permissions("dcr.approve")
  async approveDcr(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: ReviewDto) {
    return ok(await this.field.reviewDcr(actor, id, "approved", dto.note));
  }

  @Post("dcr/:id/reject")
  @RequireModule("pharma_dcr")
  @HttpCode(200)
  @Permissions("dcr.approve")
  async rejectDcr(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: RejectDto) {
    return ok(await this.field.reviewDcr(actor, id, "rejected", dto.note));
  }

  // ------------------------------------------------------------------ tour plans
  @Get("tour-plans")
  @RequireModule("pharma_tour_plans")
  @Permissions("tour_plans.submit", "tour_plans.approve")
  async tourPlans(@Actor() actor: Principal, @Query() query: TourPlanQueryDto) {
    const r = await this.field.listTourPlans(actor, query);
    return paged(r.items, r.page, r.limit, r.total);
  }

  /** The caller's own plan for a month (default: this month). */
  @Get("tour-plans/mine")
  @RequireModule("pharma_tour_plans")
  @Permissions("tour_plans.submit")
  async myTourPlan(@Actor() actor: Principal, @Query() query: MonthQueryDto) {
    return ok(await this.field.myTourPlan(actor, query.month));
  }

  /** Saves every day of the caller's plan for a month (while it is a draft or was rejected). */
  @Put("tour-plans/mine")
  @RequireModule("pharma_tour_plans")
  @Permissions("tour_plans.submit")
  async saveTourPlan(@Actor() actor: Principal, @Body() dto: SaveTourPlanDto) {
    return ok(await this.field.saveTourPlan(actor, dto));
  }

  @Get("tour-plans/:id")
  @RequireModule("pharma_tour_plans")
  @Permissions("tour_plans.submit", "tour_plans.approve")
  async tourPlan(@Actor() actor: Principal, @Param() { id }: IdParam) {
    return ok(await this.field.getTourPlan(actor, id));
  }

  @Post("tour-plans/:id/submit")
  @RequireModule("pharma_tour_plans")
  @HttpCode(200)
  @Permissions("tour_plans.submit")
  async submitTourPlan(@Actor() actor: Principal, @Param() { id }: IdParam) {
    return ok(await this.field.submitTourPlan(actor, id));
  }

  @Post("tour-plans/:id/approve")
  @RequireModule("pharma_tour_plans")
  @HttpCode(200)
  @Permissions("tour_plans.approve")
  async approveTourPlan(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: ReviewDto) {
    return ok(await this.field.reviewTourPlan(actor, id, "approved", dto.note));
  }

  @Post("tour-plans/:id/reject")
  @RequireModule("pharma_tour_plans")
  @HttpCode(200)
  @Permissions("tour_plans.approve")
  async rejectTourPlan(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: RejectDto) {
    return ok(await this.field.reviewTourPlan(actor, id, "rejected", dto.note));
  }
}
