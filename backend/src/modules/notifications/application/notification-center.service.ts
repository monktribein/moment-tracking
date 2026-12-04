import { Injectable, Logger } from "@nestjs/common";
import { SqlService } from "../../../database/sql/sql.service";
import type { PushOutcome } from "../domain/push.types";
import { PushNotificationService } from "./push-notification.service";

export interface NotifyUsersInput {
  companyId: string;
  /** lead_users ids. Ids that are not users of this company are skipped. */
  userIds: (string | null | undefined)[];
  event: string;
  title: string;
  body?: string;
  /** Extra data stored on the notification and sent in the push payload. */
  data?: Record<string, unknown>;
  entity?: string | null;
  entityId?: string | null;
  /** false: in-app history only, no push. Default true. */
  push?: boolean;
  /** Wait for FCM before returning (jobs, tests). Default false: requests never wait on FCM. */
  wait?: boolean;
}

export interface NotifyUsersResult {
  created: number;
  notificationIds: string[];
}

/**
 * The one way to notify users: writes the history row in leads.notifications for each
 * recipient (what the app's notification list shows), then sends the push to all of the
 * recipient's devices and records the outcome on the row (push_status, push_sent_count).
 * Never throws: a notification must never fail the business action that caused it.
 */
@Injectable()
export class NotificationCenterService {
  private readonly logger = new Logger(NotificationCenterService.name);

  constructor(
    private readonly sql: SqlService,
    private readonly push: PushNotificationService,
  ) {}

  async notifyUsers(input: NotifyUsersInput): Promise<NotifyUsersResult> {
    const userIds = [...new Set(input.userIds.filter((id): id is string => typeof id === "string" && id.length > 0))];
    if (!userIds.length || !input.companyId) return { created: 0, notificationIds: [] };
    const wantPush = input.push !== false;
    const data = { ...(input.data ?? {}), entity: input.entity ?? null, entityId: input.entityId ?? null };
    let rows: { id: string; userId: string }[];
    try {
      rows = await this.sql.all<{ id: string; userId: string }>(
        `INSERT INTO leads.notifications (company_id, user_id, event, title, body, data, channel, push_status, sent_at)
         SELECT $1, u.id, $2, $3, $4, $5::jsonb, $6, $7, now()
           FROM leads.lead_users u
          WHERE u.id = ANY($8::text[]) AND u.company_id = $1
         RETURNING id, user_id`,
        [input.companyId, input.event, input.title.slice(0, 200), (input.body ?? "").slice(0, 2000), JSON.stringify(data), wantPush ? "push" : "in_app", wantPush ? "pending" : null, userIds],
      );
    } catch (error) {
      this.logger.error(`notifyUsers(${input.event}) failed: ${(error as Error).message}`);
      return { created: 0, notificationIds: [] };
    }
    if (wantPush && rows.length) {
      const delivery = this.deliver(rows, input, data);
      if (input.wait) await delivery;
      else void delivery;
    }
    return { created: rows.length, notificationIds: rows.map((r) => r.id) };
  }

  private async deliver(rows: { id: string; userId: string }[], input: NotifyUsersInput, data: Record<string, unknown>): Promise<void> {
    try {
      const results = await this.push.sendToUsers(
        rows.map((r) => ({ userId: r.userId, message: { title: input.title, body: input.body ?? "", data: { ...data, event: input.event, notificationId: r.id } } })),
      );
      const ids: string[] = [];
      const statuses: PushOutcome[] = [];
      const counts: number[] = [];
      const errors: (string | null)[] = [];
      for (const r of rows) {
        const res = results.get(r.userId) ?? { status: "failed" as const, sent: 0, error: "no result" };
        ids.push(r.id);
        statuses.push(res.status);
        counts.push(res.sent);
        errors.push(res.status === "sent" ? null : (res.error ?? null));
      }
      await this.sql.exec(
        `UPDATE leads.notifications n SET push_status = v.status, push_sent_count = v.sent, push_error = v.error
           FROM unnest($1::text[], $2::text[], $3::double precision[], $4::text[]) AS v(id, status, sent, error)
          WHERE n.id = v.id`,
        [ids, statuses, counts, errors],
      );
    } catch (error) {
      this.logger.error(`push delivery (${input.event}) failed: ${(error as Error).message}`);
    }
  }

  /** The lead_users id of an Eco Sor employee (employees.user_id), or null. */
  async userIdOfEmployee(employeeId: string | null | undefined): Promise<string | null> {
    if (!employeeId) return null;
    try {
      return (await this.sql.one<{ userId: string }>(`SELECT user_id FROM leads.employees WHERE id = $1`, [employeeId]))?.userId ?? null;
    } catch {
      return null;
    }
  }
}
