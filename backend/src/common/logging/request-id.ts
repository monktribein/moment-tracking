import { randomUUID } from "node:crypto";
import type { NextFunction, Request, Response } from "express";

/** The caller's X-Request-Id when it is safe to log, else a new one. */
export const requestIdFrom = (supplied: unknown): string => (typeof supplied === "string" && /^[A-Za-z0-9._:-]{1,128}$/.test(supplied) ? supplied : randomUUID());

/**
 * Gives every request one id, before anything can refuse it: it is in the logs, in error answers and
 * in the X-Request-Id response header, so a person's screenshot leads to the right log line.
 */
export function requestIdMiddleware() {
  return (request: Request & { id?: unknown }, response: Response, next: NextFunction): void => {
    request.id = requestIdFrom(request.headers["x-request-id"]);
    response.setHeader("X-Request-Id", String(request.id));
    next();
  };
}
