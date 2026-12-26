/* eslint-disable @typescript-eslint/no-require-imports -- loaded only when tracing is on */
import type * as Express from "@opentelemetry/instrumentation-express";
import type * as Http from "@opentelemetry/instrumentation-http";
import type * as Redis from "@opentelemetry/instrumentation-ioredis";
import type * as Pg from "@opentelemetry/instrumentation-pg";
import type * as Pino from "@opentelemetry/instrumentation-pino";
import type * as Undici from "@opentelemetry/instrumentation-undici";
import type * as Sdk from "@opentelemetry/sdk-node";
import { PRIVATE_QUERY, safePath } from "./safe-url";

export interface Tracing {
  /** Sends what is still waiting. */
  shutdown(): Promise<void>;
}

/** Values the libraries hide by themselves, plus ours: signed links, codes, and what people search for. */
const HIDDEN_QUERY = ["sig", "Signature", "AWSAccessKeyId", "X-Goog-Signature", "X-Amz-Signature", "X-Amz-Credential", "X-Amz-Security-Token", ...PRIVATE_QUERY];

/**
 * Starts OpenTelemetry when OTEL_EXPORTER_OTLP_ENDPOINT is set; else returns null and loads nothing. One
 * trace shows a request with its database queries, Redis calls and calls to other services, and its id is
 * in the log lines too (trace_id). SQL is recorded without its values, and no request or answer bodies are.
 * The usual OTEL_* settings work: OTEL_EXPORTER_OTLP_HEADERS for the key of the tracing service,
 * OTEL_TRACES_SAMPLER=parentbased_traceidratio with OTEL_TRACES_SAMPLER_ARG=0.1 for one request in ten.
 */
export function startTracing(env: NodeJS.ProcessEnv = process.env): Tracing | null {
  if (!env.OTEL_EXPORTER_OTLP_ENDPOINT?.trim() || env.OTEL_SDK_DISABLED === "true") return null;
  // Traces only, unless asked for: response times and logs have their own way out.
  env.OTEL_METRICS_EXPORTER ??= "none";
  env.OTEL_LOGS_EXPORTER ??= "none";
  env.OTEL_SERVICE_NAME ??= "movement-tracking-api";

  const { startNodeSdk } = require("@opentelemetry/sdk-node") as typeof Sdk;
  const { HttpInstrumentation } = require("@opentelemetry/instrumentation-http") as typeof Http;
  const { ExpressInstrumentation, ExpressLayerType } = require("@opentelemetry/instrumentation-express") as typeof Express;
  const { PgInstrumentation } = require("@opentelemetry/instrumentation-pg") as typeof Pg;
  const { UndiciInstrumentation } = require("@opentelemetry/instrumentation-undici") as typeof Undici;
  const { IORedisInstrumentation } = require("@opentelemetry/instrumentation-ioredis") as typeof Redis;
  const { PinoInstrumentation } = require("@opentelemetry/instrumentation-pino") as typeof Pino;

  return startNodeSdk({
    logLevel: env.OTEL_LOG_LEVEL ?? "warn",
    resourceAttributes: {
      "service.version": env.RENDER_GIT_COMMIT || env.GIT_COMMIT || "unknown",
      "deployment.environment.name": env.NODE_ENV ?? "development",
    },
    instrumentations: [
      new HttpInstrumentation({
        ignoreIncomingRequestHook: (request) => request.method === "OPTIONS" || /^\/api\/(health|metrics)\b/.test(request.url ?? ""),
        redactedQueryParams: HIDDEN_QUERY,
        redactedQueryParamsServer: HIDDEN_QUERY,
        // The token of a review or rating link is part of the path.
        requestHook: (span, request) => {
          const path = "url" in request && typeof request.url === "string" ? request.url.split("?", 1)[0] : undefined;
          if (path && safePath(path) !== path) span.setAttribute("url.path", safePath(path));
        },
      }),
      // The route's name comes from express; a span per middleware would only be noise.
      new ExpressInstrumentation({ ignoreLayersType: [ExpressLayerType.MIDDLEWARE, ExpressLayerType.ROUTER] }),
      new PgInstrumentation({ requireParentSpan: true, enhancedDatabaseReporting: false }),
      new UndiciInstrumentation({ requireParentforSpans: true }),
      new IORedisInstrumentation({ requireParentSpan: true, dbStatementSerializer: (command) => command }),
      new PinoInstrumentation({ disableLogSending: true }),
    ],
  });
}
