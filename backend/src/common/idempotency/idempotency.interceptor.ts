import { type CallHandler, ConflictException, type ExecutionContext, HttpException, Injectable, Logger, type NestInterceptor, SetMetadata } from "@nestjs/common";
import { Reflector } from "@nestjs/core";
import type { Request, Response } from "express";
import { createHash } from "node:crypto";
import { from, type Observable } from "rxjs";
import { callerOf } from "../cache/caller";
import { checkIdempotencyKey } from "../eco/idempotency";
import { runToEnd } from "../interceptors/run-to-end";
import { IdempotencyService, NOT_KEPT } from "./idempotency.service";

const OWN_KEYS = "idempotency:own";

/** The route keeps the key itself, on the record it creates (purchase requests, complaints, expenses, calls). */
export const SelfIdempotent = () => SetMetadata(OWN_KEYS, true);

/** Doing it again does no harm and gives a fresh answer, which a second copy of the request should get. */
export const Repeatable = () => SetMetadata(OWN_KEYS, true);

const sha256 = (text: string): string => createHash("sha256").update(text).digest("hex");

/**
 * A save sent twice with the same Idempotency-Key header (a lost reply on a weak network, a double tap)
 * is done once: the second copy gets the first answer, with `Idempotent-Replayed: true`. Works on every
 * POST, PUT, PATCH and DELETE of a signed-in person. Only successful saves are remembered, so after an
 * error the same key can be sent again. The key counts per person and address for a day.
 */
@Injectable()
export class IdempotencyInterceptor implements NestInterceptor {
  private readonly logger = new Logger(IdempotencyInterceptor.name);

  constructor(
    private readonly keys: IdempotencyService,
    private readonly reflector: Reflector,
  ) {}

  intercept(context: ExecutionContext, next: CallHandler): Observable<unknown> {
    const request = context.switchToHttp().getRequest<Request>();
    if (["GET", "HEAD", "OPTIONS"].includes(request.method)) return next.handle();
    const key = checkIdempotencyKey(request.get("idempotency-key"));
    const caller = callerOf(request);
    if (!key || !caller || this.reflector.getAllAndOverride<boolean>(OWN_KEYS, [context.getHandler(), context.getClass()])) return next.handle();
    // A file upload is read later by its route, so only its key can be compared, not its content.
    const upload = String(request.headers["content-type"] ?? "").startsWith("multipart/");
    const id = sha256([caller.companyId ?? "", caller.id, request.method, request.originalUrl, key].join("\n"));
    return from(this.once(id, sha256(upload ? "upload" : JSON.stringify(request.body ?? null)), context.switchToHttp().getResponse<Response>(), next));
  }

  private async once(id: string, requestHash: string, response: Response, next: CallHandler): Promise<unknown> {
    const claim = await this.keys.begin(id, requestHash);
    if (!claim) return runToEnd(next);
    if (claim.state === "running") throw new ConflictException({ message: "This is still being saved. Wait a moment, then refresh.", code: "SAVE_IN_PROGRESS" });
    if (claim.state === "done") {
      if (!claim.sameRequest || claim.response === undefined) throw new HttpException({ message: "This was already saved. Refresh the list.", code: "ALREADY_SAVED" }, 422);
      response.setHeader("Idempotent-Replayed", "true");
      response.status(claim.statusCode);
      return claim.response;
    }
    let body: unknown;
    try {
      body = await runToEnd(next);
    } catch (error) {
      await this.keys.forget(id, claim.owner).catch((e: unknown) => this.logger.warn(`Key not released: ${(e as Error).message}`));
      throw error;
    }
    // The save is done, and the person gets the answer, even if it cannot be kept for a second copy.
    await this.keys
      .finish(id, claim.owner, response.statusCode, body)
      .catch(() => this.keys.finish(id, claim.owner, response.statusCode, NOT_KEPT))
      .catch((e: unknown) => this.logger.warn(`Finished save not remembered: ${(e as Error).message}`));
    return body;
  }
}
