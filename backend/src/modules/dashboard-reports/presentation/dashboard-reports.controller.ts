import { ForbiddenException, Get, Query, Res } from "@nestjs/common";
import type { Response } from "express";
import { ok, paged } from "../../../common/eco/http";
import { can, type Principal } from "../../rbac/domain/principal";
import { isCustomRole } from "../../rbac/domain/rbac.constants";
import { Actor, CUSTOM_ROLES, Permissions, RequireModule, RequireRoles } from "../../rbac/presentation/decorators";
import { EcoController } from "../../rbac/presentation/eco-controller.decorator";
import { DashboardService } from "../application/dashboard.service";
import { REPORT_SECTIONS, ReportsService } from "../application/reports.service";
import { ReportQueryDto } from "./reports.dto";
import { CacheFor } from "../../../common/cache/cache.interceptor";

@CacheFor(30)
@EcoController("dashboard", "Eco Sor - Dashboard")
export class DashboardController {
  constructor(private readonly dashboard: DashboardService) {}

  @Get("admin")
  @RequireRoles("admin")
  @Permissions("dashboard.view")
  async admin(@Actor() actor: Principal) {
    return ok(await this.dashboard.admin(actor));
  }

  @Get("sales-manager")
  @RequireModule("sales")
  @RequireRoles("sales_manager")
  @Permissions("dashboard.view")
  async salesManager(@Actor() actor: Principal) {
    return ok(await this.dashboard.salesManager(actor));
  }

  /** Tele-sales and field sales: their own distributors, visits, follow-ups and calls. */
  @Get("tele-sales")
  @RequireModule("sales")
  @RequireRoles("tele_sales", "field_sales")
  @Permissions("dashboard.view")
  async teleSales(@Actor() actor: Principal) {
    return ok(await this.dashboard.teleSales(actor));
  }

  @Get("support-manager")
  @RequireModule("service")
  @RequireRoles("support_manager")
  @Permissions("dashboard.view")
  async supportManager(@Actor() actor: Principal) {
    return ok(await this.dashboard.supportManager(actor));
  }

  @Get("hr")
  @RequireModule("hr")
  @RequireRoles("hr")
  @Permissions("dashboard.view")
  async hr(@Actor() actor: Principal) {
    return ok(await this.dashboard.hr(actor));
  }

  @Get("distributor")
  @RequireModule("orders")
  @RequireRoles("distributor")
  @Permissions("dashboard.view")
  async distributor(@Actor() actor: Principal) {
    return ok(await this.dashboard.distributor(actor));
  }

  @Get("orders")
  @RequireModule("orders")
  @RequireRoles("sales_manager", CUSTOM_ROLES)
  @Permissions("purchases.view")
  async orders(@Actor() actor: Principal) {
    return ok(await this.dashboard.orders(actor));
  }
}

/** What a custom role needs besides reports.view: the permission for the same records on their own page. */
const SECTION_PERMISSION: Record<string, string> = {
  "sales.visits": "visits.view",
  "sales.calls": "calls.log",
  "sales.followups": "followups.manage",
  "sales.distributors": "distributors.view",
  "purchases.requests": "purchases.view",
  "purchases.payments": "payments.verify",
  "service.complaints": "complaints.view",
  "service.engineers": "complaints.assign",
  "hr.attendance": "attendance.view",
  "hr.expenses": "expenses.approve",
  "hr.leaves": "leaves.approve",
  "hr.payroll": "payroll.manage",
};

@CacheFor(30)
@EcoController("reports", "Eco Sor - Reports")
export class ReportsController {
  constructor(private readonly reports: ReportsService) {}

  private async respond(actor: Principal, section: string, query: ReportQueryDto, res: Response) {
    const csv = query.format === "csv";
    if (csv && !can(actor, "reports.export")) throw new ForbiddenException("You do not have permission to export reports");
    if (isCustomRole(actor.role)) {
      const needed = SECTION_PERMISSION[`${section}.${query.section ?? REPORT_SECTIONS[section][0]}`];
      if (needed && !can(actor, needed)) throw new ForbiddenException("Your role cannot open this report");
    }
    const result = await this.reports.run(actor, section, query, csv);
    if (!csv) return { ...paged(result.rows, result.page, result.limit, result.total), section: result.section, columns: result.columns, summary: result.summary };
    res.set({ "Content-Type": "text/csv; charset=utf-8", "Content-Disposition": `attachment; filename="${section}-${result.section}-${new Date().toISOString().slice(0, 10)}.csv"`, "Cache-Control": "no-store", ...(result.truncated ? { "X-Report-Truncated": "true" } : {}) });
    res.send(this.reports.csv(result));
    return undefined;
  }

  /** section = visits | calls | followups | distributors. */
  @Get("sales")
  @RequireModule("sales")
  @RequireRoles("sales_manager", CUSTOM_ROLES)
  @Permissions("reports.view")
  sales(@Actor() actor: Principal, @Query() query: ReportQueryDto, @Res({ passthrough: true }) res: Response) {
    return this.respond(actor, "sales", query, res);
  }

  /** section = requests | payments. origin = employee | distributor. */
  @Get("purchases")
  @RequireModule("orders")
  @RequireRoles("sales_manager", CUSTOM_ROLES)
  @Permissions("reports.view")
  purchases(@Actor() actor: Principal, @Query() query: ReportQueryDto, @Res({ passthrough: true }) res: Response) {
    return this.respond(actor, "purchases", query, res);
  }

  /** section = complaints | engineers. */
  @Get("service")
  @RequireModule("service")
  @RequireRoles("support_manager", CUSTOM_ROLES)
  @Permissions("reports.view")
  service(@Actor() actor: Principal, @Query() query: ReportQueryDto, @Res({ passthrough: true }) res: Response) {
    return this.respond(actor, "service", query, res);
  }

  /** section = attendance | expenses | leaves | payroll. */
  @Get("hr")
  @RequireModule("hr")
  @RequireRoles("hr", CUSTOM_ROLES)
  @Permissions("reports.view")
  hr(@Actor() actor: Principal, @Query() query: ReportQueryDto, @Res({ passthrough: true }) res: Response) {
    return this.respond(actor, "hr", query, res);
  }
}
