import { Module } from "@nestjs/common";
import { DistributorsModule } from "../distributors/distributors.module";
import { PaymentsModule } from "../payments/payments.module";
import { LogisticsModule } from "../logistics/logistics.module";
import { PurchasesService } from "./application/purchases.service";
import { PurchasesController } from "./presentation/purchases.controller";

@Module({ imports: [DistributorsModule, PaymentsModule, LogisticsModule], controllers: [PurchasesController], providers: [PurchasesService], exports: [PurchasesService] })
export class PurchasesModule {}
