import { Global, Module } from "@nestjs/common";
import { AnnouncementsService } from "./application/announcements.service";
import { AttendanceReminderService } from "./application/attendance-reminder.service";
import { NotificationCenterService } from "./application/notification-center.service";
import { PushNotificationService } from "./application/push-notification.service";
import { WhatsAppService } from "./application/whatsapp.service";
import { AdminAnnouncementsController } from "./presentation/admin-announcements.controller";
import { NotificationsController } from "./presentation/notifications.controller";

/**
 * WhatsApp delivery (provider adapter chosen by WHATSAPP_PROVIDER, "log" for
 * development) plus in-app notifications. Every message is saved in
 * whatsapp_logs; failed ones are retried up to 3 times by a scheduled job.
 * Push (FCM): NotificationCenterService writes the history row and pushes to every
 * device of the user; device tokens live in leads.device_tokens.
 */
@Global()
@Module({
  controllers: [NotificationsController, AdminAnnouncementsController],
  providers: [WhatsAppService, PushNotificationService, NotificationCenterService, AnnouncementsService, AttendanceReminderService],
  exports: [WhatsAppService, PushNotificationService, NotificationCenterService, AnnouncementsService],
})
export class NotificationsModule {}
