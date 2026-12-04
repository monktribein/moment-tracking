import { Injectable, Logger, type OnModuleInit } from "@nestjs/common";
import { Cron, CronExpression } from "@nestjs/schedule";
import { cert, getApps, initializeApp } from "firebase-admin/app";
import { getMessaging, type Messaging, type TokenMessage } from "firebase-admin/messaging";
import { SqlService } from "../../../database/sql/sql.service";
import { ANDROID_CHANNEL_ID, INVALID_TOKEN_CODES, type DevicePlatform, type PushMessage, type UserPush, type UserPushResult } from "../domain/push.types";
import { firebaseServiceAccount } from "../infrastructure/firebase-credentials";

/** Devices kept per user: the oldest beyond this are dropped when a new one registers. */
export const MAX_DEVICES_PER_USER = 10;
/** FCM accepts at most 500 messages per sendEach call. */
const FCM_BATCH = 500;

export const toFcmData = (data: Record<string, unknown> = {}): Record<string, string> =>
  Object.fromEntries(
    Object.entries(data)
      .filter(([, v]) => v !== null && v !== undefined)
      .map(([k, v]) => [k, typeof v === "string" ? v : JSON.stringify(v)]),
  );

/**
 * Firebase Cloud Messaging: device-token storage and delivery. Credentials come from the
 * environment (see firebaseServiceAccount); without them push is disabled and every send
 * reports "disabled", so the rest of the API works unchanged. Never throws from a send.
 */
@Injectable()
export class PushNotificationService implements OnModuleInit {
  private readonly logger = new Logger(PushNotificationService.name);
  private messaging: Messaging | null = null;

  constructor(private readonly sql: SqlService) {}

  onModuleInit(): void {
    if (process.env.PUSH_ENABLED === "false") {
      this.logger.warn("PUSH_ENABLED=false: push notifications are off.");
      return;
    }
    const account = firebaseServiceAccount();
    if (!account) {
      this.logger.warn("Firebase service account not set (FIREBASE_SERVICE_ACCOUNT_JSON): push notifications are disabled.");
      return;
    }
    try {
      const app = getApps()[0] ?? initializeApp({ credential: cert(account), projectId: account.projectId });
      this.messaging = getMessaging(app);
      this.logger.log(`Firebase Admin ready (project ${account.projectId}).`);
    } catch (error) {
      this.logger.error(`Firebase Admin failed to start: ${(error as Error).message}`);
    }
  }

  get enabled(): boolean {
    return this.messaging !== null;
  }

  /** For tests: swap in a fake Messaging. */
  useMessaging(messaging: Messaging | null): void {
    this.messaging = messaging;
  }

  // ----------------------------------------------------------------- tokens

  /**
   * Saves a device token for the user (idempotent). A token already known moves to this
   * user, so one token never belongs to two accounts; the user keeps at most
   * MAX_DEVICES_PER_USER devices.
   */
  async registerToken(companyId: string, userId: string, fcmToken: string, platform: DevicePlatform = "android", app = "field"): Promise<void> {
    await this.sql.exec(
      `INSERT INTO leads.device_tokens (company_id, user_id, fcm_token, platform, app, last_seen_at) VALUES ($1, $2, $3, $4, $5, now())
       ON CONFLICT (fcm_token) DO UPDATE SET company_id = EXCLUDED.company_id, user_id = EXCLUDED.user_id, platform = EXCLUDED.platform, app = EXCLUDED.app, last_seen_at = now()`,
      [companyId, userId, fcmToken, platform, app],
    );
    await this.sql.exec(
      `DELETE FROM leads.device_tokens WHERE user_id = $1 AND id NOT IN (SELECT id FROM leads.device_tokens WHERE user_id = $1 ORDER BY last_seen_at DESC LIMIT $2)`,
      [userId, MAX_DEVICES_PER_USER],
    );
  }

  /** Token rotation: replaces the caller's old token with the new one. */
  async refreshToken(companyId: string, userId: string, oldToken: string | undefined, newToken: string, platform: DevicePlatform = "android", app = "field"): Promise<void> {
    if (oldToken && oldToken !== newToken) await this.removeToken(userId, oldToken);
    await this.registerToken(companyId, userId, newToken, platform, app);
  }

  /** Logout: forgets this device for the caller. Another user's token is never touched. */
  async removeToken(userId: string, fcmToken: string): Promise<boolean> {
    return (await this.sql.exec(`DELETE FROM leads.device_tokens WHERE fcm_token = $1 AND user_id = $2`, [fcmToken, userId])) > 0;
  }

  /** Drops every device of a user (account deactivated, password reset). */
  async removeAllForUser(userId: string): Promise<number> {
    return this.sql.exec(`DELETE FROM leads.device_tokens WHERE user_id = $1`, [userId]);
  }

  /** Devices not seen for TOKEN_STALE_DAYS (default 60) are almost certainly gone. */
  @Cron(CronExpression.EVERY_DAY_AT_3AM, { name: "push-prune-stale-tokens", timeZone: "Asia/Kolkata" })
  async pruneStaleTokens(): Promise<number> {
    const days = Math.max(7, Number(process.env.TOKEN_STALE_DAYS ?? 60) || 60);
    try {
      const n = await this.sql.exec(`DELETE FROM leads.device_tokens WHERE last_seen_at < now() - ($1::int * interval '1 day')`, [days]);
      if (n) this.logger.log(`Pruned ${n} stale device token(s).`);
      return n;
    } catch (error) {
      this.logger.error(`token prune failed: ${(error as Error).message}`);
      return 0;
    }
  }

  // --------------------------------------------------------------- delivery

  /** Sends one message to every device of one user. */
  async sendToUser(userId: string, message: PushMessage): Promise<UserPushResult> {
    return (await this.sendToUsers([{ userId, message }])).get(userId) ?? { status: "failed", sent: 0 };
  }

  /**
   * Sends each user their own message (so each can carry its notification id) to all of
   * their devices, in batches of 500. Tokens FCM reports as dead are deleted.
   */
  async sendToUsers(pushes: UserPush[]): Promise<Map<string, UserPushResult>> {
    const results = new Map<string, UserPushResult>();
    if (!pushes.length) return results;
    if (!this.messaging) {
      for (const p of pushes) results.set(p.userId, { status: "disabled", sent: 0 });
      return results;
    }
    try {
      const userIds = [...new Set(pushes.map((p) => p.userId))];
      const rows = await this.sql.all<{ userId: string; fcmToken: string }>(`SELECT user_id, fcm_token FROM leads.device_tokens WHERE user_id = ANY($1::text[])`, [userIds]);
      const byUser = new Map<string, string[]>();
      for (const r of rows) byUser.set(r.userId, [...(byUser.get(r.userId) ?? []), r.fcmToken]);

      const messages: TokenMessage[] = [];
      const owners: string[] = [];
      for (const p of pushes) {
        const tokens = byUser.get(p.userId) ?? [];
        if (!tokens.length) {
          results.set(p.userId, { status: "no_device", sent: 0 });
          continue;
        }
        results.set(p.userId, { status: "failed", sent: 0 });
        for (const token of tokens) {
          messages.push(this.build(token, p.message));
          owners.push(p.userId);
        }
      }

      const dead: string[] = [];
      for (let i = 0; i < messages.length; i += FCM_BATCH) {
        const batch = messages.slice(i, i + FCM_BATCH);
        const response = await this.messaging.sendEach(batch);
        response.responses.forEach((r, j) => {
          const owner = owners[i + j];
          const result = results.get(owner)!;
          if (r.success) {
            result.sent++;
            result.status = "sent";
            result.error = undefined;
            return;
          }
          const code = r.error?.code ?? "unknown";
          if (INVALID_TOKEN_CODES.has(code)) dead.push(batch[j].token);
          if (result.status !== "sent") result.error = code;
        });
      }
      if (dead.length) {
        await this.sql.exec(`DELETE FROM leads.device_tokens WHERE fcm_token = ANY($1::text[])`, [dead]);
        this.logger.log(`Removed ${dead.length} invalid FCM token(s).`);
      }
      // A user whose only devices were all dead has nothing left to reach.
      for (const [userId, r] of results) if (r.status === "failed" && r.error && INVALID_TOKEN_CODES.has(r.error)) results.set(userId, { status: "no_device", sent: 0, error: r.error });
      return results;
    } catch (error) {
      this.logger.error(`push send failed: ${(error as Error).message}`);
      for (const p of pushes) if (results.get(p.userId)?.status !== "sent") results.set(p.userId, { status: "failed", sent: 0, error: (error as Error).message.slice(0, 200) });
      return results;
    }
  }

  private build(token: string, message: PushMessage): TokenMessage {
    return {
      token,
      notification: { title: message.title, body: message.body ?? "" },
      data: toFcmData(message.data),
      android: { priority: "high", notification: { channelId: ANDROID_CHANNEL_ID, sound: "default" } },
      apns: { payload: { aps: { sound: "default" } } },
    };
  }
}
