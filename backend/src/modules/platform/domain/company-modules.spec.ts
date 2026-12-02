import { ForbiddenException } from "@nestjs/common";
import {
  INDUSTRY_MODULES,
  MODULE_DISABLED_CODE,
  disabledModulesFor,
  enabledModules,
  industryOf,
  moduleDisabled,
  moduleDisabledMessage,
  moduleDependencyProblem,
} from "./company-modules";

const MARKETING = [...INDUSTRY_MODULES.marketing];
const PHARMA = [...INDUSTRY_MODULES.pharma];

describe("company modules", () => {
  it("treats a company stored before industries existed as marketing", () => {
    expect(industryOf(undefined)).toBe("marketing");
    expect(industryOf(null)).toBe("marketing");
    expect(industryOf("anything")).toBe("marketing");
    expect(industryOf("pharma")).toBe("pharma");
  });

  it("gives a company with nothing stored every module of its industry", () => {
    expect(enabledModules(null)).toEqual(MARKETING);
    expect(enabledModules(undefined)).toEqual(MARKETING);
    expect(enabledModules([])).toEqual(MARKETING);
    expect(enabledModules(null, "pharma")).toEqual(PHARMA);
  });

  it("never gives a company the modules of the other industry", () => {
    for (const m of PHARMA.filter((x) => x !== "hr")) expect(enabledModules([], "marketing")).not.toContain(m);
    for (const m of ["sales", "orders", "service", "field_tracking"]) expect(enabledModules([], "pharma")).not.toContain(m);
  });

  it("leaves out the switched-off modules, in the catalogue order", () => {
    expect(enabledModules(["hr", "sales"])).toEqual(["orders", "service", "field_tracking"]);
    expect(enabledModules(["unknown"])).toEqual(MARKETING);
    expect(enabledModules(["hr", "pharma_dcr"], "pharma")).toEqual(["pharma_doctors", "pharma_trade", "pharma_products", "pharma_visits", "pharma_tour_plans"]);
  });

  it("stores the complement of the modules the company may use, ignoring unknown names", () => {
    expect(disabledModulesFor(["hr", "sales"])).toEqual(["orders", "service", "field_tracking"]);
    expect(disabledModulesFor(MARKETING)).toEqual([]);
    expect(disabledModulesFor([])).toEqual(MARKETING);
    expect(disabledModulesFor(["payroll"])).toEqual(MARKETING);
    expect(enabledModules(disabledModulesFor(["service", "orders"]))).toEqual(["orders", "service"]);
    expect(disabledModulesFor(["pharma_doctors", "pharma_visits", "sales"], "pharma")).toEqual(["pharma_trade", "pharma_products", "pharma_dcr", "pharma_tour_plans", "hr"]);
    expect(disabledModulesFor(PHARMA, "pharma")).toEqual([]);
  });

  it("answers a switched-off module with a 403 that names it and carries MODULE_DISABLED", () => {
    const error = moduleDisabled("sales", "orders");
    expect(error).toBeInstanceOf(ForbiddenException);
    expect(error.getResponse()).toEqual({
      message: "The Sales or Orders & payments module is not enabled for your company. Contact the platform owner.",
      code: MODULE_DISABLED_CODE,
    });
    expect(moduleDisabledMessage(["field_tracking"])).toMatch(/^The Field tracking module is not enabled/);
    expect(moduleDisabledMessage(["pharma_dcr"])).toMatch(/^The Daily Call Reports module is not enabled/);
  });
});

describe("module dependencies", () => {
  it("lets a module on only with what it needs", () => {
    expect(moduleDependencyProblem(["pharma_doctors", "pharma_visits", "pharma_dcr"])).toBeNull();
    expect(moduleDependencyProblem(["pharma_trade", "pharma_tour_plans"])).toBeNull();
    expect(moduleDependencyProblem(["pharma_doctors", "pharma_dcr"])).toBe("Daily Call Reports needs Field visits (GPS)");
    expect(moduleDependencyProblem(["pharma_visits"])).toBe("Field visits (GPS) needs Doctor CRM or Chemists & stockists");
    expect(moduleDependencyProblem(["sales", "orders"])).toBeNull();
  });

  it("reads the old single pharma module as every pharma module", () => {
    expect(enabledModules(["pharma"], "pharma")).toEqual(["hr"]);
    expect(disabledModulesFor(["pharma", "hr"], "pharma")).toEqual([]);
  });
});
