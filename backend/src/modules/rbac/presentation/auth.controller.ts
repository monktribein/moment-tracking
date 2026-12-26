import { Body, Get, Header, HttpCode, Param, Post } from "@nestjs/common";
import { Throttle } from "@nestjs/throttler";
import { loginLimits } from "../../../common/throttling/login-limits";
import { accountRateLimitTracker } from "../../../common/throttling/rate-limit-trackers";
import { ok } from "../../../common/eco/http";
import { Repeatable } from "../../../common/idempotency/idempotency.interceptor";
import { IssuesSession } from "../../../common/session/session-cookie";
import { EcoAuthService } from "../application/eco-auth.service";
import type { Principal } from "../domain/principal";
import { ChangePasswordDto, EcoLoginDto, ForgotPasswordDto, ResetPasswordDto } from "./auth.dto";
import { Actor, OpenRoute } from "./decorators";
import { EcoController } from "./eco-controller.decorator";

const perAccount = (limit: number) => ({ default: { limit, ttl: 900_000, getTracker: accountRateLimitTracker("identifier") } });

@EcoController("auth", "Eco Sor - Auth")
export class EcoAuthController {
  constructor(private readonly auth: EcoAuthService) {}

  /** Staff, distributors and customers sign in with email or mobile number + password. */
  @Post("login")
  @OpenRoute()
  @HttpCode(200)
  @Throttle(loginLimits("identifier"))
  @IssuesSession()
  async login(@Body() dto: EcoLoginDto) {
    return ok(await this.auth.login(dto.identifier, dto.password));
  }

  /**
   * A company's name and logo for its own sign-in page (the dashboard link /<web name>), so its
   * staff never see the platform's brand. Takes the web name (slug) or the company id. Public on
   * purpose: only what that login page shows.
   */
  @Get("brand/:key")
  @OpenRoute()
  @Throttle({ default: { limit: 60, ttl: 60_000 } })
  // Public and the same for everyone: the browser need not ask again every time the page opens.
  @Header("Cache-Control", "public, max-age=60")
  async brand(@Param("key") key: string) {
    return ok(await this.auth.brand(key));
  }

  @Get("me")
  async me(@Actor() actor: Principal) {
    return ok(await this.auth.me(actor));
  }

  @Post("refresh")
  @HttpCode(200)
  @Repeatable()
  @IssuesSession()
  async refresh(@Actor() actor: Principal) {
    return ok(await this.auth.refresh(actor));
  }

  @Post("logout")
  @HttpCode(200)
  async logout(@Actor() actor: Principal) {
    await this.auth.logout(actor);
    return ok({ loggedOut: true });
  }

  @Post("change-password")
  @HttpCode(200)
  @Throttle({ default: { limit: 10, ttl: 900_000 } })
  @IssuesSession()
  async changePassword(@Actor() actor: Principal, @Body() dto: ChangePasswordDto) {
    return ok(await this.auth.changePassword(actor, dto.currentPassword, dto.newPassword));
  }

  @Post("forgot-password")
  @OpenRoute()
  @HttpCode(200)
  @Throttle(perAccount(5))
  async forgot(@Body() dto: ForgotPasswordDto) {
    await this.auth.forgotPassword(dto.identifier);
    return ok({ message: "If the account exists, a code was sent to its WhatsApp number." });
  }

  @Post("reset-password")
  @OpenRoute()
  @HttpCode(200)
  @Throttle(perAccount(10))
  async reset(@Body() dto: ResetPasswordDto) {
    await this.auth.resetPassword(dto.identifier, dto.otp, dto.newPassword);
    return ok({ message: "Password changed. Sign in with the new password." });
  }
}

