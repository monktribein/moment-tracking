import { Injectable } from "@nestjs/common";
import { createHash } from "node:crypto";
import { RedisService } from "./redis.service";

interface MemoryEntry {
  json: string;
  expiresAt: number;
}

/** Entries one server keeps when there is no Redis. */
const MEMORY_LIMIT = 500;
/** Bigger answers are not worth keeping. */
const MAX_JSON_BYTES = 512 * 1024;

/**
 * Short-lived cache of finished answers. Every entry belongs to a scope, normally one company, and
 * carries the scope's version in its key. A change to the company's data raises the version, so
 * everything cached for it is out of reach at once and nothing has to be deleted. An answer that was
 * being worked out while the data changed is stored under the old version, so it is never served.
 */
@Injectable()
export class CacheService {
  private readonly memory = new Map<string, MemoryEntry>();
  private readonly versions = new Map<string, number>();
  private readonly loading = new Map<string, Promise<unknown>>();

  constructor(private readonly redis: RedisService) {}

  get enabled(): boolean {
    return process.env.CACHE_ENABLED !== "false";
  }

  private async version(scope: string): Promise<string> {
    const local = () => `m${this.versions.get(scope) ?? 0}`;
    return this.redis.attempt(async (r) => (await r.get(`${this.redis.prefix}ver:${scope}`)) ?? "0", local);
  }

  /** Forgets everything cached for the scope, on every server. */
  async invalidate(scope: string): Promise<void> {
    this.versions.set(scope, (this.versions.get(scope) ?? 0) + 1);
    await this.redis.attempt(
      async (r) => {
        const key = `${this.redis.prefix}ver:${scope}`;
        // The version must outlive every entry made with it; a day is far longer than any entry lives.
        await r.multi().incr(key).expire(key, 86_400).exec();
      },
      () => undefined,
    );
  }

  /** The cached value, or the result of `load`, kept for `ttlSeconds`. Same question at the same moment: `load` runs once. */
  async remember<T>(scope: string, key: string, ttlSeconds: number, load: () => Promise<T>): Promise<{ value: T; hit: boolean }> {
    if (!this.enabled) return { value: await load(), hit: false };
    const version = await this.version(scope);
    const full = `${this.redis.prefix}cache:${scope}:${version}:${createHash("sha256").update(key).digest("base64url")}`;
    const cached = await this.read(full);
    if (cached !== undefined) return { value: JSON.parse(cached) as T, hit: true };

    const running = this.loading.get(full);
    if (running) return { value: (await running) as T, hit: true };
    const work = load();
    this.loading.set(full, work);
    try {
      const value = await work;
      const json = JSON.stringify(value);
      if (json !== undefined && json.length <= MAX_JSON_BYTES) await this.write(full, json, ttlSeconds);
      return { value, hit: false };
    } finally {
      this.loading.delete(full);
    }
  }

  private async read(key: string): Promise<string | undefined> {
    return this.redis.attempt(
      async (r) => (await r.get(key)) ?? undefined,
      () => {
        const entry = this.memory.get(key);
        if (!entry) return undefined;
        if (entry.expiresAt <= Date.now()) {
          this.memory.delete(key);
          return undefined;
        }
        return entry.json;
      },
    );
  }

  private async write(key: string, json: string, ttlSeconds: number): Promise<void> {
    await this.redis.attempt(
      async (r) => void (await r.set(key, json, "EX", ttlSeconds)),
      () => {
        this.memory.set(key, { json, expiresAt: Date.now() + ttlSeconds * 1000 });
        // A Map keeps insertion order, so the first keys are the oldest.
        for (const oldest of this.memory.keys()) {
          if (this.memory.size <= MEMORY_LIMIT) break;
          this.memory.delete(oldest);
        }
      },
    );
  }
}
