import { Body, Controller, Get, HttpCode, Post } from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { Throttle } from "@nestjs/throttler";
import { CurrentUser, type AuthenticatedUser } from "../../../common/decorators/current-user.decorator";
import { Public } from "../../../common/decorators/public.decorator";
import { Roles } from "../../../common/decorators/roles.decorator";
import { Repeatable } from "../../../common/idempotency/idempotency.interceptor";
import { IssuesSession } from "../../../common/session/session-cookie";
import { loginLimits } from "../../../common/throttling/login-limits";
import { AdminAuthService } from "../application/admin-auth.service";
import { PLATFORM_OWNER_ROLE, SUPER_ADMIN_ROLE } from "../domain/super-admin.constants";
import { AdminLoginDto, ChangeAdminPasswordDto, SwitchAdminCompanyDto } from "./dtos/admin-auth.dto";

/**
 * Console sign-in for the platform owner and Super Admins (same endpoint; the
 * returned `admin.role` tells them apart). Use the token as
 * `Authorization: Bearer <token>`: a Super Admin on /api/lead-collection/admin/*,
 * the platform owner on /api/platform/*.
 */
@ApiTags("Super Admin")
@Controller("auth")
export class AdminAuthController {
  constructor(private readonly auth: AdminAuthService) {}

  @Public()
  @Post("login")
  @HttpCode(200)
  @Throttle(loginLimits("email"))
  @IssuesSession()
  async login(@Body() dto: AdminLoginDto) {
    return { success: true, data: await this.auth.login(dto) };
  }

  @ApiBearerAuth()
  @Roles(SUPER_ADMIN_ROLE, PLATFORM_OWNER_ROLE)
  @Get("me")
  async me(@CurrentUser() user: AuthenticatedUser) {
    return { success: true, data: await this.auth.me(user.id, user.companyId ?? null) };
  }

  /** A Super Admin with more than one company: a new session in another of them (see `admin.companies`). */
  @ApiBearerAuth()
  @Roles(SUPER_ADMIN_ROLE)
  @Post("switch-company")
  @HttpCode(200)
  @Repeatable()
  @IssuesSession()
  async switchCompany(@CurrentUser() user: AuthenticatedUser, @Body() dto: SwitchAdminCompanyDto) {
    return { success: true, data: await this.auth.switchCompany(user.id, dto.companyId) };
  }

  @ApiBearerAuth()
  @Roles(SUPER_ADMIN_ROLE, PLATFORM_OWNER_ROLE)
  @Post("change-password")
  @HttpCode(200)
  @Throttle({ default: { limit: 10, ttl: 900_000 } })
  @IssuesSession()
  async changePassword(@CurrentUser() user: AuthenticatedUser, @Body() dto: ChangeAdminPasswordDto) {
    return { success: true, data: await this.auth.changePassword(user.id, dto, user.companyId ?? null) };
  }
}
