import { Injectable, Logger } from "@nestjs/common";
import { SqlService } from "../../../database/sql/sql.service";
import type { Principal } from "../../rbac/domain/principal";
import { FcmClient, fcmAccountFromEnv, type PushMessage, type PushResult } from "../infrastructure/fcm-client";

/** Sends one notification to one device (FcmClient; a fake in tests). */
export interface PushSender {
  send(token: string, message: PushMessage): Promise<PushResult>;
}

export interface DeviceInput {
  token: string;
  platform: "android" | "ios" | "web";
  app: "employee" | "customer" | "web";
}

/**
 * Push notifications through Firebase Cloud Messaging. The apps register their FCM token after
 * sign-in; every in-app notification is then also pushed to that person's phones. Without
 * FCM_SERVICE_ACCOUNT nothing is sent: tokens are still saved, so push starts working as soon as
 * it is set. A push that fails is not retried: the in-app notification is there either way.
 */
@Injectable()
export class PushService {
  private readonly logger = new Logger(PushService.name);
  private readonly inflight = new Set<Promise<void>>();
  /** Null when push is not set up. Public so tests can put a fake sender in. */
  sender: PushSender | null = null;

  constructor(private readonly sql: SqlService) {
    try {
      const account = fcmAccountFromEnv();
      if (account) {
        this.sender = new FcmClient(account);
        this.logger.log(`Push notifications are on (Firebase project ${account.projectId}).`);
      }
    } catch (error) {
      this.logger.error(`${(error as Error).message}. Push notifications are off.`);
    }
  }

  get enabled(): boolean {
    return this.sender !== null;
  }

  /** Saves this phone's token for the signed-in person (moving it from whoever had it before). */
  async register(actor: Principal, device: DeviceInput): Promise<{ registered: true; pushEnabled: boolean }> {
    await this.sql.exec(
      `INSERT INTO leads.push_devices (company_id, user_id, token, platform, app, last_seen_at) VALUES ($1, $2, $3, $4, $5, now())
       ON CONFLICT (token) DO UPDATE SET company_id = excluded.company_id, user_id = excluded.user_id, platform = excluded.platform, app = excluded.app, last_seen_at = now()`,
      [actor.companyId, actor.id, device.token, device.platform, device.app],
    );
    return { registered: true, pushEnabled: this.enabled };
  }

  /** This phone stops receiving the person's notifications (sign-out). */
  async unregister(actor: Principal, token: string): Promise<{ removed: number }> {
    return { removed: await this.sql.exec(`DELETE FROM leads.push_devices WHERE token = $1 AND user_id = $2`, [token, actor.id]) };
  }

  /**
   * Pushes to every phone of the person, in the background: the caller does not wait for Firebase.
   * Only people who can still sign in get pushes. Never throws.
   */
  sendToUser(userId: string, message: PushMessage): void {
    if (!this.sender) return;
    const work: Promise<void> = this.deliver(userId, message)
      .catch((error) => this.logger.error(`Push to user ${userId} failed: ${(error as Error).message}`))
      .finally(() => this.inflight.delete(work));
    this.inflight.add(work);
  }

  /** Resolves when every push started so far has finished (tests and shutdown). */
  async settle(): Promise<void> {
    await Promise.allSettled([...this.inflight]);
  }

  private async deliver(userId: string, message: PushMessage): Promise<void> {
    const sender = this.sender;
    if (!sender) return;
    const devices = await this.sql.all<{ id: string; token: string }>(
      `SELECT d.id, d.token FROM leads.push_devices d
         JOIN leads.lead_users u ON u.id = d.user_id
         JOIN leads.companies c ON c.id = d.company_id
        WHERE d.user_id = $1 AND u.status = 'active' AND coalesce(u.is_active, true) AND c.status = 'active'`,
      [userId],
    );
    for (const device of devices) {
      const result = await sender.send(device.token, message);
      if (result.invalidToken) await this.sql.exec(`DELETE FROM leads.push_devices WHERE id = $1`, [device.id]);
      else if (!result.ok) this.logger.warn(`Push to device ${device.id} failed: ${result.error ?? "unknown error"}`);
    }
  }
}
