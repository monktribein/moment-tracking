import { createHmac, randomBytes, timingSafeEqual } from "node:crypto";
import { BadRequestException, ConflictException, Injectable, NotFoundException } from "@nestjs/common";
import { todayIst } from "../../../common/eco/http";
import { type Db, SqlService } from "../../../database/sql/sql.service";
import { AuditService } from "../../audit/application/audit.service";
import { WhatsAppService } from "../../notifications/application/whatsapp.service";
import type { Principal } from "../../rbac/domain/principal";
import { buildInvoice, invoicePage, NO_INVOICE_SETTINGS, settingsProblem, type Invoice, type InvoiceSettings } from "../domain/invoice";
import type { InvoiceSettingsDto } from "../presentation/purchases.dto";
import { assertCanSee, loadDetail, lockRequest } from "./purchase-ledger";

const KEY = "invoice.details";
/** Long enough to read, print or save it. */
const LINK_SECONDS = 15 * 60;

/** Invoices of distributors' orders, and the company details printed on them. */
@Injectable()
export class InvoicesService {
  private readonly secret = process.env.STORAGE_SIGNING_SECRET || process.env.JWT_SECRET || "development-only-secret";

  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
    private readonly whatsapp: WhatsAppService,
  ) {}

  /** The saved details; before the first save, the company's name alone. */
  async settings(companyId: string, db: Db = this.sql): Promise<InvoiceSettings> {
    const row = await db.one<{ value: Partial<InvoiceSettings> | null; name: string }>(
      `SELECT c.name, (SELECT s.value FROM leads.system_settings s WHERE s.company_id = c.id AND s.key = $2) AS value FROM leads.companies c WHERE c.id = $1`,
      [companyId, KEY],
    );
    return { ...NO_INVOICE_SETTINGS, legalName: row?.name ?? "", ...(row?.value ?? {}) };
  }

  async saveSettings(actor: Principal, dto: InvoiceSettingsDto): Promise<InvoiceSettings> {
    const next: InvoiceSettings = {
      legalName: dto.legalName, address: dto.address, gstin: (dto.gstin ?? "").toUpperCase(), phone: dto.phone ?? "", gstPercent: dto.gstPercent ?? null,
      hsnInverter: dto.hsnInverter ?? "", hsnBattery: dto.hsnBattery ?? "", note: dto.note ?? "",
    };
    const problem = settingsProblem(next);
    if (problem) throw new BadRequestException(problem);
    return this.sql.tx(async (db) => {
      const before = await this.settings(actor.companyId, db);
      await db.exec(
        `INSERT INTO leads.system_settings (company_id, key, value, description, updated_by) VALUES ($1, $2, $3::jsonb, 'Company details and GST printed on order invoices', $4)
         ON CONFLICT (company_id, key) DO UPDATE SET value = excluded.value, updated_by = excluded.updated_by`,
        [actor.companyId, KEY, JSON.stringify(next), actor.id],
      );
      await this.audit.log(actor, "settings.invoice_changed", "system_settings", null, before, next, null, db);
      return next;
    });
  }

  /** Makes the invoice of an approved order, once. Its number also becomes the order's invoice reference. */
  async create(actor: Principal, id: string) {
    const out = await this.sql.tx(async (db) => {
      const r = await lockRequest(db, actor.companyId, id);
      assertCanSee(actor, r);
      if (r.invoice) throw new ConflictException(`Invoice ${r.invoice.number} was already made for this order`);
      if (!["approved", "processed"].includes(r.status)) throw new ConflictException("An invoice can be made only for an approved order");
      if (r.externalInvoiceRef) throw new ConflictException(`This order already has the invoice reference ${r.externalInvoiceRef}`);
      const detail = await loadDetail(db, actor.companyId, id);
      const distributor = await db.one<any>(`SELECT firm_name, address, city, state, pin, gstin, mobile, user_id FROM leads.distributors WHERE id = $1`, [r.distributorId]);
      const pay = await db.one<{ amount: number; method: string; reference: string; date: string }>(
        `SELECT amount, method, utr_raw AS reference, to_char(payment_date::date, 'YYYY-MM-DD') AS date FROM leads.purchase_payments WHERE request_id = $1 AND is_active AND status = 'verified'`,
        [id],
      );
      const draft = buildInvoice({ date: todayIst(), orderNo: r.requestNo, settings: await this.settings(actor.companyId, db), distributor, items: detail.items, payment: pay });
      if (typeof draft === "string") throw new BadRequestException(draft);
      // The number is taken last, in this transaction: a refused invoice leaves no gap.
      const no = await db.one<{ n: string }>(`SELECT leads.next_doc_no($1, 'INV', $2::int) AS n`, [actor.companyId, Number(draft.date.slice(0, 4))]);
      const invoice: Invoice = { number: no!.n, ...draft };
      await db.exec(`UPDATE leads.purchase_requests SET invoice = $2::jsonb, external_invoice_ref = $3 WHERE id = $1`, [id, JSON.stringify(invoice), invoice.number]);
      await this.audit.log(actor, "purchase.invoice_created", "purchase_request", id, null, { number: invoice.number, total: invoice.total }, null, db);
      return { r, invoice, distributorUserId: distributor.userId as string | null, detail: await loadDetail(db, actor.companyId, id) };
    });
    await this.whatsapp.notifyUsers([out.distributorUserId ?? "", out.r.creatorUserId].filter((u) => u !== actor.id), {
      companyId: actor.companyId, event: "invoice_ready", title: "Invoice ready", body: `${out.invoice.number} · order ${out.r.requestNo}`, entity: "purchase_request", entityId: id,
    });
    return out.detail;
  }

  // ------------------------------------------------------------------ the page
  private signature(id: string, exp: number): string {
    return createHmac("sha256", this.secret).update(`purchase-invoice:${id}:${exp}`).digest("hex");
  }

  /** Where someone who may see the order can open its invoice, on this same API address, for a few minutes. */
  async link(actor: Principal, id: string) {
    const detail = await loadDetail(this.sql, actor.companyId, id);
    assertCanSee(actor, detail);
    if (!detail.hasInvoice) throw new NotFoundException("No invoice was made here for this order");
    const exp = Math.floor(Date.now() / 1000) + LINK_SECONDS;
    return { path: `/v1/purchase-invoices/view?id=${id}&exp=${exp}&sig=${this.signature(id, exp)}`, expiresAt: new Date(exp * 1000).toISOString() };
  }

  /** The page behind a valid, unexpired link. */
  async page(id: string, exp: number, sig: string): Promise<{ html: string; nonce: string }> {
    const expected = Buffer.from(this.signature(id, exp));
    const given = Buffer.from(sig);
    const valid = exp * 1000 >= Date.now() && expected.length === given.length && timingSafeEqual(expected, given);
    const row = valid ? await this.sql.one<{ invoice: Invoice | null }>(`SELECT invoice FROM leads.purchase_requests WHERE id = $1`, [id]) : null;
    if (!row?.invoice) throw new NotFoundException("This link is invalid or has expired. Open the invoice from the order again.");
    const nonce = randomBytes(16).toString("base64");
    return { html: invoicePage(row.invoice, nonce), nonce };
  }
}
