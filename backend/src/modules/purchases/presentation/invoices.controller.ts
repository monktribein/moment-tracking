import { Body, Get, Put, Query, Res } from "@nestjs/common";
import type { Response } from "express";
import { ok } from "../../../common/eco/http";
import type { Principal } from "../../rbac/domain/principal";
import { Actor, OpenRoute, Permissions, RequireModule } from "../../rbac/presentation/decorators";
import { EcoController } from "../../rbac/presentation/eco-controller.decorator";
import { InvoicesService } from "../application/invoices.service";
import { InvoiceLinkDto, InvoiceSettingsDto } from "./purchases.dto";

@EcoController("purchase-invoices", "Eco Sor - Order invoices")
export class InvoicesController {
  constructor(private readonly invoices: InvoicesService) {}

  /** The company details and GST printed on order invoices. */
  @Get("settings")
  @RequireModule("orders")
  @Permissions("settings.manage", "purchases.process")
  async settings(@Actor() actor: Principal) {
    return ok(await this.invoices.settings(actor.companyId));
  }

  @Put("settings")
  @RequireModule("orders")
  @Permissions("settings.manage")
  async save(@Actor() actor: Principal, @Body() dto: InvoiceSettingsDto) {
    return ok(await this.invoices.saveSettings(actor, dto));
  }

  /** The invoice as a page, for a valid signed link (see GET purchase-requests/:id/invoice). The link itself is the permission. */
  @Get("view")
  @OpenRoute()
  async view(@Query() query: InvoiceLinkDto, @Res() res: Response) {
    const { html, nonce } = await this.invoices.page(query.id, query.exp, query.sig);
    res
      .set({
        "Content-Type": "text/html; charset=utf-8",
        "Cache-Control": "private, no-store",
        "Referrer-Policy": "no-referrer",
        "Content-Security-Policy": `default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-${nonce}'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`,
      })
      .send(html);
  }
}
