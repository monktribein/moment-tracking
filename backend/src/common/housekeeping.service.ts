import { Injectable, Logger } from "@nestjs/common";
import { Cron, CronExpression } from "@nestjs/schedule";
import { IdempotencyService } from "./idempotency/idempotency.service";
import { JobsService } from "./jobs/jobs.service";
import { MetricsService } from "./metrics/metrics.service";

/** Looks after the tables of migration 0030, on one server at a time. */
@Injectable()
export class HousekeepingService {
  private readonly logger = new Logger(HousekeepingService.name);

  constructor(
    private readonly jobs: JobsService,
    private readonly keys: IdempotencyService,
    private readonly metrics: MetricsService,
  ) {}

  @Cron(CronExpression.EVERY_HOUR)
  purge(): Promise<unknown> {
    return this.quietly("housekeeping", async () => {
      await this.keys.purge();
      await this.metrics.purge();
    });
  }

  /** Two minutes after each window ends, when every server has saved its counts. */
  @Cron("0 2-59/5 * * * *")
  checkP95(): Promise<unknown> {
    return this.quietly("p95-check", () => this.metrics.checkP95());
  }

  private async quietly(name: string, work: () => Promise<unknown>): Promise<void> {
    if (process.env.NODE_ENV === "test") return;
    try {
      await this.jobs.onOneServer(name, 120, work);
    } catch (error) {
      this.logger.error(`${name} failed: ${(error as Error).message}`);
    }
  }
}
