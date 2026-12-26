import { type BeforeApplicationShutdown, Controller, Get, Header, ServiceUnavailableException } from "@nestjs/common";
import { InjectConnection } from "../database/orm-nest";
import type { Connection } from "../database/orm";
import { LEAD_CONNECTION } from "../modules/lead-collection/domain/lead-collection.constants";
import { RedisService } from "./cache/redis.service";
import { Public } from "./decorators/public.decorator";

/**
 * /api/health/live = the process is up; /api/health (= /ready) = the database answers too. The load
 * balancer asks /ready: a server that is about to stop says no there, so it gets no new requests while it
 * finishes the ones it has. SHUTDOWN_DRAIN_SECONDS is how long the balancer needs to notice (0 on Render,
 * which moves the traffic before it stops a server).
 */
@Controller("health")
export class HealthController implements BeforeApplicationShutdown {
  private stopping = false;

  constructor(
    @InjectConnection(LEAD_CONNECTION) private readonly connection: Connection,
    private readonly redis: RedisService,
  ) {}

  async beforeApplicationShutdown(): Promise<void> {
    this.stopping = true;
    const seconds = Number(process.env.SHUTDOWN_DRAIN_SECONDS);
    if (seconds > 0) await new Promise((resolve) => setTimeout(resolve, Math.min(seconds, 60) * 1000));
  }

  @Public()
  @Get("live")
  @Header("Cache-Control", "no-store")
  live(): Record<string, unknown> {
    return {
      success: true,
      data: { service: "movement-tracking-api", status: "alive", timestamp: new Date().toISOString() },
    };
  }

  @Public()
  @Get()
  @Header("Cache-Control", "no-store")
  status(): Promise<Record<string, unknown>> {
    return this.ready();
  }

  @Public()
  @Get("ready")
  @Header("Cache-Control", "no-store")
  async ready(): Promise<Record<string, unknown>> {
    if (this.stopping) throw new ServiceUnavailableException("This server is stopping");
    // Redis is only reported: without it the API still works, from each server's own memory.
    const checks: { database: boolean; redis?: boolean } = { database: false, ...(this.redis.configured ? { redis: this.redis.ready } : {}) };
    try {
      if (this.connection.readyState === 1) {
        await this.connection.db?.admin().ping();
        checks.database = true;
      }
    } catch {
      checks.database = false;
    }
    const data = {
      service: "movement-tracking-api",
      status: checks.database ? "ready" : "degraded",
      checks,
      timestamp: new Date().toISOString(),
    };
    if (!checks.database)
      throw new ServiceUnavailableException({ message: "Service dependencies are not ready", data });
    return { success: true, data };
  }
}
