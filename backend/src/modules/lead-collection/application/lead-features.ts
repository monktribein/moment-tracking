import { leadReviewRequired, leadReviewUrl } from "./lead-review";

/** off: the app does not offer the step. optional: offered, never blocks. required: the server refuses to go on without it. */
export type StepNeed = "off" | "optional" | "required";

/** The steps of a visit this server has. The field app reads them on sign-in and at every start, so it never asks for a step the server would refuse. */
export interface LeadFeatures {
  visitCheckIn: boolean;
  customerOtp: StepNeed;
  customerReview: StepNeed;
}

/** Whether an agent's update is refused until the customer's OTP is verified. Off unless LEAD_OTP_REQUIRED=true, so nobody is stuck when WhatsApp does not deliver. */
export const leadOtpRequired = (): boolean => process.env.LEAD_OTP_REQUIRED === "true";

/** An OTP verified this many hours ago still counts for an update, when the agent has no open visit to tie it to. */
export const LEAD_OTP_VALID_HOURS = 12;

/** `delivers`: whether WhatsApp messages reach people. Without them the OTP and the review link cannot work, so they are not offered. */
export const leadFeatures = (delivers: boolean): LeadFeatures => ({
  visitCheckIn: process.env.LEAD_VISIT_CHECK_IN !== "false",
  customerOtp: leadOtpRequired() ? "required" : delivers ? "optional" : "off",
  customerReview: leadReviewRequired() ? "required" : delivers && leadReviewUrl("lead") ? "optional" : "off",
});
