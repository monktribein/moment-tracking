/**
 * Complaint flow (SRS section 10): open -> assigned -> in_progress -> resolved -> closed.
 * `pending` (further action needed) and `reopened` are also supported. Closing needs the
 * customer's rating, which sends the OTP to their WhatsApp, and then that OTP.
 * Until an engineer works on it, the customer can cancel their complaint; that is final.
 * A rated complaint whose OTP is never given closes by itself after autoCloseDays().
 */
export const COMPLAINT_STATUSES = ["open", "assigned", "in_progress", "pending", "resolved", "closed", "reopened", "cancelled"] as const;
export type ComplaintStatus = (typeof COMPLAINT_STATUSES)[number];

export type ComplaintAction = "assign" | "reassign" | "check_in" | "report_resolved" | "report_pending" | "close" | "reopen" | "cancel";

export const COMPLAINT_TRANSITIONS: Record<ComplaintAction, { from: ComplaintStatus[]; to: ComplaintStatus }> = {
  assign: { from: ["open", "reopened"], to: "assigned" },
  reassign: { from: ["assigned", "in_progress", "pending"], to: "assigned" },
  check_in: { from: ["assigned", "pending"], to: "in_progress" },
  report_resolved: { from: ["in_progress"], to: "resolved" },
  report_pending: { from: ["in_progress"], to: "pending" },
  close: { from: ["resolved"], to: "closed" },
  reopen: { from: ["resolved", "closed"], to: "reopened" },
  cancel: { from: ["open", "assigned", "pending", "reopened"], to: "cancelled" },
};

export function nextComplaintStatus(from: string, action: ComplaintAction): ComplaintStatus | null {
  const rule = COMPLAINT_TRANSITIONS[action];
  return rule.from.includes(from as ComplaintStatus) ? rule.to : null;
}

/** True once the customer rated the CURRENT repair: a rating from before the complaint was reopened does not count. */
export const ratingGiven = (c: { feedbackRating: number | null; feedbackAt: Date | string | null; resolvedAt: Date | string | null }): boolean =>
  c.feedbackRating != null && c.feedbackAt != null && c.resolvedAt != null && new Date(c.feedbackAt).getTime() >= new Date(c.resolvedAt).getTime();

/** Days after the rating until a complaint closes without the OTP (COMPLAINT_AUTO_CLOSE_DAYS, default 2; 0 = never). */
export const autoCloseDays = (env: NodeJS.ProcessEnv = process.env): number => {
  const text = env.COMPLAINT_AUTO_CLOSE_DAYS?.trim();
  const days = Number(text);
  return text && Number.isFinite(days) && days >= 0 ? days : 2;
};

/** When a resolved and rated complaint closes by itself, or null when it does not. */
export const autoCloseAt = (c: { status: string } & Parameters<typeof ratingGiven>[0]): Date | null =>
  c.status === "resolved" && ratingGiven(c) && autoCloseDays() > 0 ? new Date(new Date(c.feedbackAt!).getTime() + autoCloseDays() * 86_400_000) : null;

/** Issue categories (SRS section 10). No installation complaints. */
export const COMPLAINT_CATEGORIES = [
  "inverter_not_working",
  "inverter_error_code",
  "inverter_power_or_charging",
  "battery_not_charging",
  "battery_low_backup",
  "battery_discharge_or_not_working",
  "other_inverter_battery",
] as const;
export type ComplaintCategory = (typeof COMPLAINT_CATEGORIES)[number];

/** A category must fit the product it is raised for ("other" fits both). */
export function categoryFitsProduct(category: string, productCategory: string): boolean {
  if (category === "other_inverter_battery") return true;
  return category.startsWith(productCategory === "inverter" ? "inverter_" : "battery_");
}
