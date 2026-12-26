import { Injectable, Logger, type OnModuleDestroy, type OnModuleInit } from "@nestjs/common";
import { SchedulerRegistry } from "@nestjs/schedule";
import { CronJob } from "cron";
import { JobsService } from "../../../common/jobs/jobs.service";
import { SqlService } from "../../../database/sql/sql.service";
import { WhatsAppService } from "./whatsapp.service";

const JOB = "attendance-reminder";
export const DEFAULT_ATTENDANCE_REMINDER_CRON = "30 9 * * 1-6";

/**
 * Reminds staff who have not checked in today (IST). Runs on ATTENDANCE_REMINDER_CRON
 * (default 09:30 Mon-Sat, Asia/Kolkata); skips company holidays, customers and
 * distributors, people without a registered device, and anyone already reminded today
 * (so a second instance or a restart never sends it twice).
 */
@Injectable()
export class AttendanceReminderService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(AttendanceReminderService.name);
  private running = false;

  constructor(
    private readonly sql: SqlService,
    private readonly notifications: WhatsAppService,
    private readonly scheduler: SchedulerRegistry,
    private readonly jobs: JobsService,
  ) {}

  onModuleInit(): void {
    if (process.env.ATTENDANCE_REMINDER_ENABLED === "false" || process.env.NODE_ENV === "test") return;
    const expression = process.env.ATTENDANCE_REMINDER_CRON?.trim() || DEFAULT_ATTENDANCE_REMINDER_CRON;
    try {
      const job = CronJob.from({ cronTime: expression, onTick: () => void this.run(), timeZone: "Asia/Kolkata", start: true });
      this.scheduler.addCronJob(JOB, job as never);
      this.logger.log(`Attendance reminder scheduled (${expression}, Asia/Kolkata).`);
    } catch (error) {
      this.logger.error(`Invalid ATTENDANCE_REMINDER_CRON "${expression}": ${(error as Error).message}`);
    }
  }

  onModuleDestroy(): void {
    if (this.scheduler.doesExist("cron", JOB)) this.scheduler.deleteCronJob(JOB);
  }

  /** Sends today's reminders; returns how many people were notified. */
  async run(): Promise<number> {
    if (this.running) return 0;
    this.running = true;
    try {
      return (await this.jobs.onOneServer(JOB, 600, () => this.remind())) ?? 0;
    } catch (error) {
      this.logger.error(`attendance reminder failed: ${(error as Error).message}`);
      return 0;
    } finally {
      this.running = false;
    }
  }

  private async remind(): Promise<number> {
    const due = await this.sql.all<{ id: string; companyId: string }>(
      `WITH today AS (SELECT to_char(now() AT TIME ZONE 'Asia/Kolkata', 'YYYY-MM-DD') AS d)
       SELECT u.id, u.company_id
         FROM leads.lead_users u
         JOIN leads.companies c ON c.id = u.company_id AND c.status = 'active'
         CROSS JOIN today
        WHERE coalesce(u.status, 'active') = 'active' AND coalesce(u.is_active, true)
          AND coalesce(u.role, '') NOT IN ('customer', 'distributor')
          AND EXISTS (SELECT 1 FROM leads.push_devices t WHERE t.user_id = u.id)
          AND NOT EXISTS (SELECT 1 FROM leads.lead_attendances a WHERE a.agent_id = u.id AND a.date = today.d)
          AND NOT EXISTS (SELECT 1 FROM leads.holidays h WHERE h.company_id = u.company_id AND h.holiday_date = today.d AND NOT h.is_optional)
          AND NOT EXISTS (SELECT 1 FROM leads.notifications n WHERE n.user_id = u.id AND n.event = 'attendance_reminder'
                            AND n.created_at >= (today.d::date::timestamp AT TIME ZONE 'Asia/Kolkata'))`,
    );
    const byCompany = new Map<string, string[]>();
    for (const r of due) byCompany.set(r.companyId, [...(byCompany.get(r.companyId) ?? []), r.id]);
    let sent = 0;
    for (const [companyId, userIds] of byCompany) {
      sent += await this.notifications.notifyUsers(userIds, {
        companyId,
        event: "attendance_reminder",
        title: "Attendance reminder",
        body: "You haven't checked in today. Please mark your attendance.",
        entity: "attendance",
      });
    }
    if (sent) this.logger.log(`Attendance reminder sent to ${sent} user(s).`);
    return sent;
  }
}
