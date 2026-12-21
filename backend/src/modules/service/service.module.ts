import { Module } from "@nestjs/common";
import { CustomersComplaintsModule } from "../customers-complaints/customers-complaints.module";
import { ServiceService } from "./application/service.service";
import { ServiceController } from "./presentation/service.controller";

@Module({ imports: [CustomersComplaintsModule], controllers: [ServiceController], providers: [ServiceService] })
export class ServiceModule {}
