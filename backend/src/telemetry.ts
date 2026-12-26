import { existsSync, readFileSync } from "node:fs";
import { parseEnv } from "node:util";
import { startTracing } from "./common/logging/tracing";

// The rest of .env is read by the ConfigModule, which is too late for tracing.
if (existsSync(".env"))
  for (const [name, value] of Object.entries(parseEnv(readFileSync(".env", "utf8")))) if (name.startsWith("OTEL_")) process.env[name] ??= value;

/**
 * main.ts imports this file before anything else: a library can only be traced if it is loaded after
 * tracing has started. Does nothing until OTEL_EXPORTER_OTLP_ENDPOINT is set.
 */
export const tracing = startTracing();
