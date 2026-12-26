import { Body, Get, HttpCode, Param, Patch, Post, Query } from "@nestjs/common";
import { ok, paged } from "../../../common/eco/http";
import { IdParam } from "../../../common/eco/params";
import type { Principal } from "../../rbac/domain/principal";
import { Actor, Permissions, RequireModule, RequireRoles } from "../../rbac/presentation/decorators";
import { EcoController } from "../../rbac/presentation/eco-controller.decorator";
import { LogisticsService } from "../application/logistics.service";
import { CreateShipmentDto, DeliverDto, DispatchDto, NoteDto, ReasonDto, ShipmentQueryDto, TransferDto } from "./logistics.dto";
import { CacheFor } from "../../../common/cache/cache.interceptor";

/** Logistics: shipments of approved orders (part of the Orders & payments module). */
@RequireModule("orders")
@EcoController("logistics", "Eco Sor - Logistics")
export class LogisticsController {
  constructor(private readonly logistics: LogisticsService) {}

  /** Counts for the dashboard: pending, dispatched, delivered, rejected, cancelled, overdue, today. */
  @Get("summary")
  @CacheFor(30)
  @Permissions("logistics.view")
  async summary(@Actor() actor: Principal) {
    return ok(await this.logistics.summary(actor));
  }

  @Get("staff")
  @Permissions("logistics.view")
  async staff(@Actor() actor: Principal) {
    return ok(await this.logistics.staff(actor));
  }

  /** Approved orders with no shipment in progress (the last one was cancelled). */
  @Get("awaiting")
  @RequireRoles("admin")
  @Permissions("logistics.manage")
  async awaiting(@Actor() actor: Principal) {
    return ok(await this.logistics.awaiting(actor));
  }

  @Get("shipments")
  @Permissions("logistics.view")
  async list(@Actor() actor: Principal, @Query() query: ShipmentQueryDto) {
    const r = await this.logistics.list(actor, query);
    return paged(r.items, r.page, r.limit, r.total);
  }

  /** Sends an approved order to logistics again. The Super Admin only. */
  @Post("shipments")
  @RequireRoles("admin")
  @Permissions("logistics.manage")
  async create(@Actor() actor: Principal, @Body() dto: CreateShipmentDto) {
    return ok(await this.logistics.create(actor, dto.requestId, dto.note));
  }

  @Get("shipments/:id")
  @Permissions("logistics.view")
  async get(@Actor() actor: Principal, @Param() { id }: IdParam) {
    return ok(await this.logistics.get(actor, id));
  }

  @Post("shipments/:id/dispatch")
  @HttpCode(200)
  @Permissions("logistics.manage")
  async dispatch(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: DispatchDto) {
    return ok(await this.logistics.dispatch(actor, id, dto));
  }

  @Patch("shipments/:id/dispatch")
  @Permissions("logistics.manage")
  async updateDispatch(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: DispatchDto) {
    return ok(await this.logistics.updateDispatch(actor, id, dto));
  }

  @Post("shipments/:id/deliver")
  @HttpCode(200)
  @Permissions("logistics.manage")
  async deliver(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: DeliverDto) {
    return ok(await this.logistics.deliver(actor, id, dto));
  }

  @Post("shipments/:id/reject")
  @HttpCode(200)
  @Permissions("logistics.manage")
  async reject(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: ReasonDto) {
    return ok(await this.logistics.reject(actor, id, dto));
  }

  @Post("shipments/:id/redispatch")
  @HttpCode(200)
  @Permissions("logistics.manage")
  async redispatch(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: NoteDto) {
    return ok(await this.logistics.redispatch(actor, id, dto.note));
  }

  @Post("shipments/:id/transfer")
  @HttpCode(200)
  @Permissions("logistics.manage")
  async transfer(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: TransferDto) {
    return ok(await this.logistics.transfer(actor, id, dto));
  }

  @Post("shipments/:id/cancel")
  @HttpCode(200)
  @Permissions("logistics.manage")
  async cancel(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: ReasonDto) {
    return ok(await this.logistics.cancel(actor, id, dto));
  }
}
