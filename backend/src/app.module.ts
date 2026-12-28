import { Module } from "@nestjs/common";
import { ConfigModule, ConfigService } from "@nestjs/config";
import { APP_GUARD } from "@nestjs/core";
import { LoggerModule } from "nestjs-pino";
import { ThrottlerGuard, ThrottlerModule } from "@nestjs/throttler";
import { ScheduleModule } from "@nestjs/schedule";
import { environment, validateEnvironment } from "./config/environment";
import { CommonModule } from "./common/common.module";
import { InfrastructureModule } from "./common/infrastructure.module";
import { loggerOptions } from "./common/logging/logger.options";
import { RolesGuard } from "./common/guards/roles.guard";
import { JwtAuthGuard } from "./modules/auth/guards/jwt-auth.guard";
import { SuperAdminModule } from "./modules/super-admin/super-admin.module";
// The platform owner (higher authority): companies and their Super Admins. Routes: /api/platform/*.
import { PlatformModule } from "./modules/platform/platform.module";
// The lead system: field agents, leads, regions, attendance, GPS tracking and
// supervisor tools. Routes: /api/lead-collection/*.
import { LeadCollectionModule } from "./modules/lead-collection/lead-collection.module";
// Eco Sor Business Operations Platform. Routes: /api/v1/*.
import { SqlModule } from "./database/sql/sql.module";
import { AuditModule } from "./modules/audit/audit.module";
import { RbacModule } from "./modules/rbac/rbac.module";
import { NotificationsModule } from "./modules/notifications/notifications.module";
import { UploadsModule } from "./modules/uploads/uploads.module";
import { UsersEmployeesModule } from "./modules/users-employees/users-employees.module";
import { ProductsModule } from "./modules/products/products.module";
import { DistributorsModule } from "./modules/distributors/distributors.module";
import { SalesModule } from "./modules/sales/sales.module";
import { PaymentsModule } from "./modules/payments/payments.module";
import { PurchasesModule } from "./modules/purchases/purchases.module";
import { LogisticsModule } from "./modules/logistics/logistics.module";
import { CustomersComplaintsModule } from "./modules/customers-complaints/customers-complaints.module";
import { ServiceModule } from "./modules/service/service.module";
import { HrModule } from "./modules/hr/hr.module";
import { DashboardReportsModule } from "./modules/dashboard-reports/dashboard-reports.module";
import { DialerModule } from "./modules/dialer/dialer.module";
import { PharmaModule } from "../../pharma/api/pharma.module";
import { hybridRateLimitTracker, ipRateLimitTracker } from "./common/throttling/rate-limit-trackers";
import { RateLimitStorage } from "./common/throttling/rate-limit.storage";

@Module({
  imports: [
    ConfigModule.forRoot({
      isGlobal: true,
      load: [environment],
      validate: validateEnvironment,
    }),
    ...(process.env.NODE_ENV === "production"
      ? [
          LoggerModule.forRootAsync({
            inject: [ConfigService],
            useFactory: (config: ConfigService) => loggerOptions(config.get<string>("logLevel") ?? "info"),
          }),
        ]
      : []),
    ThrottlerModule.forRootAsync({
      inject: [ConfigService, RateLimitStorage],
      useFactory: (config: ConfigService, storage: RateLimitStorage) => ({
        storage,
        throttlers: [
          {
            name: "default",
            ttl: config.get<number>("throttleTtlMs") ?? 60_000,
            limit: config.get<number>("throttleLimit") ?? 120,
            getTracker: hybridRateLimitTracker,
          },
          {
            name: "ipAbuse",
            ttl: config.get<number>("throttleIpAbuseTtlMs") ?? 60_000,
            limit: config.get<number>("throttleIpAbuseLimit") ?? 30_000,
            getTracker: ipRateLimitTracker,
          },
        ],
      }),
    }),
    ScheduleModule.forRoot(),
    InfrastructureModule,
    CommonModule,
    SuperAdminModule,
    PlatformModule,
    LeadCollectionModule,
    SqlModule,
    AuditModule,
    RbacModule,
    NotificationsModule,
    UploadsModule,
    UsersEmployeesModule,
    ProductsModule,
    DistributorsModule,
    SalesModule,
    PaymentsModule,
    PurchasesModule,
    LogisticsModule,
    CustomersComplaintsModule,
    ServiceModule,
    HrModule,
    DashboardReportsModule,
    DialerModule,
    PharmaModule,
  ],
  providers: [
    { provide: APP_GUARD, useClass: JwtAuthGuard },
    { provide: APP_GUARD, useClass: RolesGuard },
    { provide: APP_GUARD, useClass: ThrottlerGuard },
  ],
})
export class AppModule {}
