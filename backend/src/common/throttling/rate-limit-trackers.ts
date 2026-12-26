import { createHash } from "node:crypto";
import type { Request } from "express";
import type { AuthenticatedUser } from "../decorators/current-user.decorator";
import { addressKey } from "./client-address";

interface RateLimitRequest extends Request {
  user?: AuthenticatedUser;
  leadUser?: { id?: string };
  rateLimitLeadUserId?: string;
  /** From a verified token (RateLimitIdentityMiddleware): the /api/v1 guards sign people in after the limits are checked. */
  rateLimitUserId?: string;
  partner?: { partnerId?: string; id?: string };
}

const compact = (value: unknown): string =>
  typeof value === "string" ? value.trim().toLowerCase() : "";

const digest = (value: string): string =>
  createHash("sha256").update(value).digest("hex");

export const ipRateLimitTracker = (
  rawRequest: Record<string, any>,
): string => `ip:${addressKey(rawRequest)}`;

export const hybridRateLimitTracker = (
  rawRequest: Record<string, any>,
): string => {
  const request = rawRequest as RateLimitRequest;
  const partnerId = compact(
    request.partner?.partnerId || request.partner?.id,
  );
  if (partnerId) return `partner:${partnerId}`;

  const platformId = compact(request.user?.id || request.user?._id);
  if (platformId) return `platform-user:${platformId}`;

  const leadId = compact(
    request.leadUser?.id || request.rateLimitLeadUserId,
  );
  if (leadId) return `lead-user:${leadId}`;

  const ecoId = compact(request.rateLimitUserId);
  if (ecoId) return `user:${ecoId}`;

  return ipRateLimitTracker(request);
};

/**
 * One name for every way of typing the same sign-in: "+91 98765-43210", "98765 43210" and "9876543210"
 * are one account, so extra spaces or signs do not buy more tries.
 */
export const accountName = (value: unknown): string => {
  const text = compact(value);
  if (text.includes("@")) return text;
  const digits = text.replace(/\D/g, "");
  return digits.length >= 10 ? digits.slice(-10) : text;
};

export const accountRateLimitTracker =
  (...fields: string[]) =>
  (rawRequest: Record<string, any>): string => {
    const request = rawRequest as RateLimitRequest;
    for (const field of fields) {
      const raw = request.body?.[field] ?? request.params?.[field];
      const value = accountName(raw);
      if (value) return `account:${field}:${digest(value)}`;
    }
    return ipRateLimitTracker(request);
  };
