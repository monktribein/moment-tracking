import { Module } from "@nestjs/common";
import { DistributorsModule } from "../distributors/distributors.module";
import { PaymentsModule } from "../payments/payments.module";
import { LogisticsModule } from "../logistics/logistics.module";
import { InvoicesService } from "./application/invoices.service";
import { PurchasesService } from "./application/purchases.service";
import { InvoicesController } from "./presentation/invoices.controller";
import { PurchasesController } from "./presentation/purchases.controller";

@Module({ imports: [DistributorsModule, PaymentsModule, LogisticsModule], controllers: [PurchasesController, InvoicesController], providers: [PurchasesService, InvoicesService], exports: [PurchasesService] })
export class PurchasesModule {}
