import type { ExecutionContext } from "@nestjs/common";
import { callerIsKnown } from "./client-address";
import { accountRateLimitTracker, ipRateLimitTracker } from "./rate-limit-trackers";

const FIFTEEN_MINUTES = 900_000;

/**
 * Limits for a sign-in route: 10 tries in 15 minutes for one account from anywhere, which stops
 * guessing one person's password, and 300 for one address, which stops trying one password on many
 * accounts. The second is high because mobile networks put many phones behind one address, and it is left
 * out where every caller has the address of the same proxy: it would lock everyone out together.
 */
export const loginLimits = (field: string) => ({
  default: { limit: 10, ttl: FIFTEEN_MINUTES, getTracker: accountRateLimitTracker(field) },
  ipAbuse: { limit: (context: ExecutionContext) => (callerIsKnown(context.switchToHttp().getRequest()) ? 300 : Number.MAX_SAFE_INTEGER), ttl: FIFTEEN_MINUTES, getTracker: ipRateLimitTracker },
});
