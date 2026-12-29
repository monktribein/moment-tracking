import { Injectable, Logger, type OnModuleDestroy, type OnModuleInit } from "@nestjs/common";
import { SchedulerRegistry } from "@nestjs/schedule";
import { CronJob } from "cron";
import { todayIst } from "../../../common/eco/http";
import { JobsService } from "../../../common/jobs/jobs.service";
import { SqlService } from "../../../database/sql/sql.service";
import { WhatsAppService } from "../../notifications/application/whatsapp.service";
import { enabledModules } from "../../platform/domain/company-modules";

const JOB = "followup-reminder";
export const DEFAULT_FOLLOWUP_REMINDER_CRON = "0 9-18 * * *";
/** Names written out in one reminder; the rest are counted. */
const NAMED = 3;

/**
 * Tells sales staff which follow-ups are due today: one notification a day for each person, with all
 * of them. Runs every hour from 09:00 to 18:00 (FOLLOWUP_REMINDER_CRON, Asia/Kolkata), so a server that
 * was asleep at nine still sends it later; whoever already got today's reminder is left out.
 */
@Injectable()
export class FollowupReminderService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(FollowupReminderService.name);
  private running = false;

  constructor(
    private readonly sql: SqlService,
    private readonly notifications: WhatsAppService,
    private readonly scheduler: SchedulerRegistry,
    private readonly jobs: JobsService,
  ) {}

  onModuleInit(): void {
    if (process.env.FOLLOWUP_REMINDER_ENABLED === "false" || process.env.NODE_ENV === "test") return;
    const expression = process.env.FOLLOWUP_REMINDER_CRON?.trim() || DEFAULT_FOLLOWUP_REMINDER_CRON;
    try {
      const job = CronJob.from({ cronTime: expression, onTick: () => void this.run(), timeZone: "Asia/Kolkata", start: true });
      this.scheduler.addCronJob(JOB, job as never);
      this.logger.log(`Follow-up reminders scheduled (${expression}, Asia/Kolkata).`);
    } catch (error) {
      this.logger.error(`Invalid FOLLOWUP_REMINDER_CRON "${expression}": ${(error as Error).message}`);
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
      this.logger.error(`follow-up reminder failed: ${(error as Error).message}`);
      return 0;
    } finally {
      this.running = false;
    }
  }

  private async remind(): Promise<number> {
    const due = await this.sql.all<{ userId: string; companyId: string; ids: string[]; names: string[]; disabledModules: string[] | null; industry: string | null }>(
      `SELECT e.user_id, f.company_id, co.disabled_modules, co.industry,
              array_agg(f.id ORDER BY f.created_at, f.id) AS ids, array_agg(d.firm_name ORDER BY f.created_at, f.id) AS names
         FROM leads.followups f
         JOIN leads.employees e ON e.id = f.employee_id AND e.is_active
         JOIN leads.lead_users u ON u.id = e.user_id AND coalesce(u.status, 'active') = 'active' AND coalesce(u.is_active, true)
         JOIN leads.companies co ON co.id = f.company_id AND co.status = 'active'
         JOIN leads.distributors d ON d.id = f.distributor_id
        WHERE f.status = 'pending' AND f.due_date = $1
          AND NOT EXISTS (SELECT 1 FROM leads.notifications n WHERE n.user_id = e.user_id AND n.event = 'followup_due'
                            AND n.created_at >= ($1::date::timestamp AT TIME ZONE 'Asia/Kolkata'))
        GROUP BY e.user_id, f.company_id, co.disabled_modules, co.industry`,
      [todayIst()],
    );
    let sent = 0;
    for (const p of due) {
      if (!enabledModules(p.disabledModules, p.industry).includes("sales")) continue;
      const names = [...new Set(p.names)];
      const more = names.length - NAMED;
      sent += await this.notifications.notifyUsers([p.userId], {
        companyId: p.companyId,
        event: "followup_due",
        title: p.ids.length === 1 ? "Follow-up due today" : `${p.ids.length} follow-ups due today`,
        body: names.slice(0, NAMED).join(", ") + (more > 0 ? ` and ${more} more` : ""),
        entity: "followup",
        entityId: p.ids.length === 1 ? p.ids[0] : undefined,
      });
    }
    if (sent) this.logger.log(`Follow-up reminder sent to ${sent} person(s).`);
    return sent;
  }
}
