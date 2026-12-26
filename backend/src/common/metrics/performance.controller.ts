import { Controller, Get, Query } from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { Type } from "class-transformer";
import { IsInt, IsOptional, Max, Min } from "class-validator";
import { PLATFORM_OWNER_ROLE } from "../../modules/super-admin/domain/super-admin.constants";
import { CacheService } from "../cache/cache.service";
import { RedisService } from "../cache/redis.service";
import { Roles } from "../decorators/roles.decorator";
import { JobsService } from "../jobs/jobs.service";
import { CircuitBreaker } from "../resilience/circuit-breaker";
import { MetricsService } from "./metrics.service";

class PerformanceQueryDto {
  /** 1 hour to 14 days. */
  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(336) hours?: number;
}

/** How fast the API answers, for the platform owner's "API speed" page. No company data. */
@ApiTags("Platform Owner")
@ApiBearerAuth()
@Roles(PLATFORM_OWNER_ROLE)
@Controller("platform/performance")
export class PerformanceController {
  constructor(
    private readonly metrics: MetricsService,
    private readonly jobs: JobsService,
    private readonly redis: RedisService,
    private readonly cache: CacheService,
  ) {}

  @Get()
  async read(@Query() query: PerformanceQueryDto) {
    const [report, jobs] = await Promise.all([this.metrics.report(query.hours ?? 24), this.jobs.counts()]);
    return {
      success: true,
      data: {
        ...report,
        targetP95Ms: Number(process.env.P95_ALERT_MS) > 0 ? Number(process.env.P95_ALERT_MS) : 1_500,
        jobs,
        services: CircuitBreaker.snapshots(),
        cache: { enabled: this.cache.enabled, shared: this.redis.ready, redisConfigured: this.redis.configured },
      },
    };
  }
}
