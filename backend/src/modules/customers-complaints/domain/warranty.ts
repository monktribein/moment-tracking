import { addDays } from "../../../common/eco/http";

/** Days after buying within which a customer can claim the warranty. */
export const CLAIM_WINDOW_DAYS = 30;
/** A reminder goes out when this many days (or fewer) are left. */
export const REMINDER_DAYS = [30, 15, 7, 1] as const;
/** The reminder stage once the warranty has ended. */
export const EXPIRED_STAGE = 0;

export type WarrantyState = "active" | "expired" | "pending" | "not_covered";

export interface WarrantyFields {
  warrantyStatus: string;
  warrantyEndDate?: string | null;
  warrantyReason?: string | null;
}

const epochDay = (day: string): number => Date.parse(`${day}T00:00:00Z`) / 86_400_000;

/** `to` minus `from` in whole days (both YYYY-MM-DD). */
export const daysBetween = (from: string, to: string): number => Math.round(epochDay(to) - epochDay(from));

/** The same day `months` later; the last day of that month when it is shorter. */
export function addMonths(day: string, months: number): string {
  const [y, m, d] = day.split("-").map(Number);
  const last = new Date(Date.UTC(y, m - 1 + months + 1, 0)).getUTCDate();
  return new Date(Date.UTC(y, m - 1 + months, Math.min(d, last))).toISOString().slice(0, 10);
}

/** The warranty on `today`. The end date is the last covered day, so 0 days left is still covered. */
export function warrantyView(p: WarrantyFields, today: string): { warrantyState: WarrantyState; warrantyDaysLeft: number | null } {
  if (p.warrantyStatus === "not_eligible") return { warrantyState: "not_covered", warrantyDaysLeft: null };
  if (p.warrantyStatus !== "eligible") return { warrantyState: "pending", warrantyDaysLeft: null };
  if (!p.warrantyEndDate) return { warrantyState: "active", warrantyDaysLeft: null };
  const left = daysBetween(today, p.warrantyEndDate);
  return left < 0 ? { warrantyState: "expired", warrantyDaysLeft: 0 } : { warrantyState: "active", warrantyDaysLeft: left };
}

export const OUT_OF_WARRANTY_MESSAGE = "Your product is out of warranty, so we can't give service. If you think this is wrong, upload your bill and we will check it.";
export const BILL_REVIEW_MESSAGE = "Your bill is being checked. You can raise a service request once it is approved.";

/** Why a service request cannot be raised for this product, or null when it can. */
export function serviceBlock(p: WarrantyFields, today: string): { code: string; message: string } | null {
  if (p.warrantyReason === "bill_review") return { code: "BILL_UNDER_REVIEW", message: BILL_REVIEW_MESSAGE };
  const { warrantyState } = warrantyView(p, today);
  return warrantyState === "expired" || warrantyState === "not_covered" ? { code: "OUT_OF_WARRANTY", message: OUT_OF_WARRANTY_MESSAGE } : null;
}

export interface WarrantyStart {
  warrantyStatus: "pending" | "eligible" | "not_eligible";
  warrantyEndDate: string | null;
  warrantyReason: string | null;
}

/**
 * What happens when a customer registers a product. Automatic only when the company has set a
 * warranty period for that model: claimed with a bill within 30 days of buying, the warranty starts
 * at once; claimed later, it is not covered. Everything else waits for a person to check.
 */
export function startWarranty(input: { purchaseDate?: string | null; hasBill: boolean; warrantyMonths: number | null; today: string }): WarrantyStart {
  const pending = { warrantyStatus: "pending" as const, warrantyEndDate: null, warrantyReason: null };
  const { purchaseDate, warrantyMonths, today } = input;
  if (!warrantyMonths || !purchaseDate) return pending;
  if (daysBetween(purchaseDate, today) > CLAIM_WINDOW_DAYS) return { warrantyStatus: "not_eligible", warrantyEndDate: null, warrantyReason: "claim_window_closed" };
  if (!input.hasBill) return pending;
  return { warrantyStatus: "eligible", warrantyEndDate: addMonths(purchaseDate, warrantyMonths), warrantyReason: "auto" };
}

/** The reminder due for this many days left (negative: ended), or null when none is. */
export function reminderStage(daysLeft: number): number | null {
  if (daysLeft < 0) return EXPIRED_STAGE;
  return [...REMINDER_DAYS].reverse().find((d) => daysLeft <= d) ?? null;
}

/** The last end date that can be due a reminder on `today`. */
export const reminderHorizon = (today: string): string => addDays(today, REMINDER_DAYS[0]);
