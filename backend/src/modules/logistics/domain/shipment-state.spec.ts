import { nextShipmentStatus } from "./shipment-state";

describe("shipment state machine", () => {
  it("follows pending -> dispatched -> delivered", () => {
    expect(nextShipmentStatus("pending", "dispatch")).toBe("dispatched");
    expect(nextShipmentStatus("dispatched", "deliver")).toBe("delivered");
    expect(nextShipmentStatus("pending", "deliver")).toBeNull();
  });

  it("a rejected shipment can be sent again or cancelled, not delivered", () => {
    expect(nextShipmentStatus("dispatched", "reject")).toBe("rejected");
    expect(nextShipmentStatus("rejected", "redispatch")).toBe("pending");
    expect(nextShipmentStatus("rejected", "cancel")).toBe("cancelled");
    expect(nextShipmentStatus("rejected", "deliver")).toBeNull();
  });

  it("delivered and cancelled are final", () => {
    for (const action of ["dispatch", "update", "deliver", "reject", "redispatch", "transfer", "cancel"] as const) {
      expect(nextShipmentStatus("delivered", action)).toBeNull();
      expect(nextShipmentStatus("cancelled", action)).toBeNull();
    }
  });

  it("transfer and update keep the status", () => {
    expect(nextShipmentStatus("pending", "transfer")).toBe("pending");
    expect(nextShipmentStatus("dispatched", "update")).toBe("dispatched");
    expect(nextShipmentStatus("pending", "update")).toBeNull();
  });
});
