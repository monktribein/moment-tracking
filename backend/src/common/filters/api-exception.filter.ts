import {
  ArgumentsHost,
  Catch,
  ExceptionFilter,
  HttpException,
  HttpStatus,
  Logger,
} from "@nestjs/common";
import type { Request, Response } from "express";
import { safeUrl } from "../logging/safe-url";

const databaseFailure = (
  exception: unknown,
): { status: number; message: string; code?: string } | null => {
  const error = exception as {
    name?: string;
    code?: number | string;
    message?: string;
    errors?: Record<string, { message?: string }>;
    path?: string;
    keyValue?: Record<string, unknown>;
  };
  if (error?.name === "ValidationError") {
    const first = Object.values(error.errors ?? {})[0]?.message;
    return {
      status: HttpStatus.BAD_REQUEST,
      message: first ?? "The submitted record is not valid",
    };
  }
  if (error?.name === "CastError")
    return {
      status: HttpStatus.BAD_REQUEST,
      message: `"${error.path ?? "value"}" is not in a valid format`,
    };
  if (error?.name === "VersionError")
    return {
      status: HttpStatus.CONFLICT,
      message: "This record changed while you were editing it. Reload and retry.",
    };
  // Postgres stopped the statement (PG_STATEMENT_TIMEOUT_MS). Nothing was saved.
  if (error?.code === "57014")
    return {
      status: HttpStatus.GATEWAY_TIMEOUT,
      message: "The server took too long to answer. Please try again.",
      code: "REQUEST_TIMEOUT",
    };
  // Values Postgres cannot read: a character it cannot store (NUL), a number too large, a date that does not exist.
  if (typeof error?.code === "string" && /^22(021|P05|003|P02|007|008)$/.test(error.code))
    return {
      status: HttpStatus.BAD_REQUEST,
      message: "One of the values cannot be used. Check the text, numbers and dates.",
    };
  if (error?.code === 11000) {
    const field = Object.keys(error.keyValue ?? {})[0];
    return {
      status: HttpStatus.CONFLICT,
      message: field
        ? `That ${field} is already in use`
        : "That record already exists",
    };
  }
  return null;
};

@Catch()
export class ApiExceptionFilter implements ExceptionFilter {
  private readonly logger = new Logger(ApiExceptionFilter.name);

  catch(exception: unknown, host: ArgumentsHost): void {
    const context = host.switchToHttp();
    const response = context.getResponse<Response>();
    const request = context.getRequest<Request & { id?: string }>();

    const database =
      exception instanceof HttpException ? null : databaseFailure(exception);
    // Express and its body parser throw their own errors, which carry a status (413: too large).
    const foreignStatus = [
      (exception as { status?: unknown } | null)?.status,
      (exception as { statusCode?: unknown } | null)?.statusCode,
    ].find(
      (value) =>
        typeof value === "number" && value >= 400 && value <= 599,
    ) as number | undefined;
    if (!(exception instanceof HttpException)) {
      const err = exception as { stack?: string; message?: string };
      const where = `${request.method} ${safeUrl(request.originalUrl)} (request ${request.id ?? "-"}): ${err?.message ?? String(exception)}`;
      // What the caller sent was refused: not a fault of the server.
      if ((database?.status ?? foreignStatus ?? 500) < 500) this.logger.warn(`Refused ${where}`);
      else this.logger.error(`Unhandled exception on ${where}`, err?.stack);
    }

    if (database) {
      response.status(database.status).json({
        success: false,
        message: database.message,
        ...(database.code ? { code: database.code } : {}),
        requestId: request.id,
        timestamp: new Date().toISOString(),
        path: request.originalUrl,
      });
      return;
    }
    const status =
      exception instanceof HttpException
        ? exception.getStatus()
        : (foreignStatus ?? HttpStatus.INTERNAL_SERVER_ERROR);
    const raw =
      exception instanceof HttpException
        ? exception.getResponse()
        : foreignStatus && exception instanceof Error
          ? { message: exception.message }
          : null;
    const payload =
      typeof raw === "object" && raw !== null
        ? (raw as Record<string, unknown>)
        : {};
    const rawMessage = payload.message;
    const message = Array.isArray(rawMessage)
      ? String(rawMessage[0] ?? "Validation failed")
      : String(
          rawMessage ??
            (typeof raw === "string" ? raw : "Internal server error"),
        );

    response.status(status).json({
      success: false,
      message,
      ...(Array.isArray(rawMessage) ? { errors: rawMessage } : {}),
      ...(payload.code ? { code: payload.code } : {}),
      requestId: request.id,
      timestamp: new Date().toISOString(),
      path: request.originalUrl,
    });
  }
}
