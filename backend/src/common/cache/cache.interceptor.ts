import { type CallHandler, type ExecutionContext, Injectable, type NestInterceptor, SetMetadata } from "@nestjs/common";
import { Reflector } from "@nestjs/core";
import type { Request, Response } from "express";
import { from, type Observable } from "rxjs";
import { runToEnd } from "../interceptors/run-to-end";
import { CacheService } from "./cache.service";
import { callerOf } from "./caller";

const CACHE_KEY = "cache:seconds";
const KEEPS_CACHE_KEY = "cache:keep";

/**
 * Keeps the answer of this GET route for some seconds, per person and address. Use it where the
 * answer is worked out from many rows (dashboards, reports). Any change made by someone signed in to
 * the company clears it, so people see their own changes at once. Background jobs, public pages (a
 * customer's rating link) and the platform owner do not, so an answer can be up to `seconds` old.
 */
export const CacheFor = (seconds: number) => SetMetadata(CACHE_KEY, seconds);

/** On a POST, PUT, PATCH or DELETE that changes nothing a cached answer shows, such as a GPS point. */
export const KeepsCache = () => SetMetadata(KEEPS_CACHE_KEY, true);

/** Everything the platform owner sees that is not one company's data. */
export const PLATFORM_SCOPE = "platform";

@Injectable()
export class CacheInterceptor implements NestInterceptor {
  constructor(
    private readonly cache: CacheService,
    private readonly reflector: Reflector,
  ) {}

  intercept(context: ExecutionContext, next: CallHandler): Observable<unknown> {
    const http = context.switchToHttp();
    const request = http.getRequest<Request>();
    const caller = callerOf(request);
    const targets = [context.getHandler(), context.getClass()];

    if (!["GET", "HEAD"].includes(request.method)) {
      if (!caller || this.reflector.getAllAndOverride<boolean>(KEEPS_CACHE_KEY, targets)) return next.handle();
      // Clear before the answer goes out: whoever made the change sees it on their next request. Also after an
      // error, which can come after part of the change was saved (a message that could not be sent).
      return from(runToEnd(next).finally(() => this.cache.invalidate(caller.companyId ?? PLATFORM_SCOPE)));
    }

    const seconds = this.reflector.getAllAndOverride<number>(CACHE_KEY, targets);
    // A CSV download writes to the response itself, so there is nothing to keep.
    if (!seconds || !caller || request.query.format === "csv") return next.handle();
    const response = http.getResponse<Response>();
    return from(
      this.cache.remember(caller.companyId ?? PLATFORM_SCOPE, `${caller.id}|${caller.role}|${request.originalUrl}`, seconds, () => runToEnd(next)).then(({ value, hit }) => {
        response.setHeader("X-Cache", hit ? "HIT" : "MISS");
        return value;
      }),
    );
  }
}
