import { Injectable, Logger, type OnApplicationShutdown } from "@nestjs/common";
import Redis from "ioredis";

/**
 * The shared Redis (or Valkey) of all API servers, from REDIS_URL. It is optional: without it, or while
 * it cannot be reached, `ready` is false and the callers fall back to this server's own memory. That is
 * fine for one server; with several, set REDIS_URL so they share the cache and the rate limits.
 */
@Injectable()
export class RedisService implements OnApplicationShutdown {
  private readonly logger = new Logger(RedisService.name);
  private readonly connection: Redis | null;
  /** Keeps this application's keys apart when the Redis is shared. */
  readonly prefix = `${process.env.REDIS_PREFIX || "mt"}:`;

  constructor() {
    const url = process.env.REDIS_URL?.trim();
    if (!url) {
      this.connection = null;
      return;
    }
    this.connection = new Redis(url, {
      // Never make a request wait for Redis: fail fast and use the fallback.
      enableOfflineQueue: false,
      maxRetriesPerRequest: 1,
      connectTimeout: 5_000,
      commandTimeout: Number(process.env.REDIS_COMMAND_TIMEOUT_MS) || 500,
      retryStrategy: (attempt) => Math.min(attempt * 250, 10_000),
    });
    let down = false;
    this.connection.on("ready", () => {
      this.logger.log(down ? "Redis is back." : "Redis connected: cache and rate limits are shared.");
      down = false;
    });
    this.connection.on("error", (error: Error) => {
      if (down) return; // one line per outage, not one per retry
      down = true;
      this.logger.warn(`Redis is not reachable (${error.message}). Using this server's memory until it is back.`);
    });
  }

  get configured(): boolean {
    return this.connection !== null;
  }

  get ready(): boolean {
    return this.connection?.status === "ready";
  }

  /** The client while it is usable, else null. */
  get client(): Redis | null {
    return this.ready ? this.connection : null;
  }

  /** Runs `work` on Redis; `fallback` when Redis is off, unreachable or fails. */
  async attempt<T>(work: (redis: Redis) => Promise<T>, fallback: () => T | Promise<T>): Promise<T> {
    const redis = this.client;
    if (!redis) return fallback();
    try {
      return await work(redis);
    } catch (error) {
      this.logger.debug(`Redis call failed: ${(error as Error).message}`);
      return fallback();
    }
  }

  onApplicationShutdown(): void {
    this.connection?.disconnect();
  }
}
