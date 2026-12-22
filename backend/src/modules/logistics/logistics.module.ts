import { Module } from "@nestjs/common";
import { LogisticsService } from "./application/logistics.service";
import { LogisticsController } from "./presentation/logistics.controller";

/** Logistics: dispatch, delivery, rejection, transfer and cancellation of approved orders. Routes: /api/v1/logistics/*. */
@Module({ controllers: [LogisticsController], providers: [LogisticsService], exports: [LogisticsService] })
export class LogisticsModule {}
