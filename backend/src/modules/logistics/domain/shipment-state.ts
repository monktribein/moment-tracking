/**
 * Shipment state machine (logistics).
 *
 *   pending -> dispatched -> delivered
 *   pending | dispatched -> rejected -> (redispatch) -> pending
 *   pending | dispatched | rejected -> cancelled
 *
 * delivered and cancelled are final. "update" edits the dispatch details of a dispatched
 * shipment and "transfer" hands it to another logistics employee; neither changes the status.
 */
export const SHIPMENT_STATUSES = ["pending", "dispatched", "delivered", "rejected", "cancelled"] as const;
export type ShipmentStatus = (typeof SHIPMENT_STATUSES)[number];

export type ShipmentAction = "dispatch" | "update" | "deliver" | "reject" | "redispatch" | "transfer" | "cancel";

export const SHIPMENT_TRANSITIONS: Record<ShipmentAction, { from: ShipmentStatus[]; to: ShipmentStatus | "same" }> = {
  dispatch: { from: ["pending"], to: "dispatched" },
  update: { from: ["dispatched"], to: "same" },
  deliver: { from: ["dispatched"], to: "delivered" },
  reject: { from: ["pending", "dispatched"], to: "rejected" },
  redispatch: { from: ["rejected"], to: "pending" },
  transfer: { from: ["pending", "dispatched", "rejected"], to: "same" },
  cancel: { from: ["pending", "dispatched", "rejected"], to: "cancelled" },
};

export const FINAL_SHIPMENT_STATUSES: ShipmentStatus[] = ["delivered", "cancelled"];

/** The status after the action, or null when the shipment is in the wrong state for it. */
export function nextShipmentStatus(from: string, action: ShipmentAction): ShipmentStatus | null {
  const rule = SHIPMENT_TRANSITIONS[action];
  if (!rule.from.includes(from as ShipmentStatus)) return null;
  return rule.to === "same" ? (from as ShipmentStatus) : rule.to;
}

export const SHIPMENT_STATUS_LABEL: Record<ShipmentStatus, string> = {
  pending: "Pending dispatch",
  dispatched: "Dispatched",
  delivered: "Delivered",
  rejected: "Rejected",
  cancelled: "Cancelled",
};
