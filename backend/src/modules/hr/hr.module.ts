import { Module } from "@nestjs/common";
import { LeadCollectionModule } from "../lead-collection/lead-collection.module";
import { AttendanceService } from "./application/attendance.service";
import { ExpensesLeavesService } from "./application/expenses-leaves.service";
import { PayrollService } from "./application/payroll.service";
import { RouteTrackingService } from "./application/route-tracking.service";
import { AttendanceController, ExpensesController, HolidaysController, LeavesController, PayrollController, SettingsController } from "./presentation/hr.controller";

/** HR: attendance (the existing table) with route recording on duty, corrections, expenses, leave, holidays, payroll and payroll settings. */
@Module({
  // LeadCollectionModule supplies LeadTrackingService: the field-agent app's route rules and points table.
  imports: [LeadCollectionModule],
  controllers: [AttendanceController, HolidaysController, ExpensesController, LeavesController, PayrollController, SettingsController],
  providers: [AttendanceService, ExpensesLeavesService, PayrollService, RouteTrackingService],
  exports: [PayrollService],
})
export class HrModule {}
