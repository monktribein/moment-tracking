import { Injectable, type OnApplicationShutdown } from "@nestjs/common";
import type { ThrottlerStorage } from "@nestjs/throttler";
import { RedisService } from "../cache/redis.service";

type Hit = Awaited<ReturnType<ThrottlerStorage["increment"]>>;

interface Window {
  hits: number;
  endsAt: number;
  blockedUntil: number;
}

const seconds = (ms: number): number => Math.max(0, Math.ceil(ms / 1000));

/**
 * Counts requests for the rate limits: in Redis when there is one, so the limits hold however many
 * servers are running, else in this server's memory. If Redis goes away, each server counts for
 * itself until it is back; requests are never refused because Redis is down.
 */
@Injectable()
export class RateLimitStorage implements ThrottlerStorage, OnApplicationShutdown {
  private readonly windows = new Map<string, Window>();
  private readonly sweep = setInterval(() => this.forgetOld(), 60_000).unref();

  constructor(private readonly redis: RedisService) {}

  increment(key: string, ttl: number, limit: number, blockDuration: number, throttlerName: string): Promise<Hit> {
    const id = `${throttlerName}:${key}`;
    return this.redis.attempt(
      async (r) => {
        const hitsKey = `${this.redis.prefix}rate:${id}`;
        const blockKey = `${this.redis.prefix}block:${id}`;
        // SET NX starts the window once; INCR keeps its expiry. All in one transaction.
        const replies = await r.multi().pttl(blockKey).set(hitsKey, 0, "PX", ttl, "NX").incr(hitsKey).pttl(hitsKey).exec();
        if (!replies || replies.some(([error]) => error)) throw new Error("rate limit counter failed");
        const [blockLeft, , hits, windowLeft] = replies.map(([, value]) => Number(value));
        if (blockLeft > 0) return { totalHits: hits, timeToExpire: seconds(windowLeft), isBlocked: true, timeToBlockExpire: seconds(blockLeft) };
        if (hits <= limit) return { totalHits: hits, timeToExpire: seconds(windowLeft), isBlocked: false, timeToBlockExpire: 0 };
        await r.set(blockKey, 1, "PX", blockDuration, "NX");
        return { totalHits: hits, timeToExpire: seconds(windowLeft), isBlocked: true, timeToBlockExpire: seconds(blockDuration) };
      },
      () => this.count(id, ttl, limit, blockDuration),
    );
  }

  private count(id: string, ttl: number, limit: number, blockDuration: number): Hit {
    const now = Date.now();
    let w = this.windows.get(id);
    if (!w || (w.endsAt <= now && w.blockedUntil <= now)) {
      w = { hits: 0, endsAt: now + ttl, blockedUntil: 0 };
      this.windows.set(id, w);
    }
    w.hits += 1;
    if (w.hits > limit && w.blockedUntil <= now) w.blockedUntil = now + blockDuration;
    const blocked = w.blockedUntil > now;
    return { totalHits: w.hits, timeToExpire: seconds(w.endsAt - now), isBlocked: blocked, timeToBlockExpire: blocked ? seconds(w.blockedUntil - now) : 0 };
  }

  private forgetOld(): void {
    const now = Date.now();
    for (const [id, w] of this.windows) if (w.endsAt <= now && w.blockedUntil <= now) this.windows.delete(id);
  }

  onApplicationShutdown(): void {
    clearInterval(this.sweep);
  }
}
