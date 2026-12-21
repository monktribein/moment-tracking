import { Module } from "@nestjs/common";
import { UsersEmployeesModule } from "../users-employees/users-employees.module";
import { ComplaintClosureService } from "./application/complaint-closure.service";
import { CustomersService } from "./application/customers.service";
import { ComplaintsController, CustomerProductsController, CustomersController } from "./presentation/customers.controller";
import { ComplaintRatingsController } from "./presentation/complaint-ratings.controller";

@Module({ imports: [UsersEmployeesModule], controllers: [CustomersController, CustomerProductsController, ComplaintsController, ComplaintRatingsController], providers: [CustomersService, ComplaintClosureService], exports: [CustomersService, ComplaintClosureService] })
export class CustomersComplaintsModule {}
