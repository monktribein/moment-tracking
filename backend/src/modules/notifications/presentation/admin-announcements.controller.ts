import { Body, Controller, ForbiddenException, Get, Post, Query } from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { CurrentUser, type AuthenticatedUser } from "../../../common/decorators/current-user.decorator";
import { Roles } from "../../../common/decorators/roles.decorator";
import { AnnouncementsService } from "../application/announcements.service";
import { CreateAnnouncementDto, SimplePageDto } from "./dtos/device-token.dto";

/** Admin console (Super Admin / HR / executive of a company): send and list announcements. */
@ApiTags("Lead Collection - Notifications")
@ApiBearerAuth()
@Roles("super_admin", "hr", "executive")
@Controller("lead-collection/admin/announcements")
export class AdminAnnouncementsController {
  constructor(private readonly announcements: AnnouncementsService) {}

  private company(user: AuthenticatedUser): string {
    const id = String(user.companyId ?? "").trim();
    if (!id) throw new ForbiddenException("This admin account is not linked to a company.");
    return id;
  }

  /** Notifies (in-app + push) every active user of the company, or only the given roles. */
  @Post()
  async create(@CurrentUser() user: AuthenticatedUser, @Body() dto: CreateAnnouncementDto) {
    return { success: true, message: "Announcement sent", data: await this.announcements.create(this.company(user), dto, { id: user.id, name: user.name }) };
  }

  @Get()
  async list(@CurrentUser() user: AuthenticatedUser, @Query() query: SimplePageDto) {
    const r = await this.announcements.list(this.company(user), query.page, query.limit);
    return { success: true, data: r.items, pagination: { page: r.page, limit: r.limit, total: r.total } };
  }
}
