import { Injectable } from "@nestjs/common";
import { randomUUID } from "node:crypto";
import { SqlService } from "../../database/sql/sql.service";
import { TableSwitch } from "../jobs/missing-table";

export type Claim =
  /** First time: do the work, then call finish() or forget(). */
  | { state: "new"; owner: string }
  /** The same save is still running. */
  | { state: "running" }
  /** Done before. `response` is undefined when the answer could not be kept. */
  | { state: "done"; sameRequest: boolean; statusCode: number; response?: unknown };

/** Longer than any request may take (4 minutes, see AllowSeconds): a save older than this belongs to a server that died. */
const TAKE_OVER_AFTER = "interval '5 minutes'";
const MAX_RESPONSE_BYTES = 256 * 1024;
const SECRET_FIELD = /password|token|otp|secret/i;

/** Passed to finish() when the answer itself cannot be stored; a second copy is then told it was already saved. */
export const NOT_KEPT = Symbol("answer not kept");

/** True when the answer holds something that must not be kept: a password, a token or a one-time code. */
export function holdsSecret(value: unknown, depth = 0): boolean {
  if (value === null || typeof value !== "object" || depth > 8) return false;
  if (Array.isArray(value)) return value.some((v) => holdsSecret(v, depth + 1));
  return Object.entries(value).some(([key, v]) => (SECRET_FIELD.test(key) && typeof v === "string" && v !== "") || holdsSecret(v, depth + 1));
}

/** Which saves have been done, by Idempotency-Key. Kept in Postgres, so every server knows them. */
@Injectable()
export class IdempotencyService {
  private readonly table = new TableSwitch();

  constructor(private readonly sql: SqlService) {}

  /** Null before migration 0030: the save is done without remembering it. */
  begin(id: string, requestHash: string): Promise<Claim | null> {
    return this.table.use(
      async (): Promise<Claim> => {
        const owner = randomUUID();
        const mine = await this.sql.exec(
          `INSERT INTO leads.idempotency_keys (id, request_hash, owner, locked_at) VALUES ($1, $2, $3, now())
           ON CONFLICT (id) DO UPDATE SET request_hash = excluded.request_hash, owner = excluded.owner, locked_at = now()
             WHERE idempotency_keys.locked_at < now() - ${TAKE_OVER_AFTER}`,
          [id, requestHash, owner],
        );
        if (mine) return { state: "new", owner };
        const row = await this.sql.one<{ requestHash: string; lockedAt: Date | null; statusCode: number | null; response: { body: unknown } | null }>(
          `SELECT request_hash, locked_at, status_code, response FROM leads.idempotency_keys WHERE id = $1`,
          [id],
        );
        // It failed (and was forgotten) between the two statements: the next try will be a new one.
        if (!row || row.lockedAt) return { state: "running" };
        return { state: "done", sameRequest: row.requestHash === requestHash, statusCode: row.statusCode ?? 200, response: row.response?.body };
      },
      () => null,
    );
  }

  /** The save worked: keep its answer for the next copy of the request. */
  async finish(id: string, owner: string, statusCode: number, body: unknown): Promise<void> {
    const json = body === NOT_KEPT || holdsSecret(body) ? undefined : JSON.stringify({ body: body ?? null });
    const response = json && json.length <= MAX_RESPONSE_BYTES ? json : null;
    await this.sql.exec(`UPDATE leads.idempotency_keys SET locked_at = NULL, status_code = $3, response = $4::jsonb WHERE id = $1 AND owner = $2`, [id, owner, statusCode, response]);
  }

  /** The save failed: the same key may be used again, for example after a corrected field. */
  async forget(id: string, owner: string): Promise<void> {
    await this.sql.exec(`DELETE FROM leads.idempotency_keys WHERE id = $1 AND owner = $2`, [id, owner]);
  }

  /** Forgets answers older than a day. */
  async purge(): Promise<number> {
    return this.table.use(
      () => this.sql.exec(`DELETE FROM leads.idempotency_keys WHERE created_at < now() - interval '1 day'`),
      () => 0,
    );
  }
}
