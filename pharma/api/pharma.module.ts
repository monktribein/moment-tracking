import { Module } from "@nestjs/common";
import { PharmaFieldService } from "./application/pharma-field.service";
import { PharmaMastersService } from "./application/pharma-masters.service";
import { PharmaScopeService } from "./application/pharma-scope.service";
import { PharmaController } from "./presentation/pharma.controller";

/**
 * Pharma edition (companies.industry = "pharma"), phase 1: Doctor, Chemist and Stockist CRM,
 * the product master, GPS visits, Daily Call Reports and Monthly Tour Plans. Attendance, route
 * tracking, expenses and leave come from the HR module, shared with the marketing edition.
 */
@Module({
  controllers: [PharmaController],
  providers: [PharmaScopeService, PharmaMastersService, PharmaFieldService],
})
export class PharmaModule {}
