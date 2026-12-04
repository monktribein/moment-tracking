import { BadRequestException, Body, Get, HttpCode, Param, Post, Query } from "@nestjs/common";
import { Transform } from "class-transformer";
import { IsBoolean, IsIn, IsOptional, IsString, MaxLength, MinLength } from "class-validator";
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
import { PushService } from "../application/push.service";

class NotificationQueryDto extends PageQueryDto {
  @IsOptional() @Transform(({ value }) => value === true || value === "true") @IsBoolean() unread?: boolean;
}
class IdParam {
  @IsEntityId() id!: string;
}
/** A phone's Firebase Cloud Messaging registration token. */
class DeviceTokenDto {
  @IsString() @MinLength(20) @MaxLength(4096) token!: string;
}
class RegisterDeviceDto extends DeviceTokenDto {
  @IsIn(["android", "ios"]) platform!: "android" | "ios";
  @IsIn(["employee", "customer"]) app!: "employee" | "customer";
}

@EcoController("notifications", "Eco Sor - Notifications")
export class NotificationsController {
  constructor(
    private readonly sql: SqlService,
    private readonly push: PushService,
  ) {}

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

  /**
   * The app on this phone receives the signed-in person's notifications as push messages. Sent by
   * the Employee and customer apps after sign-in (and when Firebase gives them a new token).
   */
  @Post("devices")
  @Permissions("notifications.view")
  @HttpCode(200)
  async registerDevice(@Actor() actor: Principal, @Body() dto: RegisterDeviceDto) {
    if (actor.kind !== "user") throw new BadRequestException("Push notifications are for the Eco Sor mobile apps");
    return ok(await this.push.register(actor, dto));
  }

  /** At sign-out: this phone stops receiving the person's notifications. */
  @Post("devices/remove")
  @Permissions("notifications.view")
  @HttpCode(200)
  async removeDevice(@Actor() actor: Principal, @Body() dto: DeviceTokenDto) {
    return ok(await this.push.unregister(actor, dto.token));
  }

  @Post("read-all")
  @Permissions("notifications.view")
  @HttpCode(200)
  async readAll(@Actor() actor: Principal) {
    const n = await this.sql.exec(`UPDATE leads.notifications SET is_read = true, read_at = now() WHERE user_id = $1 AND is_read = false`, [actor.id]);
    return ok({ marked: n });
  }
}

