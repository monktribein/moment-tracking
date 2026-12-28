import { Injectable, Logger, type OnModuleDestroy, type OnModuleInit } from "@nestjs/common";
import { SchedulerRegistry } from "@nestjs/schedule";
import { CronJob } from "cron";
import { todayIst } from "../../../common/eco/http";
import { SqlService } from "../../../database/sql/sql.service";
import { WhatsAppService } from "../../notifications/application/whatsapp.service";
import { enabledModules } from "../../platform/domain/company-modules";
import { daysBetween, EXPIRED_STAGE, reminderHorizon, reminderStage } from "../domain/warranty";

const JOB = "warranty-reminder";
export const DEFAULT_WARRANTY_REMINDER_CRON = "0 10 * * *";

/**
 * Tells the customer and the dealer or distributor who sold the product how many warranty days are
 * left (30, 15, 7 and 1), and when it has ended. Runs daily on WARRANTY_REMINDER_CRON (default 10:00,
 * Asia/Kolkata). The stage sent is kept on the product, so nothing is sent twice.
 */
@Injectable()
export class WarrantyReminderService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(WarrantyReminderService.name);
  private running = false;

  constructor(
    private readonly sql: SqlService,
    private readonly notifications: WhatsAppService,
    private readonly scheduler: SchedulerRegistry,
  ) {}

  onModuleInit(): void {
    if (process.env.WARRANTY_REMINDER_ENABLED === "false" || process.env.NODE_ENV === "test") return;
    const expression = process.env.WARRANTY_REMINDER_CRON?.trim() || DEFAULT_WARRANTY_REMINDER_CRON;
    try {
      const job = CronJob.from({ cronTime: expression, onTick: () => void this.run(), timeZone: "Asia/Kolkata", start: true });
      this.scheduler.addCronJob(JOB, job as never);
      this.logger.log(`Warranty reminders scheduled (${expression}, Asia/Kolkata).`);
    } catch (error) {
      this.logger.error(`Invalid WARRANTY_REMINDER_CRON "${expression}": ${(error as Error).message}`);
    }
  }

  onModuleDestroy(): void {
    if (this.scheduler.doesExist("cron", JOB)) this.scheduler.deleteCronJob(JOB);
  }

  /** Sends what is due on `today`; returns how many products were reminded about. */
  async run(today: string = todayIst()): Promise<number> {
    if (this.running) return 0;
    this.running = true;
    try {
      const due = await this.sql.all<{
        id: string; companyId: string; model: string; serialNo: string; warrantyEndDate: string; warrantyReminderStage: number | null;
        customerName: string; customerUserId: string | null; partnerUserId: string | null; disabledModules: string[] | null; industry: string | null;
      }>(
        `SELECT p.id, p.company_id, p.model, p.serial_no, p.warranty_end_date, p.warranty_reminder_stage,
                c.name AS customer_name, c.user_id AS customer_user_id, d.user_id AS partner_user_id, co.disabled_modules, co.industry
           FROM leads.customer_products p
           JOIN leads.customers c ON c.id = p.customer_id
           JOIN leads.companies co ON co.id = p.company_id AND co.status = 'active'
           LEFT JOIN leads.distributors d ON d.id = p.distributor_id AND d.is_active
          WHERE p.warranty_status = 'eligible' AND p.warranty_end_date <= $1
            AND coalesce(p.warranty_reminder_stage, 999) > ${EXPIRED_STAGE}`,
        [reminderHorizon(today)],
      );
      let reminded = 0;
      for (const p of due) {
        if (!enabledModules(p.disabledModules, p.industry).includes("service")) continue;
        const left = daysBetween(today, p.warrantyEndDate);
        const stage = reminderStage(left);
        if (stage === null || (p.warrantyReminderStage !== null && p.warrantyReminderStage <= stage)) continue;
        // Claimed first, so a second server or a restart never sends it again.
        const claimed = await this.sql.exec(`UPDATE leads.customer_products SET warranty_reminder_stage = $2 WHERE id = $1 AND coalesce(warranty_reminder_stage, 999) > $2`, [p.id, stage]);
        if (!claimed) continue;
        const ended = stage === EXPIRED_STAGE;
        const when = left === 0 ? "ends today" : `ends in ${left} day${left === 1 ? "" : "s"}`;
        const about = { companyId: p.companyId, event: ended ? ("warranty_expired" as const) : ("warranty_expiring" as const), entity: "customer_product", entityId: p.id };
        const product = `${p.model} (S/N ${p.serialNo})`;
        await this.notifications.notify({
          ...about,
          userId: p.customerUserId,
          title: ended ? "Your product is out of warranty" : `Warranty ${when}`,
          body: ended ? `${product}: the warranty ended on ${p.warrantyEndDate}.` : `${product}: covered until ${p.warrantyEndDate}.`,
        });
        await this.notifications.notify({
          ...about,
          userId: p.partnerUserId,
          title: ended ? "Customer product out of warranty" : `Customer warranty ${when}`,
          body: `${p.customerName} · ${product} · ${ended ? "ended on" : "covered until"} ${p.warrantyEndDate}.`,
        });
        reminded++;
      }
      if (reminded) this.logger.log(`Warranty reminders sent for ${reminded} product(s).`);
      return reminded;
    } catch (error) {
      this.logger.error(`warranty reminder failed: ${(error as Error).message}`);
      return 0;
    } finally {
      this.running = false;
    }
  }
}
