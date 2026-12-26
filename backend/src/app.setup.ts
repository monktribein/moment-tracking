import { type INestApplication, ValidationPipe, VERSION_NEUTRAL, VersioningType } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import type { NestExpressApplication } from "@nestjs/platform-express";
import compression from "compression";
import helmet from "helmet";
import { constants } from "node:zlib";
import { ApiExceptionFilter } from "./common/filters/api-exception.filter";
import { RequestIdInterceptor } from "./common/interceptors/request-id.interceptor";
import { requestIdMiddleware } from "./common/logging/request-id";
import { MetricsService } from "./common/metrics/metrics.service";
import { devRequestLogMiddleware, perfEnabled, requestPerfMiddleware, startEventLoopMonitor } from "./common/perf/request-perf";
import { sessionCookieMiddleware } from "./common/session/session-cookie";
import { clientAddressMiddleware } from "./common/throttling/client-address";
import { SqlService } from "./database/sql/sql.service";
import { companyDomainOrigins } from "./modules/platform/application/company-domain-origins";

/** Everything a request passes through before it reaches a route. The server (main.ts) and the tests use the same. */
export function configureApp(app: INestApplication): void {
  const isProduction = process.env.NODE_ENV === "production";
  const config = app.get(ConfigService);
  app.setGlobalPrefix("api");
  app.enableVersioning({ type: VersioningType.URI, defaultVersion: VERSION_NEUTRAL });
  // Behind a load balancer the caller's address comes from its X-Forwarded-For header.
  if (config.get<boolean>("trustProxy")) (app as NestExpressApplication).set("trust proxy", 1);

  app.use(requestIdMiddleware());
  app.use(clientAddressMiddleware());
  app.use(app.get(MetricsService).middleware());
  if (perfEnabled()) {
    app.use(requestPerfMiddleware());
    startEventLoopMonitor();
  }
  if (!isProduction && process.env.NODE_ENV !== "test" && process.env.REQUEST_LOG !== "false") app.use(devRequestLogMiddleware());
  app.use(helmet());
  // An answer is one person's data: only their own browser may keep it, and asks again before using it (a
  // route can say otherwise). Matters where another server passes the answers on, with the session in a cookie.
  app.use(privateAnswers);
  // Brotli for browsers that take it, else gzip (the mobile apps). Quality 5 makes JSON clearly smaller
  // than gzip does, at about the same speed; answers under 1 KB are sent as they are.
  app.use(compression({ threshold: 1024, brotli: { params: { [constants.BROTLI_PARAM_QUALITY]: 5, [constants.BROTLI_PARAM_MODE]: constants.BROTLI_MODE_TEXT } } }));
  enableCors(app, isProduction);
  app.use(sessionCookieMiddleware());

  app.useGlobalPipes(new ValidationPipe({ transform: true, whitelist: true, forbidNonWhitelisted: true, stopAtFirstError: false }));
  app.useGlobalFilters(new ApiExceptionFilter());
  app.useGlobalInterceptors(new RequestIdInterceptor());
}

function privateAnswers(_request: unknown, response: { setHeader(name: string, value: string): void }, next: () => void): void {
  response.setHeader("Cache-Control", "private, no-cache");
  next();
}

function enableCors(app: INestApplication, isProduction: boolean): void {
  const config = app.get(ConfigService);
  // A company's own domain (set by the platform owner) is allowed too, without editing CORS_ORIGINS.
  const companyDomainAllowed = companyDomainOrigins(app.get(SqlService, { strict: false }));
  app.enableCors({
    origin: (origin: string | undefined, callback: (err: Error | null, allow?: boolean) => void) => {
      // Native apps and server-to-server calls send no Origin header.
      if (!origin) return callback(null, true);
      const configured = config.get<string[]>("corsOrigins") ?? [];
      const normalized = origin.trim().replace(/\/+$/, "");
      const allowed =
        configured.map((o) => o.replace(/\/+$/, "")).includes(normalized) ||
        (!isProduction && (/^http:\/\/localhost:[0-9]+$/.test(normalized) || /^http:\/\/127\.0\.0\.1:[0-9]+$/.test(normalized)));
      if (allowed) return callback(null, true);
      companyDomainAllowed(normalized).then(
        (ok) => callback(null, ok),
        () => callback(null, false),
      );
    },
    credentials: true,
    methods: ["GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    // Not X-Session: the session cookie is for a dashboard on the API's own address (see session-cookie.ts).
    allowedHeaders: ["Authorization", "Content-Type", "X-Request-Id", "X-Session-Id", "Idempotency-Key"],
    exposedHeaders: ["X-Request-Id", "Idempotent-Replayed", "Retry-After", "Content-Disposition"],
    maxAge: 86_400,
  });
}
