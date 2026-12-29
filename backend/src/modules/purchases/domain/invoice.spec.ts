import { buildInvoice, invoicePage, NO_INVOICE_SETTINGS, settingsProblem, stateCode, taxInside, type InvoiceInput } from "./invoice";

const settings = { ...NO_INVOICE_SETTINGS, legalName: "Eco Test", address: "Jaipur", gstin: "08ABCDE1234F1Z5", gstPercent: 18 };
const input: InvoiceInput = {
  date: "2026-12-29", orderNo: "PR-2026-000001", settings,
  distributor: { firmName: "Shop", address: "Main Road", city: "Jaipur", state: "rajasthan", pin: null, gstin: null, mobile: null },
  items: [{ quantity: 3, productSnapshot: { name: "Inverter", model: "M", sku: "S", category: "inverter", price: 1180 }, }],
  payment: null,
};

describe("order invoice", () => {
  it("splits the tax inside a total so that the parts always add up", () => {
    expect(taxInside(118, 18, false)).toEqual({ taxable: 100, cgst: 0, sgst: 0, igst: 18 });
    for (const total of [0.01, 1, 99.99, 26599.97, 12345678.91])
      for (const same of [true, false]) {
        const t = taxInside(total, 18, same);
        expect(t.taxable + t.cgst + t.sgst + t.igst).toBeCloseTo(total, 6);
        expect(t.cgst).toBe(t.sgst);
      }
  });

  it("finds the state from the GSTIN first, then from its name", () => {
    expect(stateCode("24ABCDE1234F1Z5", "Rajasthan")).toBe("24");
    expect(stateCode(null, " uttar  pradesh ")).toBe("09");
    expect(stateCode("nonsense", "Jammu & Kashmir")).toBe("01");
    expect(stateCode(null, "Somewhere")).toBeNull();
  });

  it("charges CGST + SGST in the seller's state", () => {
    expect(buildInvoice(input)).toMatchObject({ total: 3540, tax: { taxable: 3000, cgst: 270, sgst: 270, igst: 0, placeOfSupply: "Rajasthan (08)" } });
  });

  it("shows no tax without a GST rate, and is then not called a tax invoice", () => {
    const v = buildInvoice({ ...input, settings: { ...settings, gstin: "", gstPercent: null }, distributor: { ...input.distributor, state: null } });
    if (typeof v === "string") throw new Error(v);
    expect(v.tax).toBeNull();
    const page = invoicePage({ number: "INV-2026-000001", ...v }, "n");
    expect(page).toContain("<h1>Invoice</h1>");
    expect(page).not.toContain("GST");
  });

  it("says what is missing", () => {
    expect(buildInvoice({ ...input, settings: NO_INVOICE_SETTINGS })).toMatch(/invoice details/);
    expect(buildInvoice({ ...input, items: [{ quantity: 1, productSnapshot: { name: "Old one" } }] })).toMatch(/^Old one had no price/);
    expect(buildInvoice({ ...input, items: [{ quantity: 1, productSnapshot: { name: "Free", price: 0 } }] })).toMatch(/no amount/);
    expect(settingsProblem({ ...settings, gstin: "" })).toMatch(/GSTIN/);
    expect(settingsProblem(settings)).toBeNull();
  });
});
