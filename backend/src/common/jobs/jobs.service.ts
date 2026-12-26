import { type BeforeApplicationShutdown, Injectable, Logger, type OnApplicationBootstrap } from "@nestjs/common";
import { randomBytes } from "node:crypto";
import { hostname } from "node:os";
import { SqlService } from "../../database/sql/sql.service";
import { TableSwitch } from "./missing-table";

export type JobPayload = Record<string, unknown>;
export type JobHandler = (payload: any) => Promise<unknown>;

interface JobRow {
  id: string;
  kind: string;
  payload: JobPayload;
  attempts: number;
  maxAttempts: number;
}

/** Jobs one server works on at the same time. */
const CONCURRENCY = Number(process.env.JOBS_CONCURRENCY) > 0 ? Number(process.env.JOBS_CONCURRENCY) : 4;
/** Other servers' jobs and retries are found this often; a server's own new jobs start at once. */
const POLL_MS = 10_000;
/** A lock this old belongs to a server that died. */
const STALE = "interval '5 minutes'";
const SHUTDOWN_WAIT_MS = 10_000;

/**
 * Work that a request does not have to wait for: sending WhatsApp messages and push notifications.
 * Jobs are rows in leads.job_queue, so they survive a restart and any server can do them. A job that
 * fails is tried again later, up to its maxAttempts. JOBS_WORKER=false makes a server only add jobs.
 * Before migration 0030 (no table yet) the work runs in the background of this server instead.
 */
@Injectable()
export class JobsService implements OnApplicationBootstrap, BeforeApplicationShutdown {
  private readonly logger = new Logger(JobsService.name);
  private readonly handlers = new Map<string, JobHandler>();
  private readonly table = new TableSwitch();
  private readonly running = new Set<Promise<void>>();
  readonly owner = `${hostname()}:${process.pid}:${randomBytes(3).toString("hex")}`;
  private timer: NodeJS.Timeout | null = null;
  private stopping = false;
  private filling: Promise<void> | null = null;
  private again = false;

  constructor(private readonly sql: SqlService) {}

  /** Registers what does the work of one kind of job. Handlers must cope with running twice after a crash. */
  handle(kind: string, handler: JobHandler): void {
    this.handlers.set(kind, handler);
  }

  private get works(): boolean {
    return process.env.JOBS_WORKER !== "false";
  }

  onApplicationBootstrap(): void {
    if (!this.works) return;
    this.timer = setInterval(() => void this.poll(), POLL_MS).unref();
  }

  /** Adds a job. It starts at once on this server unless `delayMs` is given. */
  async add(kind: string, payload: JobPayload, options: { maxAttempts?: number; delayMs?: number } = {}): Promise<void> {
    await this.table.use(
      async () => {
        await this.sql.exec(`INSERT INTO leads.job_queue (kind, payload, max_attempts, run_at) VALUES ($1, $2::jsonb, $3, now() + $4 * interval '1 millisecond')`, [
          kind,
          JSON.stringify(payload),
          options.maxAttempts ?? 3,
          options.delayMs ?? 0,
        ]);
        if (this.works) this.wake();
      },
      () => this.inBackground(kind, payload),
    );
  }

  private inBackground(kind: string, payload: JobPayload): void {
    this.track(
      this.perform(kind, payload).catch((error: unknown) => this.logger.error(`${kind} failed: ${(error as Error).message}`)),
    );
  }

  private async perform(kind: string, payload: JobPayload): Promise<void> {
    const handler = this.handlers.get(kind);
    if (!handler) throw new Error(`No handler for job "${kind}"`);
    await handler(payload);
  }

  /** Counts the work as running until it ends, then calls `after` (when there is room again). */
  private track(work: Promise<void>, after?: () => void): void {
    const tracked: Promise<void> = work.finally(() => {
      this.running.delete(tracked);
      after?.();
    });
    this.running.add(tracked);
  }

  /** Takes jobs while there are any and this server has room for them. */
  private wake(): void {
    if (this.stopping) return;
    if (this.filling) {
      this.again = true; // a job was added while looking: look once more
      return;
    }
    this.filling = this.fill()
      .catch((error: unknown) => this.logger.error(`Job queue: ${(error as Error).message}`))
      .finally(() => {
        this.filling = null;
        if (this.again) {
          this.again = false;
          this.wake();
        }
      });
  }

  private async fill(): Promise<void> {
    const room = CONCURRENCY - this.running.size;
    if (room <= 0 || !this.handlers.size) return;
    for (const job of await this.claim(room)) this.track(this.work(job), () => this.wake());
  }

  /** SKIP LOCKED: two servers asking at the same moment get different jobs. */
  private claim(limit: number): Promise<JobRow[]> {
    return this.sql.all<JobRow>(
      `UPDATE leads.job_queue SET locked_at = now(), locked_by = $1, attempts = attempts + 1
        WHERE id IN (SELECT id FROM leads.job_queue
                      WHERE locked_at IS NULL AND failed_at IS NULL AND run_at <= now() AND kind = ANY($2::text[])
                      ORDER BY run_at, id LIMIT $3 FOR UPDATE SKIP LOCKED)
        RETURNING id, kind, payload, attempts, max_attempts`,
      [this.owner, [...this.handlers.keys()], limit],
    );
  }

  private async work(job: JobRow): Promise<void> {
    try {
      await this.perform(job.kind, job.payload);
      await this.sql.exec(`DELETE FROM leads.job_queue WHERE id = $1 AND locked_by = $2`, [job.id, this.owner]);
    } catch (error) {
      const message = String((error as Error)?.message ?? error).slice(0, 500);
      const last = job.attempts >= job.maxAttempts;
      this.logger[last ? "error" : "warn"](`Job ${job.kind} #${job.id} failed (${job.attempts} of ${job.maxAttempts}): ${message}`);
      // 30 s, 2 min, 8 min ... between tries.
      const wait = 30 * 4 ** (job.attempts - 1);
      await this.sql
        .exec(
          `UPDATE leads.job_queue SET locked_at = NULL, locked_by = NULL, last_error = $3, failed_at = CASE WHEN $4 THEN now() END, run_at = now() + $5 * interval '1 second'
            WHERE id = $1 AND locked_by = $2`,
          [job.id, this.owner, message, last, wait],
        )
        .catch((e: unknown) => this.logger.error(`Job ${job.kind} #${job.id} could not be updated: ${(e as Error).message}`));
    }
  }

  /** Every few seconds: takes over jobs of servers that died, forgets old failures, looks for work. */
  async poll(): Promise<void> {
    if (this.stopping) return;
    try {
      await this.table.use(
        async () => {
          await this.sql.exec(
            `UPDATE leads.job_queue SET locked_at = NULL, locked_by = NULL, last_error = coalesce(last_error, 'the server stopped during this job'),
                    failed_at = CASE WHEN attempts >= max_attempts THEN now() END
              WHERE locked_at < now() - ${STALE}`,
          );
          await this.sql.exec(`DELETE FROM leads.job_queue WHERE failed_at < now() - interval '7 days'`);
          this.wake();
        },
        () => undefined,
      );
    } catch (error) {
      this.logger.error(`Job queue: ${(error as Error).message}`);
    }
  }

  /** Resolves when this server has nothing left to do right now (tests and shutdown). */
  async idle(): Promise<void> {
    while (this.filling || this.running.size) await Promise.allSettled([this.filling, ...this.running]);
  }

  /** Waiting and given-up jobs, for the health page. */
  async counts(): Promise<{ waiting: number; running: number; failed: number }> {
    return this.table.use(
      async () =>
        (await this.sql.one<{ waiting: number; running: number; failed: number }>(
          `SELECT count(*) FILTER (WHERE failed_at IS NULL AND locked_at IS NULL)::int AS waiting,
                  count(*) FILTER (WHERE locked_at IS NOT NULL)::int AS running,
                  count(*) FILTER (WHERE failed_at IS NOT NULL)::int AS failed
             FROM leads.job_queue`,
        ))!,
      () => ({ waiting: 0, running: this.running.size, failed: 0 }),
    );
  }

  /** A deploy: finish what is running, leave the rest for the other servers. */
  async beforeApplicationShutdown(): Promise<void> {
    this.stopping = true;
    if (this.timer) clearInterval(this.timer);
    await Promise.race([this.idle(), new Promise((resolve) => setTimeout(resolve, SHUTDOWN_WAIT_MS).unref())]);
  }

  private readonly leases = new TableSwitch();

  /**
   * Runs a scheduled job on one server only: every server's clock fires, the one that gets the lease
   * does the work, the others return null. The lease ends with the work, or after `seconds` if the
   * server dies.
   */
  async onOneServer<T>(name: string, seconds: number, work: () => Promise<T>): Promise<T | null> {
    const mine = await this.leases.use(
      async () =>
        (await this.sql.exec(
          `INSERT INTO leads.job_leases (name, owner, expires_at) VALUES ($1, $2, now() + $3 * interval '1 second')
           ON CONFLICT (name) DO UPDATE SET owner = excluded.owner, expires_at = excluded.expires_at WHERE job_leases.expires_at <= now()`,
          [name, this.owner, seconds],
        )) > 0,
      () => true,
    );
    if (!mine) return null;
    try {
      return await work();
    } finally {
      await this.leases
        .use(
          async () => void (await this.sql.exec(`UPDATE leads.job_leases SET expires_at = now() WHERE name = $1 AND owner = $2`, [name, this.owner])),
          () => undefined,
        )
        .catch((error: unknown) => this.logger.warn(`Lease ${name} not released: ${(error as Error).message}`));
    }
  }
}
