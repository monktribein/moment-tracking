import { Body, Get, Post, Query } from "@nestjs/common";
import { ok } from "../../../common/eco/http";
import type { Principal } from "../../rbac/domain/principal";
import { Actor, Permissions, RequireModule } from "../../rbac/presentation/decorators";
import { EcoController } from "../../rbac/presentation/eco-controller.decorator";
import { SalesTargetsService } from "../application/sales-targets.service";
import { TargetQueryDto, UpsertTargetDto } from "./sales.dto";

@RequireModule("sales")
@EcoController("sales/targets", "Eco Sor - Targets & Orders")
export class SalesTargetsController {
  constructor(private readonly targets: SalesTargetsService) {}

  @Get()
  @Permissions("targets.view")
  async overview(@Actor() actor: Principal, @Query() query: TargetQueryDto) {
    return ok(await this.targets.overview(actor, query));
  }

  @Post()
  @Permissions("targets.manage")
  async save(@Actor() actor: Principal, @Body() dto: UpsertTargetDto) {
    return ok(await this.targets.upsert(actor, dto));
  }
}
