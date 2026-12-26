import {
  CallHandler,
  ExecutionContext,
  Injectable,
  NestInterceptor,
} from "@nestjs/common";
import type { Request, Response } from "express";
import type { Observable } from "rxjs";
import { requestIdFrom } from "../logging/request-id";

@Injectable()
export class RequestIdInterceptor implements NestInterceptor {
  intercept(context: ExecutionContext, next: CallHandler): Observable<unknown> {
    const request = context
      .switchToHttp()
      .getRequest<Request & { id?: string }>();
    const response = context.switchToHttp().getResponse<Response>();
    // requestIdMiddleware has set it already, unless the app was started without it.
    request.id ??= requestIdFrom(request.headers["x-request-id"]);
    response.setHeader("x-request-id", request.id);
    return next.handle();
  }
}
