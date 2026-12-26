import { Global, type MiddlewareConsumer, Module, type NestModule, type OnApplicationShutdown } from "@nestjs/common";
import { APP_INTERCEPTOR } from "@nestjs/core";
import { tracing } from "../telemetry";
import { CacheInterceptor } from "./cache/cache.interceptor";
import { CacheService } from "./cache/cache.service";
import { RedisService } from "./cache/redis.service";
import { HousekeepingService } from "./housekeeping.service";
import { IdempotencyInterceptor } from "./idempotency/idempotency.interceptor";
import { IdempotencyService } from "./idempotency/idempotency.service";
import { TimeoutInterceptor } from "./interceptors/timeout.interceptor";
import { JobsService } from "./jobs/jobs.service";
import { MetricsController } from "./metrics/metrics.controller";
import { MetricsService } from "./metrics/metrics.service";
import { PerformanceController } from "./metrics/performance.controller";
import { SessionController, SessionCookieInterceptor } from "./session/session-cookie";
import { RateLimitIdentityMiddleware } from "./throttling/rate-limit-identity.middleware";
import { RateLimitStorage } from "./throttling/rate-limit.storage";

/**
 * What every part of the API uses and several servers share: cache and rate limits (Redis, optional), the
 * job queue, remembered saves (Idempotency-Key) and response times (Postgres, migration 0030).
 */
@Global()
@Module({
  controllers: [MetricsController, PerformanceController, SessionController],
  providers: [
    RedisService,
    CacheService,
    RateLimitStorage,
    JobsService,
    IdempotencyService,
    MetricsService,
    HousekeepingService,
    // From the outside in: the time limit counts everything, a repeated save never reaches the cache or the route.
    { provide: APP_INTERCEPTOR, useClass: TimeoutInterceptor },
    { provide: APP_INTERCEPTOR, useClass: SessionCookieInterceptor },
    { provide: APP_INTERCEPTOR, useClass: IdempotencyInterceptor },
    { provide: APP_INTERCEPTOR, useClass: CacheInterceptor },
  ],
  exports: [RedisService, CacheService, RateLimitStorage, JobsService, IdempotencyService, MetricsService],
})
export class InfrastructureModule implements NestModule, OnApplicationShutdown {
  configure(consumer: MiddlewareConsumer): void {
    consumer.apply(RateLimitIdentityMiddleware).forRoutes("{*splat}");
  }

  /** The traces of the last requests are still waiting to be sent. */
  async onApplicationShutdown(): Promise<void> {
    await tracing?.shutdown().catch(() => undefined);
  }
}
