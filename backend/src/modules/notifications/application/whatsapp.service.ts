import { Injectable, Logger } from "@nestjs/common";
import { Cron, CronExpression } from "@nestjs/schedule";
import { JobsService } from "../../../common/jobs/jobs.service";
import { CircuitBreaker, CircuitOpenError } from "../../../common/resilience/circuit-breaker";
import { SqlService } from "../../../database/sql/sql.service";
import { createProvider, whatsappEnv } from "../infrastructure/whatsapp-providers";
import { IN_APP_EVENTS, type InAppEvent, type SendResult, type WhatsAppEvent, type WhatsAppProvider } from "../domain/whatsapp.types";
import { PushService } from "./push.service";

export interface NotifyInput {
  companyId: string;
  /** A WhatsApp event, or an in-app-only one (never sent by WhatsApp). */
  event: WhatsAppEvent | InAppEvent;
  /** 10-digit mobile (the country code is added). Omit to send in-app only. */
  mobile?: string | null;
  /** Also creates an in-app notification for this user, pushed to their phones when push is set up. */
  userId?: string | null;
  title?: string;
  body?: string;
  /** Template variables, in order. Stored in whatsapp_logs and reused by retries. */
  params?: string[];
  /** A one-time code: sent at once, but never stored and never retried. */
  otp?: string;
  /** Send now and return the real outcome, for a caller who has to tell the person whether it arrived. */
  wait?: boolean;
  entity?: string;
  entityId?: string;
}

export const MAX_WHATSAPP_RETRIES = 3;
/** Job: sends the message that is waiting in whatsapp_logs. */
const SEND_JOB = "whatsapp.send";

/** Digits of an Indian mobile, or null when it is not a valid 10-digit number. */
export const tenDigits = (value: string | null | undefined): string | null => {
  const digits = String(value ?? "").replace(/\D/g, "");
  const ten = digits.length > 10 ? digits.slice(-10) : digits;
  return /^[6-9]\d{9}$/.test(ten) ? ten : null;
};

@Injectable()
export class WhatsAppService {
  private readonly logger = new Logger(WhatsAppService.name);
  private readonly env = whatsappEnv();
  private readonly provider: WhatsAppProvider = createProvider(this.env);
  private readonly country = process.env.WHATSAPP_COUNTRY_CODE ?? "91";
  private readonly language = process.env.WHATSAPP_LANGUAGE ?? "en";
  private readonly circuit = new CircuitBreaker(`WhatsApp (${this.provider.name})`);
  private retrying = false;

  constructor(
    private readonly sql: SqlService,
    private readonly push: PushService,
    private readonly jobs: JobsService,
  ) {
    jobs.handle(SEND_JOB, ({ logId }: { logId: string }) => this.sendQueued(logId));
    if (this.env.provider !== "log" && !this.env.apiKey) this.logger.error(`WHATSAPP_PROVIDER=${this.env.provider} but WHATSAPP_API_KEY is empty: every message will fail.`);
  }

  get providerName(): string {
    return this.provider.name;
  }

  /** Whether messages reach people. The "log" provider sends nothing; it counts only where a developer reads the codes from the log. */
  get delivers(): boolean {
    return this.provider.name !== "log" || (process.env.WHATSAPP_LOG_OTP === "true" && process.env.NODE_ENV !== "production");
  }

  private templateFor(event: string): string {
    return process.env[`WHATSAPP_TEMPLATE_${event.toUpperCase()}`] || event;
  }

  /**
   * Creates the in-app notification (and push) for userId and records the message in whatsapp_logs. The
   * sending itself is a job, so the person who saved something does not wait for WhatsApp ("queued");
   * one-time codes and `wait` are sent before this returns. Never throws: a failed message must not fail
   * the business action that triggered it (the retry job picks failures up).
   */
  async notify(input: NotifyInput): Promise<{ status: "sent" | "queued" | "failed" | "skipped"; logId?: string }> {
    try {
      if (input.userId) await this.inApp([input.userId], input);
      const mobile = tenDigits(input.mobile);
      if (!mobile || (IN_APP_EVENTS as readonly string[]).includes(input.event)) return { status: "skipped" };
      const template = this.templateFor(input.event);
      const later = !input.otp && !input.wait;
      // next_retry_at: if the job gets lost, the retry job finds the message after a quarter of an hour.
      const row = await this.sql.one<{ id: string }>(
        `INSERT INTO leads.whatsapp_logs (company_id, event, recipient, template, payload, status, entity, entity_id, next_retry_at)
         VALUES ($1, $2, $3, $4, $5::jsonb, 'queued', $6, $7, CASE WHEN $8 THEN now() + interval '15 minutes' END) RETURNING id`,
        [input.companyId, input.event, `${this.country}${mobile}`, template, JSON.stringify({ params: input.params ?? [], hasOtp: Boolean(input.otp), retryable: !input.otp }), input.entity ?? null, input.entityId ?? null, later],
      );
      const logId = row!.id;
      if (later) {
        await this.jobs.add(SEND_JOB, { logId });
        return { status: "queued", logId };
      }
      const sent = await this.dispatch(logId, `${this.country}${mobile}`, template, input.params ?? [], input.otp, 0);
      return { status: sent ? "sent" : "failed", logId };
    } catch (error) {
      this.logger.error(`notify(${input.event}) failed: ${(error as Error).message}`);
      return { status: "failed" };
    }
  }

  /**
   * The same in-app notification (and push) for many people, with one statement however many they are.
   * Never throws. Returns how many were notified.
   */
  async notifyUsers(userIds: string[], input: Omit<NotifyInput, "userId" | "mobile" | "otp" | "params" | "wait">): Promise<number> {
    const ids = [...new Set(userIds.filter(Boolean))];
    if (!ids.length) return 0;
    try {
      return await this.inApp(ids, input);
    } catch (error) {
      this.logger.error(`notifyUsers(${input.event}) failed: ${(error as Error).message}`);
      return 0;
    }
  }

  private async inApp(userIds: string[], input: Omit<NotifyInput, "userId">): Promise<number> {
    const title = input.title ?? input.event.replace(/_/g, " ");
    const body = input.body ?? "";
    const notes = await this.sql.all<{ id: string; userId: string }>(
      `INSERT INTO leads.notifications (company_id, user_id, event, title, body, data, channel, sent_at)
       SELECT $1, u.id, $3, $4, $5, $6::jsonb, 'in_app', now()
         FROM (SELECT id FROM leads.lead_users UNION SELECT id FROM leads.admin_users) u WHERE u.id = ANY($2::text[]) RETURNING id, user_id`,
      [input.companyId, userIds, input.event, title, body, JSON.stringify({ entity: input.entity ?? null, entityId: input.entityId ?? null })],
    );
    await this.push.sendToUsers(
      notes.map((n) => ({ userId: n.userId, notificationId: n.id })),
      { title, body, data: { event: input.event, entity: input.entity ?? "", entityId: input.entityId ?? "" } },
    );
    return notes.length;
  }

  private async sendQueued(logId: string): Promise<void> {
    const m = await this.sql.one<{ recipient: string; template: string; payload: { params?: string[] } | null; status: string }>(`SELECT recipient, template, payload, status FROM leads.whatsapp_logs WHERE id = $1`, [logId]);
    // Not "queued": it went out just before the server that had this job stopped.
    if (m?.status === "queued") await this.dispatch(logId, m.recipient, m.template, m.payload?.params ?? [], undefined, 0);
  }

  private async dispatch(logId: string, to: string, template: string, params: string[], otp: string | undefined, retries: number): Promise<boolean> {
    let result: SendResult;
    let notTried = false;
    try {
      result = await this.circuit.run(
        () => this.provider.send({ to, template, language: this.language, params, otp }),
        (r) => Boolean(r.unavailable),
      );
    } catch (error) {
      notTried = error instanceof CircuitOpenError;
      result = { ok: false, error: (error as Error).message };
    }
    if (result.ok) {
      await this.sql.exec(`UPDATE leads.whatsapp_logs SET status = 'sent', provider_msg_id = $2, retries = $3::double precision, error = NULL, next_retry_at = NULL, sent_at = now() WHERE id = $1`, [logId, result.providerMsgId ?? null, retries]);
      return true;
    }
    // While WhatsApp is down nothing is tried, so that does not use up one of the message's retries.
    const tries = notTried ? Math.max(0, retries - 1) : retries;
    const exhausted = tries >= MAX_WHATSAPP_RETRIES || Boolean(otp);
    await this.sql.exec(
      `UPDATE leads.whatsapp_logs SET status = 'failed', error = $2, retries = $3::double precision, next_retry_at = ${exhausted ? "NULL" : "now() + ($3::double precision + 1) * interval '2 minutes'"} WHERE id = $1`,
      [logId, result.error ?? "send failed", tries],
    );
    return false;
  }

  /**
   * Tells a company's Super Admins (console accounts) and admin-role users, in-app and by push, never
   * by WhatsApp. Never throws.
   */
  async notifyAdmins(companyId: string, input: Pick<NotifyInput, "title" | "body" | "entity" | "entityId"> & { event?: InAppEvent; except?: string }): Promise<void> {
    try {
      const admins = await this.sql.all<{ id: string }>(
        `SELECT id FROM leads.admin_users
          WHERE role = 'super_admin' AND status = 'active' AND (company_id = $1 OR $1 = ANY(coalesce(extra_company_ids, '{}')))
         UNION
         SELECT u.id FROM leads.lead_users u JOIN leads.roles r ON r.id = u.role_id
          WHERE u.company_id = $1 AND r.code = 'admin' AND u.status = 'active' AND coalesce(u.is_active, true)`,
        [companyId],
      );
      const { except, event = "admin_alert", ...message } = input;
      await this.notifyUsers(admins.map((a) => a.id).filter((id) => id !== except), { ...message, companyId, event });
    } catch (error) {
      this.logger.warn(`notifyAdmins failed: ${(error as Error).message}`);
    }
  }

  /** The company's support managers, who assign engineers. Never throws. */
  async notifySupportManagers(companyId: string, input: Omit<NotifyInput, "companyId" | "userId" | "mobile" | "otp" | "params" | "wait"> & { except?: string }): Promise<void> {
    try {
      const managers = await this.sql.all<{ id: string }>(
        `SELECT u.id FROM leads.lead_users u JOIN leads.roles r ON r.id = u.role_id WHERE u.company_id = $1 AND u.is_active AND r.code = 'support_manager'`,
        [companyId],
      );
      const { except, ...message } = input;
      await this.notifyUsers(managers.map((m) => m.id).filter((id) => id !== except), { ...message, companyId });
    } catch (error) {
      this.logger.warn(`notifySupportManagers failed: ${(error as Error).message}`);
    }
  }

  /** Retries failed messages (at most 3 times each, spaced out, within a day). One-time codes are never retried. */
  @Cron(CronExpression.EVERY_MINUTE)
  async retryFailed(): Promise<number> {
    if (this.retrying || process.env.WHATSAPP_RETRY_ENABLED === "false") return 0;
    this.retrying = true;
    try {
      const due = await this.sql.all<{ id: string; recipient: string; template: string; payload: { params?: string[]; retryable?: boolean }; retries: number }>(
        `SELECT id, recipient, template, payload, retries FROM leads.whatsapp_logs
          WHERE status IN ('failed', 'queued') AND retries < $1 AND next_retry_at IS NOT NULL AND next_retry_at <= now() AND created_at > now() - interval '1 day' AND coalesce((payload->>'retryable')::boolean, true)
          ORDER BY next_retry_at LIMIT 25`,
        [MAX_WHATSAPP_RETRIES],
      );
      let sent = 0;
      for (const message of due) {
        const claimed = await this.sql.exec(`UPDATE leads.whatsapp_logs SET next_retry_at = NULL WHERE id = $1 AND next_retry_at IS NOT NULL`, [message.id]);
        if (!claimed) continue;
        if (await this.dispatch(message.id, message.recipient, message.template, message.payload?.params ?? [], undefined, message.retries + 1)) sent++;
      }
      return sent;
    } catch (error) {
      this.logger.error(`retry job failed: ${(error as Error).message}`);
      return 0;
    } finally {
      this.retrying = false;
    }
  }
}
