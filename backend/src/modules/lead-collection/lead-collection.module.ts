import { MiddlewareConsumer, Module, NestModule } from "@nestjs/common";
import { JwtModule } from "@nestjs/jwt";
import { json } from "express";
import { LeadAuthService } from "./application/lead-auth.service";
import { LeadUsersService } from "./application/lead-users.service";
import { LeadsService } from "./application/leads.service";
import { leadCollectionConfig } from "./config/lead-collection.config";
import { LeadDatabaseModule } from "./infrastructure/lead-database.module";
import { LeadAdminController } from "./presentation/lead-admin.controller";
import { LeadAgentController } from "./presentation/lead-agent.controller";
import { LeadAgentNotificationsController } from "./presentation/lead-agent-notifications.controller";
import { LeadAuthController } from "./presentation/lead-auth.controller";
import { LeadSupervisorController } from "./presentation/lead-supervisor.controller";
import { LeadUploadController } from "./presentation/lead-upload.controller";
import { LeadReviewPublicController } from "./presentation/lead-review-public.controller";
import { VisitReviewsController } from "./presentation/visit-reviews.controller";
import { LeadAttendanceAgentController } from "./presentation/lead-attendance-agent.controller";
import { LeadTrackingAgentController } from "./presentation/lead-tracking-agent.controller";
import { LeadAgentGuard } from "./presentation/guards/lead-agent.guard";
import { LeadSupervisorGuard } from "./presentation/guards/lead-supervisor.guard";
import { FieldTrackingGuard } from "./presentation/guards/field-tracking.guard";
import { LeadRateLimitIdentityMiddleware } from "./presentation/lead-rate-limit-identity.middleware";
import { UploadsModule } from "../uploads/uploads.module";
// The Super Admin module supplies the admin area scope (AdminScopeService).
import { SuperAdminModule } from "../super-admin/super-admin.module";
import { LeadAttendanceService } from "./application/lead-attendance.service";
import { LeadTrackingService } from "./application/lead-tracking.service";
import { LeadAutoCheckoutService } from "./application/lead-auto-checkout.service";
import { LeadOtpService } from "./application/lead-otp.service";
import { VisitReviewsService } from "./application/visit-reviews.service";

@Module({
  imports: [
    LeadDatabaseModule,
    SuperAdminModule,
    UploadsModule,
    JwtModule.registerAsync({
      useFactory: () => {
        const config = leadCollectionConfig();
        return {
          secret: config.jwtSecret,
          signOptions: {
            expiresIn: config.jwtExpiresIn as never,
            issuer: config.jwtIssuer,
            audience: config.jwtAudience,
          },
        };
      },
    }),
  ],
  controllers: [
    LeadAuthController,
    LeadAgentController,
    LeadAgentNotificationsController,
    LeadAdminController,
    LeadSupervisorController,
    LeadUploadController,
    LeadReviewPublicController,
    VisitReviewsController,
    LeadAttendanceAgentController,
    LeadTrackingAgentController,
  ],
  providers: [
    LeadAuthService,
    LeadUsersService,
    LeadsService,
    LeadOtpService,
    VisitReviewsService,
    LeadAttendanceService,
    LeadTrackingService,
    LeadAutoCheckoutService,
    LeadAgentGuard,
    LeadSupervisorGuard,
    FieldTrackingGuard,
    LeadRateLimitIdentityMiddleware,
  ],
  // The Eco Sor employee app records routes with the same rules (HrModule).
  exports: [LeadTrackingService],
})
export class LeadCollectionModule implements NestModule {
  configure(consumer: MiddlewareConsumer): void {
    consumer
      .apply(LeadRateLimitIdentityMiddleware)
      .forRoutes(
        LeadAuthController,
        LeadAgentController,
        LeadSupervisorController,
        LeadUploadController,
      );

    consumer
      .apply(json({ limit: "12mb" }))
      .forRoutes(
        "lead-collection/agent/leads",
        "lead-collection/admin/leads",
        "lead-collection/supervisor/agents",
      );
  }
}
