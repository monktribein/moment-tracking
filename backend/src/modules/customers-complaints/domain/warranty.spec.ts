import { addMonths, reminderStage, serviceBlock, startWarranty, warrantyView } from "./warranty";

const today = "2026-06-15";

describe("warranty rules", () => {
  it("adds months, clamping to the end of a shorter month", () => {
    expect(addMonths("2026-01-10", 12)).toBe("2027-01-10");
    expect(addMonths("2026-01-31", 1)).toBe("2026-02-28");
  });

  it("starts at once only with a bill, within 30 days, for a model with a warranty period", () => {
    const claim = { purchaseDate: "2026-05-16", hasBill: true, warrantyMonths: 24, today };
    expect(startWarranty(claim)).toMatchObject({ warrantyStatus: "eligible", warrantyEndDate: "2028-05-16" });
    expect(startWarranty({ ...claim, purchaseDate: "2026-05-15" })).toMatchObject({ warrantyStatus: "not_eligible", warrantyReason: "claim_window_closed" });
    expect(startWarranty({ ...claim, hasBill: false }).warrantyStatus).toBe("pending");
    expect(startWarranty({ ...claim, warrantyMonths: null }).warrantyStatus).toBe("pending");
    expect(startWarranty({ ...claim, purchaseDate: null }).warrantyStatus).toBe("pending");
  });

  it("counts the end date as covered and blocks service after it", () => {
    const p = { warrantyStatus: "eligible", warrantyEndDate: today };
    expect(warrantyView(p, today)).toEqual({ warrantyState: "active", warrantyDaysLeft: 0 });
    expect(serviceBlock(p, today)).toBeNull();
    expect(serviceBlock(p, "2026-06-16")?.code).toBe("OUT_OF_WARRANTY");
    expect(serviceBlock({ warrantyStatus: "pending" }, today)).toBeNull();
    expect(serviceBlock({ warrantyStatus: "pending", warrantyReason: "bill_review" }, today)?.code).toBe("BILL_UNDER_REVIEW");
  });

  it("picks the reminder for the days left", () => {
    expect([31, 30, 16, 15, 7, 2, 1, 0, -1].map(reminderStage)).toEqual([null, 30, 30, 15, 7, 7, 1, 1, 0]);
  });
});
