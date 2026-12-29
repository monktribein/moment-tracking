import { BadRequestException, Body, Get, HttpCode, Param, Post, Query } from "@nestjs/common";
import { Transform } from "class-transformer";
import { IsBoolean, IsIn, IsOptional, IsString, MaxLength, MinLength } from "class-validator";
import { IsEntityId } from "../../../common/decorators/is-entity-id.decorator";
import { ok, paged } from "../../../common/eco/http";
import { paginate, PageQueryDto, Where } from "../../../common/eco/pagination";
import { AnnouncementsService } from "../application/announcements.service";
import { CreateAnnouncementDto, SimplePageDto } from "./dtos/device-token.dto";
import { SqlService } from "../../../database/sql/sql.service";
import type { Principal } from "../../rbac/domain/principal";
import { Actor, Permissions, RequireRoles } from "../../rbac/presentation/decorators";
import { EcoController } from "../../rbac/presentation/eco-controller.decorator";
import { PushService } from "../application/push.service";
import { KeepsCache } from "../../../common/cache/cache.interceptor";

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
  @IsIn(["android", "ios", "web"]) platform!: "android" | "ios" | "web";
  @IsIn(["employee", "customer", "distributor", "web", "admin"]) app!: "employee" | "customer" | "distributor" | "web" | "admin";
}

@KeepsCache()
@EcoController("notifications", "Eco Sor - Notifications")
export class NotificationsController {
  constructor(
    private readonly sql: SqlService,
    private readonly push: PushService,
    private readonly announcements: AnnouncementsService,
  ) {}

  @Get()
  @Permissions("notifications.view")
  async mine(@Actor() actor: Principal, @Query() query: NotificationQueryDto) {
    const where = new Where().eq("n.company_id = ?", actor.companyId).eq("n.user_id = ?", actor.id);
    if (query.unread) where.raw("n.is_read = false");
    const r = await paginate(this.sql, { select: "n.id, n.event, n.title, n.body, n.data, n.is_read, n.read_at, n.created_at", from: "leads.notifications n", where, sorts: { createdAt: "n.created_at" }, query, tiebreak: "n.id" });
    const unread = await this.sql.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.notifications WHERE company_id = $1 AND user_id = $2 AND is_read = false`, [actor.companyId, actor.id]);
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
   * the Employee, customer, distributor and Admin apps and the web dashboard after sign-in (and when Firebase
   * gives them a new token).
   */
  @Post("devices")
  @Permissions("notifications.view")
  @HttpCode(200)
  async registerDevice(@Actor() actor: Principal, @Body() dto: RegisterDeviceDto) {
    // A Super Admin uses the dashboard and the Admin app; the other apps are for the people of the company.
    if (actor.kind !== "user" && dto.app !== "web" && dto.app !== "admin") throw new BadRequestException("This app is not for a Super Admin");
    if (actor.kind === "user" && dto.app === "admin") throw new BadRequestException("The Admin app is for Super Admins");
    return ok(await this.push.register(actor, dto));
  }

  /** At sign-out: this phone stops receiving the person's notifications. */
  @Post("devices/remove")
  @Permissions("notifications.view")
  @HttpCode(200)
  async removeDevice(@Actor() actor: Principal, @Body() dto: DeviceTokenDto) {
    return ok(await this.push.unregister(actor, dto.token));
  }

  /** Company admin: announce to everyone (or some roles); each recipient gets it in-app and as a push. */
  @Post("announcements")
  @RequireRoles("admin")
  @HttpCode(200)
  async announce(@Actor() actor: Principal, @Body() dto: CreateAnnouncementDto) {
    return ok(await this.announcements.create(actor.companyId, dto, { id: actor.kind === "user" ? actor.id : null, name: actor.name }));
  }

  @Get("announcements")
  @RequireRoles("admin")
  async listAnnouncements(@Actor() actor: Principal, @Query() query: SimplePageDto) {
    const r = await this.announcements.list(actor.companyId, query.page, query.limit);
    return paged(r.items, r.page, r.limit, r.total);
  }

  @Post("read-all")
  @Permissions("notifications.view")
  @HttpCode(200)
  async readAll(@Actor() actor: Principal) {
    const n = await this.sql.exec(`UPDATE leads.notifications SET is_read = true, read_at = now() WHERE user_id = $1 AND is_read = false`, [actor.id]);
    return ok({ marked: n });
  }
}

