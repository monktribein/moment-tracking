import { BadRequestException, Body, Delete, Get, HttpCode, Param, Post, Put, Query } from "@nestjs/common";
import { Transform } from "class-transformer";
import { IsBoolean, IsOptional } from "class-validator";
import { IsEntityId } from "../../../common/decorators/is-entity-id.decorator";
import { ok, paged } from "../../../common/eco/http";
import { paginate, PageQueryDto, Where } from "../../../common/eco/pagination";
import { AnnouncementsService } from "../application/announcements.service";
import { PushNotificationService } from "../application/push-notification.service";
import { CreateAnnouncementDto, RefreshDeviceTokenDto, RegisterDeviceTokenDto, RemoveDeviceTokenDto, SimplePageDto } from "./dtos/device-token.dto";
import { SqlService } from "../../../database/sql/sql.service";
import type { Principal } from "../../rbac/domain/principal";
import { Actor, Permissions, RequireRoles } from "../../rbac/presentation/decorators";
import { EcoController } from "../../rbac/presentation/eco-controller.decorator";

class NotificationQueryDto extends PageQueryDto {
  @IsOptional() @Transform(({ value }) => value === true || value === "true") @IsBoolean() unread?: boolean;
}
class IdParam {
  @IsEntityId() id!: string;
}

@EcoController("notifications", "Eco Sor - Notifications")
export class NotificationsController {
  constructor(
    private readonly sql: SqlService,
    private readonly push: PushNotificationService,
    private readonly announcements: AnnouncementsService,
  ) {}

  /** Device tokens belong to staff logins (lead_users); a console Super Admin has none. */
  private staff(actor: Principal): Principal {
    if (actor.kind !== "user") throw new BadRequestException("Push devices can only be registered by a staff, distributor or customer login");
    return actor;
  }

  /** Save this device's FCM token (after login). Idempotent; supports many devices per user. */
  @Post("device-token")
  @Permissions("notifications.view")
  @HttpCode(200)
  async registerDeviceToken(@Actor() actor: Principal, @Body() dto: RegisterDeviceTokenDto) {
    const me = this.staff(actor);
    await this.push.registerToken(me.companyId, me.id, dto.fcmToken, dto.platform, "eco");
    return ok({ registered: true });
  }

  /** FCM rotated the token: replace oldToken (if given) with fcmToken. */
  @Put("device-token")
  @Permissions("notifications.view")
  @HttpCode(200)
  async refreshDeviceToken(@Actor() actor: Principal, @Body() dto: RefreshDeviceTokenDto) {
    const me = this.staff(actor);
    await this.push.refreshToken(me.companyId, me.id, dto.oldToken, dto.fcmToken, dto.platform, "eco");
    return ok({ refreshed: true });
  }

  /** Logout: stop pushes to this device. */
  @Delete("device-token")
  @Permissions("notifications.view")
  @HttpCode(200)
  async removeDeviceToken(@Actor() actor: Principal, @Body() dto: RemoveDeviceTokenDto) {
    return ok({ removed: await this.push.removeToken(actor.id, dto.fcmToken) });
  }

  /** Company admin: announce to everyone (or some roles); each recipient gets it in-app and as a push. */
  @Post("announcements")
  @RequireRoles("admin")
  async announce(@Actor() actor: Principal, @Body() dto: CreateAnnouncementDto) {
    return ok(await this.announcements.create(actor.companyId, dto, { id: actor.kind === "user" ? actor.id : null, name: actor.name }));
  }

  @Get("announcements")
  @RequireRoles("admin")
  async listAnnouncements(@Actor() actor: Principal, @Query() query: SimplePageDto) {
    const r = await this.announcements.list(actor.companyId, query.page, query.limit);
    return paged(r.items, r.page, r.limit, r.total);
  }

  @Get()
  @Permissions("notifications.view")
  async mine(@Actor() actor: Principal, @Query() query: NotificationQueryDto) {
    const where = new Where().eq("n.company_id = ?", actor.companyId).eq("n.user_id = ?", actor.id);
    if (query.unread) where.raw("n.is_read = false");
    const r = await paginate(this.sql, { select: "n.id, n.event, n.title, n.body, n.data, n.is_read, n.read_at, n.created_at", from: "leads.notifications n", where, sorts: { createdAt: "n.created_at" }, query, tiebreak: "n.id" });
    const unread = await this.sql.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.notifications WHERE user_id = $1 AND is_read = false`, [actor.id]);
    return { ...paged(r.items, r.page, r.limit, r.total), unread: unread?.n ?? 0 };
  }

  @Post(":id/read")
  @Permissions("notifications.view")
  @HttpCode(200)
  async read(@Actor() actor: Principal, @Param() { id }: IdParam) {
    await this.sql.exec(`UPDATE leads.notifications SET is_read = true, read_at = now() WHERE id = $1 AND user_id = $2 AND is_read = false`, [id, actor.id]);
    return ok({ read: true });
  }

  @Post("read-all")
  @Permissions("notifications.view")
  @HttpCode(200)
  async readAll(@Actor() actor: Principal) {
    const n = await this.sql.exec(`UPDATE leads.notifications SET is_read = true, read_at = now() WHERE user_id = $1 AND is_read = false`, [actor.id]);
    return ok({ marked: n });
  }
}

