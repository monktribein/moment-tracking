import { RequestMethod } from "@nestjs/common";
import type { Params } from "nestjs-pino";
import type { IncomingMessage, ServerResponse } from "node:http";
import { callerOf } from "../cache/caller";
import { HIDDEN, routeOf, safeUrl } from "./safe-url";

/**
 * One JSON line per request (nestjs-pino), with who called (ids, never names), the route and the time it
 * took, and the same request id on every other line written while answering it. Passwords, tokens,
 * one-time codes and what people typed are not logged.
 */
export const loggerOptions = (level: string): Params => ({
  forRoutes: [{ path: "{*path}", method: RequestMethod.ALL }],
  pinoHttp: {
    level,
    messageKey: "message",
    // req.id is set by requestIdMiddleware; the same id is in the X-Request-Id header and in error answers.
    customAttributeKeys: { responseTime: "ms" },
    customLogLevel: (_request: IncomingMessage, response: ServerResponse, error?: Error) => (error || response.statusCode >= 500 ? "error" : response.statusCode >= 400 ? "warn" : "info"),
    customSuccessMessage: (request: IncomingMessage, response: ServerResponse) => `${request.method} ${safeUrl(originalUrl(request))} ${response.statusCode}`,
    customErrorMessage: (request: IncomingMessage, response: ServerResponse) => `${request.method} ${safeUrl(originalUrl(request))} ${response.statusCode}`,
    // Called when the request starts and again when it ends; only then is it known who called.
    customProps: (request: IncomingMessage) => {
      const caller = callerOf(request);
      const route = routeOf(request);
      return { ...(caller ? { userId: caller.id, companyId: caller.companyId, role: caller.role } : {}), ...(route ? { route } : {}) };
    },
    serializers: {
      req: (r: { id?: unknown; method?: string; url?: string; remoteAddress?: string; headers?: Record<string, unknown>; raw?: { ip?: string } }) => ({
        id: r.id,
        method: r.method,
        url: safeUrl(r.url ?? ""),
        ip: r.raw?.ip ?? r.remoteAddress,
        userAgent: String(r.headers?.["user-agent"] ?? "").slice(0, 200) || undefined,
      }),
      res: (r: { statusCode?: number }) => ({ statusCode: r.statusCode }),
    },
    autoLogging: { ignore: (request: IncomingMessage) => /^\/api\/(health|metrics)\b/.test(originalUrl(request)) },
    // A second net for objects other code logs.
    redact: {
      paths: ["authorization", "cookie", "password", "currentPassword", "newPassword", "temporaryPassword", "token", "otp"].flatMap((key) => [key, `*.${key}`, `*.*.${key}`]),
      censor: HIDDEN,
    },
  },
});

const originalUrl = (request: IncomingMessage): string => (request as { originalUrl?: string }).originalUrl ?? request.url ?? "";
