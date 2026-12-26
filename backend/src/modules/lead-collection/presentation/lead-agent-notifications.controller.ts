import { Body, Controller, Delete, Get, HttpCode, Param, Post, Put, Query, UseGuards } from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { SkipThrottle } from "@nestjs/throttler";
import { Public } from "../../../common/decorators/public.decorator";
import { isId } from "../../../common/eco/http";
import { SqlService } from "../../../database/sql/sql.service";
import type { AuthenticatedLeadUser } from "../domain/lead-collection.types";
import { CurrentLeadAgent } from "./decorators/current-lead-agent.decorator";
import { LeadAgentGuard } from "./guards/lead-agent.guard";
import { PushService } from "../../notifications/application/push.service";
import { RefreshDeviceTokenDto, RegisterDeviceTokenDto, RemoveDeviceTokenDto, SimplePageDto } from "../../notifications/presentation/dtos/device-token.dto";
import { KeepsCache } from "../../../common/cache/cache.interceptor";

/**
 * Field app (movement tracking): device tokens and the agent's notification history.
 * Signed in with a field-agent token (LeadAgentGuard), not an Eco Sor token.
 */
@ApiTags("Lead Collection - Notifications")
@ApiBearerAuth()
@Public()
@UseGuards(LeadAgentGuard)
@SkipThrottle({ default: true, ipAbuse: true })
@KeepsCache()
@Controller("lead-collection/agent")
export class LeadAgentNotificationsController {
  constructor(
    private readonly push: PushService,
    private readonly sql: SqlService,
  ) {}

  /** Save this device's FCM token (after login). Idempotent; a token already known moves to this agent. */
  @Post("device-token")
  @HttpCode(200)
  async register(@CurrentLeadAgent() agent: AuthenticatedLeadUser, @Body() dto: RegisterDeviceTokenDto) {
    await this.push.register(agent, { token: dto.fcmToken, platform: dto.platform ?? "android", app: "field" });
    return { success: true, data: { registered: true } };
  }

  /** FCM rotated the token: replace oldToken (if given) with fcmToken. */
  @Put("device-token")
  @HttpCode(200)
  async refresh(@CurrentLeadAgent() agent: AuthenticatedLeadUser, @Body() dto: RefreshDeviceTokenDto) {
    await this.push.refresh(agent, { token: dto.fcmToken, platform: dto.platform ?? "android", app: "field" }, dto.oldToken);
    return { success: true, data: { refreshed: true } };
  }

  /** Logout: stop pushes to this device. */
  @Delete("device-token")
  @HttpCode(200)
  async remove(@CurrentLeadAgent() agent: AuthenticatedLeadUser, @Body() dto: RemoveDeviceTokenDto) {
    return { success: true, data: { removed: (await this.push.unregister(agent, dto.fcmToken)).removed > 0 } };
  }

  /** The agent's notification history, newest first. */
  @Get("notifications")
  async list(@CurrentLeadAgent() agent: AuthenticatedLeadUser, @Query() query: SimplePageDto) {
    const page = query.page ?? 1;
    const limit = query.limit ?? 20;
    const unreadOnly = query.unread === true;
    const items = await this.sql.all(
      `SELECT id, event, title, body, data, is_read, read_at, created_at FROM leads.notifications
        WHERE user_id = $1 AND company_id = $2 AND ($3::boolean = false OR is_read = false)
        ORDER BY created_at DESC, id DESC LIMIT $4 OFFSET $5`,
      [agent.id, agent.companyId, unreadOnly, limit, (page - 1) * limit],
    );
    const counts = await this.sql.one<{ total: number; unread: number }>(
      `SELECT count(*) FILTER (WHERE $3::boolean = false OR is_read = false)::int AS total, count(*) FILTER (WHERE is_read = false)::int AS unread
         FROM leads.notifications WHERE user_id = $1 AND company_id = $2`,
      [agent.id, agent.companyId, unreadOnly],
    );
    return { success: true, data: items, pagination: { page, limit, total: counts?.total ?? 0 }, unread: counts?.unread ?? 0 };
  }

  @Post("notifications/read-all")
  @HttpCode(200)
  async readAll(@CurrentLeadAgent() agent: AuthenticatedLeadUser) {
    const marked = await this.sql.exec(`UPDATE leads.notifications SET is_read = true, read_at = now() WHERE user_id = $1 AND is_read = false`, [agent.id]);
    return { success: true, data: { marked } };
  }

  @Post("notifications/:id/read")
  @HttpCode(200)
  async read(@CurrentLeadAgent() agent: AuthenticatedLeadUser, @Param("id") id: string) {
    if (isId(id)) await this.sql.exec(`UPDATE leads.notifications SET is_read = true, read_at = now() WHERE id = $1 AND user_id = $2 AND is_read = false`, [id, agent.id]);
    return { success: true, data: { read: true } };
  }
}
