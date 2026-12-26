import { type CallHandler, type ExecutionContext, GatewayTimeoutException, Injectable, type NestInterceptor, SetMetadata } from "@nestjs/common";
import { Reflector } from "@nestjs/core";
import { catchError, type Observable, throwError, timeout, TimeoutError } from "rxjs";

const TIMEOUT_KEY = "request:timeout";

/** A route that may take longer than REQUEST_TIMEOUT_MS, such as an upload or a big report. */
export const AllowSeconds = (seconds: number) => SetMetadata(TIMEOUT_KEY, seconds * 1000);

/** REQUEST_TIMEOUT_MS: how long a request may take before the caller gets a 504. Default 45 seconds. */
export const requestTimeoutMs = (env: NodeJS.ProcessEnv = process.env): number => {
  const n = Number(env.REQUEST_TIMEOUT_MS);
  return Number.isFinite(n) && n > 0 ? n : 45_000;
};

/**
 * Answers 504 instead of leaving a phone waiting on a request that hangs. The work itself is not
 * undone and may still finish, which is why the apps send the same Idempotency-Key when they try again.
 */
@Injectable()
export class TimeoutInterceptor implements NestInterceptor {
  private readonly defaultMs = requestTimeoutMs();

  constructor(private readonly reflector: Reflector) {}

  intercept(context: ExecutionContext, next: CallHandler): Observable<unknown> {
    const allowed = this.reflector.getAllAndOverride<number>(TIMEOUT_KEY, [context.getHandler(), context.getClass()]);
    return next.handle().pipe(
      timeout({ first: Math.max(allowed ?? 0, this.defaultMs) }),
      catchError((error: unknown) =>
        throwError(() =>
          error instanceof TimeoutError
            ? new GatewayTimeoutException({ message: "The server took too long to answer. Please try again.", code: "REQUEST_TIMEOUT" })
            : error,
        ),
      ),
    );
  }
}
