import { type CallHandler, Controller, type ExecutionContext, HttpCode, Injectable, type NestInterceptor, Post, Req, Res, SetMetadata } from "@nestjs/common";
import { Reflector } from "@nestjs/core";
import { ApiTags } from "@nestjs/swagger";
import type { NextFunction, Request, Response } from "express";
import { map, type Observable } from "rxjs";
import { Public } from "../decorators/public.decorator";

/**
 * Keeps the web dashboard's session in a cookie that page scripts cannot read, instead of in the
 * browser's storage. It works when the dashboard and the API share one address (the dashboard's host
 * forwards /api to this server). The dashboard asks for it with the header `X-Session: cookie`; the
 * mobile apps, and a dashboard on another address, keep sending `Authorization: Bearer <token>`.
 *
 * The cookie alone signs nobody in: the header is needed too. Another website can neither read the
 * cookie (HttpOnly), nor have it sent (SameSite=Strict), nor add the header (CORS does not allow it).
 */
const asksForCookie = (request: Request): boolean => request.get("x-session") === "cookie";

/** The __Host- prefix makes the browser insist on HTTPS, this exact host and path "/". */
export const sessionCookieName = (): string => (process.env.NODE_ENV === "production" ? "__Host-mt_session" : "mt_session");

const attributes = () => ({ httpOnly: true, secure: process.env.NODE_ENV === "production", sameSite: "strict", path: "/" }) as const;

/** The value as it was sent: a token has only letters, digits, "-", "_" and ".", so nothing in it is escaped. */
export function readCookie(header: string | undefined, name: string): string | undefined {
  for (const part of (header ?? "").split(";")) {
    const at = part.indexOf("=");
    if (at > 0 && part.slice(0, at).trim() === name) return part.slice(at + 1).trim();
  }
  return undefined;
}

/** Seconds until a token expires, read from the token itself. */
export function secondsLeft(token: string, now = Date.now()): number {
  try {
    const { exp } = JSON.parse(Buffer.from(token.split(".")[1], "base64url").toString("utf8")) as { exp?: number };
    return exp ? Math.max(0, exp - Math.floor(now / 1000)) : 0;
  } catch {
    return 0;
  }
}

/** Turns the session cookie into the Authorization header every guard already understands. */
export function sessionCookieMiddleware() {
  return (request: Request, _response: Response, next: NextFunction): void => {
    if (!request.headers.authorization && asksForCookie(request)) {
      const token = readCookie(request.headers.cookie, sessionCookieName());
      if (token) request.headers.authorization = `Bearer ${token}`;
    }
    next();
  };
}

const ISSUES_SESSION = "session:issues";

/** On a route whose answer holds a new session token in `data.token` (sign-in, refresh, change password). */
export const IssuesSession = () => SetMetadata(ISSUES_SESSION, true);

/** Moves the new token from the answer into the cookie, for a caller that asked for one. */
@Injectable()
export class SessionCookieInterceptor implements NestInterceptor {
  constructor(private readonly reflector: Reflector) {}

  intercept(context: ExecutionContext, next: CallHandler): Observable<unknown> {
    const http = context.switchToHttp();
    if (!this.reflector.get<boolean>(ISSUES_SESSION, context.getHandler()) || !asksForCookie(http.getRequest<Request>())) return next.handle();
    return next.handle().pipe(
      map((body: { data?: { token?: string } }) => {
        const token = body?.data?.token;
        if (!token) return body;
        http.getResponse<Response>().cookie(sessionCookieName(), token, { ...attributes(), maxAge: secondsLeft(token) * 1000 });
        const data = { ...body.data };
        delete data.token;
        return { ...body, data };
      }),
    );
  }
}

@ApiTags("Super Admin")
@Controller("session")
export class SessionController {
  /** Sign-out in the browser: removes the session cookie. Needs no valid session, so an expired one can be cleared too. */
  @Public()
  @Post("end")
  @HttpCode(200)
  end(@Req() request: Request, @Res({ passthrough: true }) response: Response) {
    if (asksForCookie(request)) response.clearCookie(sessionCookieName(), attributes());
    return { success: true, data: { ended: true } };
  }
}
