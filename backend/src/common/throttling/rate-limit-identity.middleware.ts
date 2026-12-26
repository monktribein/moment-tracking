import { Injectable, type NestMiddleware } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { JwtService } from "@nestjs/jwt";
import type { NextFunction, Request, Response } from "express";

/**
 * Lets the rate limits count each signed-in person instead of their office's one internet address.
 * The limits run before the /api/v1 guards know who is calling, so the token's signature is checked
 * here too. An invalid token is simply not used: the request counts for its address and is refused later.
 */
@Injectable()
export class RateLimitIdentityMiddleware implements NestMiddleware {
  private readonly jwt: JwtService;

  constructor(config: ConfigService) {
    this.jwt = new JwtService({
      secret: config.get<string>("jwtSecret") || "development-only-secret",
      verifyOptions: { issuer: config.get<string>("jwtIssuer"), audience: config.get<string>("jwtAudience") },
    });
  }

  use(request: Request & { rateLimitUserId?: string }, _response: Response, next: NextFunction): void {
    const [scheme, token] = (request.headers.authorization ?? "").split(" ");
    if (scheme?.toLowerCase() === "bearer" && token) {
      try {
        const { sub } = this.jwt.verify<{ sub?: string }>(token);
        if (sub) request.rateLimitUserId = sub;
      } catch {
        // Not a console or Eco Sor token, or expired.
      }
    }
    next();
  }
}
