import { Module } from "@nestjs/common";
import { DistributorsModule } from "../distributors/distributors.module";
import { UsersEmployeesModule } from "../users-employees/users-employees.module";
import { SalesLeadsService } from "./application/sales-leads.service";
import { SalesService } from "./application/sales.service";
import { SalesTargetsService } from "./application/sales-targets.service";
import { SalesLeadsController } from "./presentation/sales-leads.controller";
import { SalesController } from "./presentation/sales.controller";
import { SalesTargetsController } from "./presentation/sales-targets.controller";

@Module({
  imports: [DistributorsModule, UsersEmployeesModule],
  controllers: [SalesController, SalesLeadsController, SalesTargetsController],
  providers: [SalesService, SalesLeadsService, SalesTargetsService],
  exports: [SalesService, SalesLeadsService, SalesTargetsService],
})
export class SalesModule {}
