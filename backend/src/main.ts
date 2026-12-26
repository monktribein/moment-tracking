// First of all: it has to see the other modules being loaded.
import "./telemetry";
import { NestFactory } from "@nestjs/core";
import { DocumentBuilder, SwaggerModule } from "@nestjs/swagger";
import { Logger } from "nestjs-pino";
import { ConfigService } from "@nestjs/config";
import { AppModule } from "./app.module";
import { configureApp } from "./app.setup";
import { applyDnsServersFromEnvironment } from "./config/environment";
import { productionWarnings } from "./config/production-warnings";
import { configureDatabase } from "./database/database";

async function bootstrap(): Promise<void> {
  const isProduction = process.env.NODE_ENV === "production";
  applyDnsServersFromEnvironment();
  // Must run before any model connection exists.
  configureDatabase();

  const app = await NestFactory.create(AppModule, {
    bufferLogs: isProduction,
    // Local runs print only warnings, errors and the ready banner below;
    // NEST_LOG=verbose brings the full Nest startup log back.
    logger: isProduction
      ? undefined
      : process.env.NEST_LOG === "verbose"
        ? ["error", "warn", "log"]
        : ["error", "warn"],
  });
  app.enableShutdownHooks();
  const config = app.get(ConfigService);
  if (isProduction) app.useLogger(app.get(Logger));
  configureApp(app);
  if (isProduction) for (const warning of productionWarnings()) app.get(Logger).warn(warning, "Configuration");

  if (config.get<boolean>("swaggerEnabled")) {
    const swagger = new DocumentBuilder()
      .setTitle("Movement Tracking API")
      .setDescription(
        "Field agents, leads, attendance and GPS movement tracking, plus the Eco Sor Business Operations Platform.\n\n" +
          "Super Admin: POST /api/auth/login, then send `Authorization: Bearer <token>` to /api/lead-collection/admin/*.\n" +
          "Field agents: POST /api/lead-collection/auth/login, then the agent token on /api/lead-collection/agent/* (supervisors also /supervisor/*).\n" +
          "Eco Sor (staff, distributors, customers): POST /api/v1/auth/login with email or mobile + password, then the token on every /api/v1/* route. " +
          "A company Super Admin console token also works on /api/v1/* (as the admin role).",
      )
      .setVersion("1.0")
      .addBearerAuth()
      .build();
    SwaggerModule.setup("api/docs", app, SwaggerModule.createDocument(app, swagger));
  }

  const port = config.get<number>("port") ?? 5100;
  await app.listen(port, config.get<string>("host") ?? "0.0.0.0");
  const server = app.getHttpServer();
  server.keepAliveTimeout = 65_000;
  server.headersTimeout = 185_000;
  server.requestTimeout = 180_000;
  if (!isProduction)
    process.stdout.write(
      `Movement Tracking API ready: http://localhost:${port}/api\n` +
        `Health check: http://localhost:${port}/api/health\n` +
        (config.get<boolean>("swaggerEnabled") ? `API docs: http://localhost:${port}/api/docs\n` : ""),
    );
}

void bootstrap().catch((error: unknown) => {
  const message = error instanceof Error ? error.stack || error.message : String(error);
  process.stderr.write(`Movement Tracking API failed to start: ${message}\n`);
  process.exitCode = 1;
});
