import { ForbiddenException } from "@nestjs/common";
import {
  COMPANY_MODULES,
  MODULE_DISABLED_CODE,
  disabledModulesFor,
  enabledModules,
  moduleDisabled,
  moduleDisabledMessage,
} from "./company-modules";

describe("company modules", () => {
  it("gives a company with nothing stored every module", () => {
    expect(enabledModules(null)).toEqual([...COMPANY_MODULES]);
    expect(enabledModules(undefined)).toEqual([...COMPANY_MODULES]);
    expect(enabledModules([])).toEqual([...COMPANY_MODULES]);
  });

  it("leaves out the switched-off modules, in the catalogue order", () => {
    expect(enabledModules(["hr", "sales"])).toEqual(["orders", "service", "field_tracking"]);
    expect(enabledModules(["unknown"])).toEqual([...COMPANY_MODULES]);
  });

  it("stores the complement of the modules the company may use, ignoring unknown names", () => {
    expect(disabledModulesFor(["hr", "sales"])).toEqual(["orders", "service", "field_tracking"]);
    expect(disabledModulesFor([...COMPANY_MODULES])).toEqual([]);
    expect(disabledModulesFor([])).toEqual([...COMPANY_MODULES]);
    expect(disabledModulesFor(["payroll"])).toEqual([...COMPANY_MODULES]);
    expect(enabledModules(disabledModulesFor(["service", "orders"]))).toEqual(["orders", "service"]);
  });

  it("answers a switched-off module with a 403 that names it and carries MODULE_DISABLED", () => {
    const error = moduleDisabled("sales", "orders");
    expect(error).toBeInstanceOf(ForbiddenException);
    expect(error.getResponse()).toEqual({
      message: "The Sales or Orders & payments module is not enabled for your company. Contact the platform owner.",
      code: MODULE_DISABLED_CODE,
    });
    expect(moduleDisabledMessage(["field_tracking"])).toMatch(/^The Field tracking module is not enabled/);
  });
});
