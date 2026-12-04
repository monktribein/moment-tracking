import { slugFromName, slugProblem } from "./company-slug";

describe("company web names", () => {
  it("makes a web name from the company name", () => {
    expect(slugFromName("Indopride pharma")).toBe("indopride-pharma");
    expect(slugFromName("  Eco Sor Solution. ")).toBe("eco-sor-solution");
    expect(slugFromName("A & B Pvt. Ltd.")).toBe("a-b-pvt-ltd");
    expect(slugFromName("Café Médical")).toBe("cafe-medical");
  });

  it("never gives a dashboard page name or an empty one", () => {
    expect(slugFromName("Leads")).toBe("leads-company");
    expect(slugFromName("!!")).toBe("company");
    expect(slugFromName("x".repeat(80))).toHaveLength(60);
  });

  it("checks a typed web name", () => {
    expect(slugProblem("indopride")).toBeNull();
    expect(slugProblem("indo-pride-2")).toBeNull();
    expect(slugProblem("Indopride")).not.toBeNull();
    expect(slugProblem("indo--pride")).not.toBeNull();
    expect(slugProblem("-indo")).not.toBeNull();
    expect(slugProblem("a")).not.toBeNull();
    expect(slugProblem("hr")).toMatch(/dashboard/);
  });
});
