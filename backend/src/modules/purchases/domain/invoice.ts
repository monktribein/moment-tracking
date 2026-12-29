/**
 * The invoice of a distributor's order. It is worked out once, from the prices frozen in the order and the
 * company's invoice details, and kept as it was: later changes of a price, an address or the GST rate do not touch it.
 * Product prices are what the distributor pays, so GST is inside them; the invoice shows how much of it is tax.
 */

export interface InvoiceSettings {
  legalName: string;
  address: string;
  gstin: string;
  phone: string;
  /** GST inside the product prices, in percent. null: the invoice shows no tax. */
  gstPercent: number | null;
  hsnInverter: string;
  hsnBattery: string;
  note: string;
}

export const NO_INVOICE_SETTINGS: InvoiceSettings = { legalName: "", address: "", gstin: "", phone: "", gstPercent: null, hsnInverter: "", hsnBattery: "", note: "" };

export const GSTIN = /^\d{2}[A-Z]{5}\d{4}[A-Z][1-9A-Z]Z[0-9A-Z]$/;

/** GST state codes: the first two digits of a GSTIN. */
const STATES: Record<string, string> = {
  "01": "Jammu and Kashmir", "02": "Himachal Pradesh", "03": "Punjab", "04": "Chandigarh", "05": "Uttarakhand", "06": "Haryana", "07": "Delhi", "08": "Rajasthan", "09": "Uttar Pradesh",
  "10": "Bihar", "11": "Sikkim", "12": "Arunachal Pradesh", "13": "Nagaland", "14": "Manipur", "15": "Mizoram", "16": "Tripura", "17": "Meghalaya", "18": "Assam", "19": "West Bengal",
  "20": "Jharkhand", "21": "Odisha", "22": "Chhattisgarh", "23": "Madhya Pradesh", "24": "Gujarat", "26": "Dadra and Nagar Haveli and Daman and Diu", "27": "Maharashtra", "29": "Karnataka",
  "30": "Goa", "31": "Lakshadweep", "32": "Kerala", "33": "Tamil Nadu", "34": "Puducherry", "35": "Andaman and Nicobar Islands", "36": "Telangana", "37": "Andhra Pradesh", "38": "Ladakh",
};
const plain = (s: string) => s.toLowerCase().replace(/&/g, "and").replace(/[^a-z]/g, "");

/** The state code of a GSTIN, or of a state written by hand; null when neither tells it. */
export function stateCode(gstin: string | null | undefined, state: string | null | undefined): string | null {
  const g = String(gstin ?? "").trim().toUpperCase();
  if (GSTIN.test(g) && STATES[g.slice(0, 2)]) return g.slice(0, 2);
  const name = plain(String(state ?? ""));
  return (name && Object.entries(STATES).find(([, s]) => plain(s) === name)?.[0]) || null;
}

/** What is wrong with the company's invoice details, or null. */
export function settingsProblem(s: InvoiceSettings): string | null {
  if (!s.legalName) return "Enter the company name to print on the invoice";
  if (!s.address) return "Enter the company address to print on the invoice";
  if (s.gstin && (!GSTIN.test(s.gstin) || !STATES[s.gstin.slice(0, 2)])) return "The GSTIN is not valid. It has 15 letters and digits, e.g. 08ABCDE1234F1Z5";
  if (s.gstPercent !== null && !s.gstin) return "GST can be shown only with the company's GSTIN";
  return null;
}

export interface InvoiceLine {
  name: string;
  model: string;
  sku: string;
  hsn: string;
  quantity: number;
  unitPrice: number;
  amount: number;
}

export interface Invoice {
  number: string;
  date: string;
  orderNo: string;
  seller: { name: string; address: string; gstin: string; phone: string };
  buyer: { name: string; address: string; gstin: string; phone: string };
  lines: InvoiceLine[];
  total: number;
  /** null: no tax on this invoice. */
  tax: { percent: number; taxable: number; cgst: number; sgst: number; igst: number; placeOfSupply: string } | null;
  payment: { amount: number; method: string; reference: string; date: string } | null;
  note: string;
}

export const rupees = (n: number): number => Math.round((n + Number.EPSILON) * 100) / 100;

/** The tax inside [total]. In the seller's own state it is two equal halves (CGST and SGST), otherwise IGST. */
export function taxInside(total: number, percent: number, sameState: boolean): { taxable: number; cgst: number; sgst: number; igst: number } {
  const tax = total - total / (1 + percent / 100);
  if (!sameState) {
    const igst = rupees(tax);
    return { taxable: rupees(total - igst), cgst: 0, sgst: 0, igst };
  }
  const half = rupees(tax / 2);
  return { taxable: rupees(total - 2 * half), cgst: half, sgst: half, igst: 0 };
}

export interface InvoiceInput {
  date: string;
  orderNo: string;
  settings: InvoiceSettings;
  distributor: { firmName: string; address: string | null; city: string | null; state: string | null; pin: string | null; gstin: string | null; mobile: string | null };
  items: { quantity: number; productSnapshot: Record<string, unknown> }[];
  payment: Invoice["payment"];
}

/** The invoice without its number, or a text that says why it cannot be made. */
export function buildInvoice(x: InvoiceInput): Omit<Invoice, "number"> | string {
  const s = x.settings;
  if (settingsProblem(s)) return "First fill in your company's invoice details (dashboard: Orders & payments > Invoice details)";
  const lines: InvoiceLine[] = [];
  for (const i of x.items) {
    const p = i.productSnapshot;
    if (typeof p.price !== "number") return `${String(p.name)} had no price when this order was placed, so the invoice cannot be made here. Record the number of your own invoice instead.`;
    lines.push({
      name: String(p.name ?? ""), model: String(p.model ?? ""), sku: String(p.sku ?? ""),
      hsn: p.category === "battery" ? s.hsnBattery : p.category === "inverter" ? s.hsnInverter : "",
      quantity: i.quantity, unitPrice: p.price, amount: rupees(p.price * i.quantity),
    });
  }
  const total = rupees(lines.reduce((sum, l) => sum + l.amount, 0));
  if (!(total > 0)) return "The order has no amount to invoice";
  const d = x.distributor;
  let tax: Invoice["tax"] = null;
  if (s.gstPercent !== null) {
    const to = stateCode(d.gstin, d.state);
    if (!to) return "Add the distributor's GSTIN or state first: it decides between CGST + SGST and IGST";
    tax = { percent: s.gstPercent, ...taxInside(total, s.gstPercent, to === s.gstin.slice(0, 2)), placeOfSupply: `${STATES[to]} (${to})` };
  }
  return {
    date: x.date,
    orderNo: x.orderNo,
    seller: { name: s.legalName, address: s.address, gstin: s.gstin, phone: s.phone },
    buyer: { name: d.firmName, address: [d.address, d.city, d.state, d.pin].filter(Boolean).join(", "), gstin: d.gstin ?? "", phone: d.mobile ?? "" },
    lines, total, tax, payment: x.payment, note: s.note,
  };
}

// ------------------------------------------------------------------ the page

const esc = (s: unknown) => String(s ?? "").replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const inr = (n: number) => `₹${n.toLocaleString("en-IN", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
const shown = (day: string) => day.split("-").reverse().join("-");

/** The invoice as a page to read, print or save as a PDF. [nonce] lets its one script run: the print button. */
export function invoicePage(v: Invoice, nonce: string): string {
  const party = (title: string, p: Invoice["seller"]) =>
    `<div><h2>${title}</h2><b>${esc(p.name)}</b>${p.address ? `<br>${esc(p.address)}` : ""}${p.phone ? `<br>Phone: ${esc(p.phone)}` : ""}${p.gstin ? `<br>GSTIN: ${esc(p.gstin)}` : ""}</div>`;
  const row = (label: string, amount: number, strong = false) => `<tr${strong ? ' class="total"' : ""}><td>${label}</td><td class="n">${inr(amount)}</td></tr>`;
  const hsn = v.lines.some((l) => l.hsn);
  const t = v.tax;
  const title = t ? "Tax Invoice" : "Invoice";
  return `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta name="robots" content="noindex"><title>${esc(v.number)}</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#eef1f4;color:#16202b;font:14px/1.45 system-ui,"Segoe UI",Roboto,sans-serif}
main{max-width:800px;margin:16px auto;background:#fff;padding:28px}h1{margin:0;font-size:24px}h2{margin:0 0 4px;font-size:12px;color:#5b6876}
header,.parties{display:flex;flex-wrap:wrap;justify-content:space-between;gap:18px;margin-bottom:20px}.parties>div{flex:1 1 240px;overflow-wrap:anywhere}header div:last-child{text-align:right}
table{width:100%;border-collapse:collapse}th,td{padding:8px 6px;border-bottom:1px solid #d9dfe5;text-align:left;vertical-align:top}th{font-size:12px;color:#5b6876}.n{text-align:right;white-space:nowrap}
small{color:#5b6876}.sums{max-width:340px;margin:14px 0 18px auto}.total td{font-weight:700;font-size:17px;border-bottom:0}
.bar{text-align:center;padding:16px 16px 0}button{font:600 15px system-ui,sans-serif;background:#0d7a6c;color:#fff;border:0;border-radius:8px;padding:12px 20px}
@media(max-width:520px){main{margin:12px 0;padding:18px 14px}th,td{padding:8px 3px;font-size:13px}}
@media print{body{background:#fff}main{margin:0;max-width:none;padding:0}.bar{display:none}tr{break-inside:avoid}}
</style></head><body>
<div class="bar"><button id="print" type="button">Print or save as PDF</button></div>
<main>
<header><div><h1>${title}</h1></div><div><b>${esc(v.number)}</b><br>Date: ${shown(v.date)}<br>Order: ${esc(v.orderNo)}</div></header>
<section class="parties">${party("From", v.seller)}${party("Bill to", v.buyer)}</section>
${t ? `<p>Place of supply: ${esc(t.placeOfSupply)}<br>Tax payable on reverse charge: No</p>` : ""}
<table><thead><tr><th>#</th><th>Product</th>${hsn ? "<th>HSN</th>" : ""}<th class="n">Qty</th><th class="n">Price</th><th class="n">Amount</th></tr></thead><tbody>
${v.lines.map((l, i) => `<tr><td>${i + 1}</td><td>${esc(l.name)}<br><small>${esc([l.model, l.sku].filter(Boolean).join(" · "))}</small></td>${hsn ? `<td>${esc(l.hsn)}</td>` : ""}<td class="n">${l.quantity}</td><td class="n">${inr(l.unitPrice)}</td><td class="n">${inr(l.amount)}</td></tr>`).join("\n")}
</tbody></table>
<table class="sums"><tbody>
${t ? row("Taxable value", t.taxable) + (t.igst ? row(`IGST ${t.percent}%`, t.igst) : row(`CGST ${t.percent / 2}%`, t.cgst) + row(`SGST ${t.percent / 2}%`, t.sgst)) : ""}
${row("Total", v.total, true)}
</tbody></table>
${t ? "<p><small>Prices include GST.</small></p>" : ""}
${v.payment ? `<p>Payment received: ${inr(v.payment.amount)} on ${shown(v.payment.date)} (${esc(v.payment.method.replace(/_/g, " ").toUpperCase())}, ref. ${esc(v.payment.reference)})</p>` : ""}
${v.note ? `<p>${esc(v.note).replace(/\n/g, "<br>")}</p>` : ""}
<p><small>This invoice was made by computer.</small></p>
</main>
<script nonce="${nonce}">document.getElementById("print").addEventListener("click",function(){window.print()})</script>
</body></html>`;
}
