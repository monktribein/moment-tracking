import { Global, Module } from "@nestjs/common";
import { AnnouncementsService } from "./application/announcements.service";
import { AttendanceReminderService } from "./application/attendance-reminder.service";
import { PushService } from "./application/push.service";
import { WhatsAppService } from "./application/whatsapp.service";
import { AdminAnnouncementsController } from "./presentation/admin-announcements.controller";
import { NotificationsController } from "./presentation/notifications.controller";

/**
 * WhatsApp delivery (provider adapter chosen by WHATSAPP_PROVIDER, "log" for
 * development) plus in-app notifications, which are also pushed to the person's phones when
 * Firebase is set up (PushService). Every WhatsApp message is saved in whatsapp_logs; failed ones
 * are retried up to 3 times by a scheduled job. Announcements and the daily attendance reminder
 * use the same path (WhatsAppService.notify -> in-app row -> PushService).
 */
@Global()
@Module({
  controllers: [NotificationsController, AdminAnnouncementsController],
  providers: [WhatsAppService, PushService, AnnouncementsService, AttendanceReminderService],
  exports: [WhatsAppService, PushService, AnnouncementsService],
})
export class NotificationsModule {}
