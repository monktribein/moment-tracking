import { Body, Get, Post, Query } from "@nestjs/common";
import { ok } from "../../../common/eco/http";
import type { Principal } from "../../rbac/domain/principal";
import { Actor, RequireRoles } from "../../rbac/presentation/decorators";
import { EcoController } from "../../rbac/presentation/eco-controller.decorator";
import { WeeklyPerformanceService } from "../application/weekly-performance.service";
import { UpsertPerformanceTargetDto, WeeklyPerformanceQueryDto } from "./weekly-performance.dto";
import { CacheFor } from "../../../common/cache/cache.interceptor";

/** Not tied to a module: it covers every employee, whichever modules the company has. */
@RequireRoles("admin")
@EcoController("performance", "Eco Sor - Weekly performance")
export class WeeklyPerformanceController {
  constructor(private readonly performance: WeeklyPerformanceService) {}

  /** Every employee's last 7 days against target; `low` marks those the Super Admin sees at sign-in. */
  @Get("weekly")
  @CacheFor(30)
  async weekly(@Actor() actor: Principal, @Query() query: WeeklyPerformanceQueryDto) {
    return ok(await this.performance.weekly(actor, query.to));
  }

  @Post("targets")
  async saveTarget(@Actor() actor: Principal, @Body() dto: UpsertPerformanceTargetDto) {
    return ok(await this.performance.saveTarget(actor, dto));
  }
}
