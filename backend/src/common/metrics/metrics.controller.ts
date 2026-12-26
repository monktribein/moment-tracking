import { Controller, Get, Header, NotFoundException, Req } from "@nestjs/common";
import { ApiExcludeController } from "@nestjs/swagger";
import { SkipThrottle } from "@nestjs/throttler";
import type { Request } from "express";
import { createHash, timingSafeEqual } from "node:crypto";
import { Public } from "../decorators/public.decorator";
import { JobsService } from "../jobs/jobs.service";
import { MetricsService } from "./metrics.service";

const digest = (text: string) => createHash("sha256").update(text).digest();

/** GET /api/metrics for Prometheus, Grafana Cloud and similar. Off (404) until METRICS_TOKEN is set. */
@ApiExcludeController()
@Controller("metrics")
export class MetricsController {
  constructor(
    private readonly metrics: MetricsService,
    private readonly jobs: JobsService,
  ) {}

  /** Not a person's route: a monitoring service signs in with `Authorization: Bearer <METRICS_TOKEN>`. */
  @Public()
  @SkipThrottle({ default: true, ipAbuse: true })
  @Get()
  @Header("Content-Type", "text/plain; version=0.0.4; charset=utf-8")
  @Header("Cache-Control", "no-store")
  async read(@Req() request: Request): Promise<string> {
    const token = process.env.METRICS_TOKEN?.trim();
    const given = /^Bearer (.+)$/i.exec(request.get("authorization") ?? "")?.[1] ?? "";
    if (!token || !timingSafeEqual(digest(token), digest(given))) throw new NotFoundException();
    const jobs = await this.jobs.counts();
    return this.metrics.prometheus({ jobs_waiting: jobs.waiting, jobs_running: jobs.running, jobs_failed: jobs.failed });
  }
}
