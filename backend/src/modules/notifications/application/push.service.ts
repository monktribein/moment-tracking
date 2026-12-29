import { Injectable, Logger } from "@nestjs/common";
import { JobsService } from "../../../common/jobs/jobs.service";
import { CircuitBreaker, CircuitOpenError } from "../../../common/resilience/circuit-breaker";
import { SqlService } from "../../../database/sql/sql.service";
import { FcmClient, fcmAccountFromEnv, type PushMessage, type PushResult } from "../infrastructure/fcm-client";

/** Sends one notification to one device (FcmClient; a fake in tests). */
export interface PushSender {
  send(token: string, message: PushMessage): Promise<PushResult>;
}

export interface DeviceInput {
  token: string;
  platform: "android" | "ios" | "web";
  /** employee / customer / distributor / admin: those apps. web: the dashboard. field: the Movement Tracking field-agent app. */
  app: "employee" | "customer" | "distributor" | "field" | "web" | "admin";
}

/** One person's in-app notification; its id goes into the push, so the app can open and mark it. */
export interface PushTarget {
  userId: string;
  notificationId: string;
}

interface PushJob {
  targets: PushTarget[];
  message: PushMessage;
  /** Second and third try: only the phones Firebase could not be reached for. */
  deviceIds?: string[];
  attempt?: number;
}

const PUSH_JOB = "push.send";
/** People in one job, so a message to thousands is shared between servers. */
const JOB_SIZE = 200;
const SENDS_AT_ONCE = 10;
const MAX_ATTEMPTS = 3;

/** Who a token belongs to: any signed-in person (Eco Sor Principal or field agent). */
export type DeviceOwner = { companyId: string; id: string };

/**
 * Push notifications through Firebase Cloud Messaging. The apps register their FCM token after
 * sign-in; every in-app notification is then also pushed to that person's phones. Without
 * a Firebase service account (FCM_SERVICE_ACCOUNT or FIREBASE_SERVICE_ACCOUNT_JSON) nothing is sent: tokens are still saved, so push starts working as soon as
 * it is set. Sending is a job. Phones that could not be reached because Firebase was down are tried
 * twice more; the in-app notification is there either way.
 */
@Injectable()
export class PushService {
  private readonly logger = new Logger(PushService.name);
  private readonly circuit = new CircuitBreaker("Firebase push");
  /** Null when push is not set up. Public so tests can put a fake sender in. */
  sender: PushSender | null = null;

  constructor(
    private readonly sql: SqlService,
    private readonly jobs: JobsService,
  ) {
    jobs.handle(PUSH_JOB, (job: PushJob) => this.deliver(job));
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
  async register(actor: DeviceOwner, device: DeviceInput): Promise<{ registered: true; pushEnabled: boolean }> {
    await this.sql.exec(
      `INSERT INTO leads.push_devices (company_id, user_id, token, platform, app, last_seen_at) VALUES ($1, $2, $3, $4, $5, now())
       ON CONFLICT (token) DO UPDATE SET company_id = excluded.company_id, user_id = excluded.user_id, platform = excluded.platform, app = excluded.app, last_seen_at = now()`,
      [actor.companyId, actor.id, device.token, device.platform, device.app],
    );
    return { registered: true, pushEnabled: this.enabled };
  }

  /** FCM gave the phone a new token: the old one (when known) is dropped, the new one saved. */
  async refresh(actor: DeviceOwner, device: DeviceInput, oldToken?: string | null): Promise<{ registered: true; pushEnabled: boolean }> {
    if (oldToken && oldToken !== device.token) await this.unregister(actor, oldToken);
    return this.register(actor, device);
  }

  /** This phone stops receiving the person's notifications (sign-out). */
  async unregister(actor: Pick<DeviceOwner, "id">, token: string): Promise<{ removed: number }> {
    return { removed: await this.sql.exec(`DELETE FROM leads.push_devices WHERE token = $1 AND user_id = $2`, [token, actor.id]) };
  }

  /**
   * Pushes to every phone of these people. Returns when the work is queued: the caller does not wait for
   * Firebase. Only people who can still sign in get pushes. Never throws.
   */
  async sendToUsers(targets: PushTarget[], message: PushMessage): Promise<void> {
    if (!this.sender) return;
    try {
      for (let i = 0; i < targets.length; i += JOB_SIZE) await this.jobs.add(PUSH_JOB, { targets: targets.slice(i, i + JOB_SIZE), message });
    } catch (error) {
      this.logger.error(`Push not queued: ${(error as Error).message}`);
    }
  }

  /** Resolves when every push started so far has finished (tests). */
  settle(): Promise<void> {
    return this.jobs.idle();
  }

  private async deliver({ targets, message, deviceIds, attempt = 1 }: PushJob): Promise<void> {
    const sender = this.sender;
    if (!sender) return;
    const noteOf = new Map(targets.map((t) => [t.userId, t.notificationId]));
    const devices = await this.sql.all<{ id: string; token: string; userId: string }>(
      `SELECT d.id, d.token, d.user_id FROM leads.push_devices d
         JOIN leads.companies c ON c.id = d.company_id
        WHERE d.user_id = ANY($1::text[]) AND ($2::text[] IS NULL OR d.id = ANY($2::text[]))
          AND c.status = 'active'
          AND (EXISTS (SELECT 1 FROM leads.lead_users u WHERE u.id = d.user_id AND u.status = 'active' AND coalesce(u.is_active, true))
            OR EXISTS (SELECT 1 FROM leads.admin_users a WHERE a.id = d.user_id AND a.status = 'active'))`,
      [[...noteOf.keys()], deviceIds ?? null],
    );
    const gone: string[] = [];
    const notReached: string[] = [];
    const send = async (device: (typeof devices)[number]) => {
      try {
        const result = await this.circuit.run(
          () => sender.send(device.token, { ...message, data: { ...message.data, notificationId: noteOf.get(device.userId) ?? "" } }),
          (r) => Boolean(r.unavailable),
        );
        if (result.invalidToken) gone.push(device.id);
        else if (result.unavailable) notReached.push(device.id);
        else if (!result.ok) this.logger.warn(`Push to device ${device.id} failed: ${result.error ?? "unknown error"}`);
      } catch (error) {
        notReached.push(device.id);
        if (!(error instanceof CircuitOpenError)) this.logger.warn(`Push to device ${device.id} failed: ${(error as Error).message}`);
      }
    };
    for (let i = 0; i < devices.length; i += SENDS_AT_ONCE) await Promise.all(devices.slice(i, i + SENDS_AT_ONCE).map(send));

    if (gone.length) await this.sql.exec(`DELETE FROM leads.push_devices WHERE id = ANY($1::text[])`, [gone]);
    if (!notReached.length) return;
    this.logger.warn(`Firebase could not be reached for ${notReached.length} phone(s), try ${attempt} of ${MAX_ATTEMPTS}.`);
    // 1 minute, then 5.
    if (attempt < MAX_ATTEMPTS) await this.jobs.add(PUSH_JOB, { targets, message, deviceIds: notReached, attempt: attempt + 1 }, { delayMs: 60_000 * 5 ** (attempt - 1) });
  }
}
