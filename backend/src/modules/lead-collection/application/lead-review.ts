import { createHmac, timingSafeEqual } from "node:crypto";

const secret = (): string => process.env.JWT_SECRET || "development-only-secret";

const signature = (id: string): string => createHmac("sha256", secret()).update(`lead-review:${id}`).digest("base64url").slice(0, 32);

/** The secret part of a review link. It needs no storage and stays the same when the link is sent again. */
export const leadReviewToken = (id: string): string => `${id}.${signature(id)}`;

/** The lead id inside a review token, or null when the token was not signed by this server. */
export function leadIdOfReviewToken(token: string): string | null {
  const [id, given] = String(token ?? "").split(".");
  if (!id || !given) return null;
  const expected = Buffer.from(signature(id));
  const actual = Buffer.from(given);
  return actual.length === expected.length && timingSafeEqual(actual, expected) ? id : null;
}

/** The page the customer opens (the web dashboard's public review page). Null when no web address is configured. */
export function leadReviewUrl(id: string): string | null {
  const base = (process.env.DASHBOARD_URL || (process.env.CORS_ORIGINS ?? "").split(",")[0] || "").trim().replace(/\/+$/, "");
  return base ? `${base}/lead-review/${leadReviewToken(id)}` : null;
}

/** Whether a lead can only be completed after the customer's review. Off unless LEAD_REVIEW_REQUIRED=true, so apps without the review screens keep working. */
export const leadReviewRequired = (): boolean => process.env.LEAD_REVIEW_REQUIRED === "true";

/** Seconds before the review link may be sent again. */
export const LEAD_REVIEW_RESEND_SECONDS = 30;
export const LEAD_REVIEW_MAX_REQUESTS = 10;
