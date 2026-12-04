/**
 * Push notifications end to end on a fresh Postgres (npm run test:pg), with FCM replaced
 * by a fake so nothing leaves the machine:
 *   - field agents register, refresh and remove device tokens (several devices each),
 *   - assigning a lead notifies the agent: history row + push to every device,
 *   - tokens FCM rejects are deleted automatically,
 *   - admin announcements reach every active user; the attendance reminder reaches only
 *     those who have not checked in, once a day,
 *   - an agent can never remove another agent's device.
 * Uses only made-up people.
 */
import { execFileSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import path from "node:path";
import { ValidationPipe, type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import request from "supertest";

const BACKEND = path.resolve(__dirname, "..");
const OWNER = { email: "push-owner@example.test", password: "Owner-Pass-1234", name: "Push Owner" };
const ADMIN = { email: "push-admin@example.test", password: "Admin-Pass-1234", name: "Push Admin" };
const A1 = { name: "Agent One", phone: "9876511001", password: "Agent-Pass-1", state: "Uttar Pradesh", district: "Mathura" };
const A2 = { ...A1, name: "Agent Two", phone: "9876511002" };
const tok = (label: string) => `${label}:APA91b${"x".repeat(40)}`;
const T1 = tok("a1-phone");
const T1_DEAD = tok("a1-old-dead");
const T2 = tok("a2-phone");

type Sent = { token: string; notification?: { title?: string; body?: string }; data?: Record<string, string> };

describe("Push notifications (real Postgres, fake FCM)", () => {
  let app: INestApplication;
  let dbName = "";
  let dbUrl = "";
  let db: any;
  let adminToken = "";
  let a1Token = "";
  let a2Token = "";
  let a1Id = "";
  let a2Id = "";
  const sent: Sent[] = [];

  const fakeMessaging = {
    async sendEach(messages: Sent[]) {
      sent.push(...messages);
      return {
        successCount: messages.filter((m) => !m.token.includes("dead")).length,
        failureCount: messages.filter((m) => m.token.includes("dead")).length,
        responses: messages.map((m) =>
          m.token.includes("dead")
            ? { success: false, error: { code: "messaging/registration-token-not-registered", message: "gone" } }
            : { success: true, messageId: `msg-${Math.random()}` },
        ),
      };
    },
  };

  const http = () => request(app.getHttpServer());
  const as = (token: string) => (req: request.Test) => req.set("Authorization", `Bearer ${token}`);
  const ok = (res: request.Response) => {
    if (res.status >= 300) throw new Error(`${res.status}: ${JSON.stringify(res.body)}`);
    return res;
  };
  const tokensOf = async (userId: string) => (await db.query(`SELECT fcm_token FROM leads.device_tokens WHERE user_id = $1 ORDER BY fcm_token`, [userId])).rows.map((r: any) => r.fcm_token);
  const notificationsOf = async (userId: string, event: string) =>
    (await db.query(`SELECT id, title, body, data, push_status, push_sent_count FROM leads.notifications WHERE user_id = $1 AND event = $2 ORDER BY created_at`, [userId, event])).rows;
  /** Push delivery runs after the request returns: wait until no row is pending. */
  const settled = async () => {
    for (let i = 0; i < 50; i++) {
      if (!(await db.query(`SELECT 1 FROM leads.notifications WHERE push_status = 'pending' LIMIT 1`)).rows.length) return;
      await new Promise((r) => setTimeout(r, 50));
    }
    throw new Error("push delivery did not finish");
  };

  beforeAll(async () => {
    const adminUrl = process.env.PG_TEST_URL;
    if (!adminUrl) throw new Error("PG_TEST_URL is not set (run with: npm run test:pg)");
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const { Client } = require("pg");
    dbName = `mt_push_${randomBytes(5).toString("hex")}`;
    const server = new Client({ connectionString: adminUrl });
    await server.connect();
    await server.query(`CREATE DATABASE ${dbName}`);
    await server.end();
    dbUrl = adminUrl.replace(/\/[^/?]+(\?|$)/, `/${dbName}$1`);
    execFileSync(process.execPath, ["database/migrate.js"], { cwd: BACKEND, env: { ...process.env, SUPABASE_DB_URL: dbUrl, SUPABASE_MIGRATION_URL: dbUrl }, encoding: "utf8" });
    db = new Client({ connectionString: dbUrl });
    await db.connect();

    Object.assign(process.env, {
      NODE_ENV: "test",
      SUPABASE_DB_URL: dbUrl,
      SUPABASE_TTL_SWEEP: "false",
      JWT_SECRET: "test-admin-secret-with-at-least-32-characters",
      LEAD_JWT_SECRET: "test-agent-secret-with-at-least-32-characters",
      PLATFORM_OWNER_EMAIL: OWNER.email,
      PLATFORM_OWNER_PASSWORD: OWNER.password,
      PLATFORM_OWNER_NAME: OWNER.name,
      ADMIN_BCRYPT_ROUNDS: "4",
      LEAD_BCRYPT_ROUNDS: "4",
      LEAD_AUTO_CHECKOUT_ENABLED: "false",
      CLOUDINARY_CLOUD_NAME: "",
      CLOUDINARY_API_KEY: "",
      CLOUDINARY_API_SECRET: "",
      CORS_ORIGINS: "",
      DNS_SERVERS: "",
      FIREBASE_SERVICE_ACCOUNT_JSON: "",
    });
    const { configureDatabase } = await import("../src/database/database");
    configureDatabase();
    const { AppModule } = await import("../src/app.module");
    const { ApiExceptionFilter } = await import("../src/common/filters/api-exception.filter");
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication();
    app.setGlobalPrefix("api");
    app.useGlobalPipes(new ValidationPipe({ transform: true, whitelist: true, forbidNonWhitelisted: true }));
    app.useGlobalFilters(new ApiExceptionFilter());
    await app.init();
    const { PushNotificationService } = await import("../src/modules/notifications/application/push-notification.service");
    app.get(PushNotificationService).useMessaging(fakeMessaging as never);

    // A company, its Super Admin and two field agents.
    const ownerToken = ok(await http().post("/api/auth/login").send({ email: OWNER.email, password: OWNER.password })).body.data.token;
    ok(await as(ownerToken)(http().post("/api/platform/companies")).send({ name: "Push Stays", adminName: ADMIN.name, adminEmail: ADMIN.email, adminPassword: ADMIN.password }));
    adminToken = ok(await http().post("/api/auth/login").send({ email: ADMIN.email, password: ADMIN.password })).body.data.token;
    a1Id = String(ok(await as(adminToken)(http().post("/api/lead-collection/admin/users")).send(A1)).body.data._id);
    a2Id = String(ok(await as(adminToken)(http().post("/api/lead-collection/admin/users")).send(A2)).body.data._id);
    a1Token = ok(await http().post("/api/lead-collection/auth/login").send({ phone: A1.phone, password: A1.password })).body.data.token;
    a2Token = ok(await http().post("/api/lead-collection/auth/login").send({ phone: A2.phone, password: A2.password })).body.data.token;
  });

  afterAll(async () => {
    await app?.close();
    await db?.end();
    const { closePostgresDriver } = await import("../src/database/pg/pg-driver");
    await closePostgresDriver();
    const adminUrl = process.env.PG_TEST_URL;
    if (adminUrl && dbName) {
      // eslint-disable-next-line @typescript-eslint/no-require-imports
      const { Client } = require("pg");
      const client = new Client({ connectionString: adminUrl });
      await client.connect();
      await client.query(`DROP DATABASE IF EXISTS ${dbName} WITH (FORCE)`);
      await client.end();
    }
  });

  it("registers device tokens: sign-in required, validated, idempotent, several devices per user", async () => {
    await http().post("/api/lead-collection/agent/device-token").send({ fcmToken: T1 }).expect(401);
    await as(adminToken)(http().post("/api/lead-collection/agent/device-token")).send({ fcmToken: T1 }).expect(401);
    await as(a1Token)(http().post("/api/lead-collection/agent/device-token")).send({ fcmToken: "short" }).expect(400);
    await as(a1Token)(http().post("/api/lead-collection/agent/device-token")).send({ fcmToken: `${T1} <script>` }).expect(400);
    ok(await as(a1Token)(http().post("/api/lead-collection/agent/device-token")).send({ fcmToken: T1, platform: "android" }));
    ok(await as(a1Token)(http().post("/api/lead-collection/agent/device-token")).send({ fcmToken: T1 }));
    ok(await as(a1Token)(http().post("/api/lead-collection/agent/device-token")).send({ fcmToken: T1_DEAD }));
    ok(await as(a2Token)(http().post("/api/lead-collection/agent/device-token")).send({ fcmToken: T2 }));
    expect(await tokensOf(a1Id)).toEqual([T1_DEAD, T1].sort());
    expect(await tokensOf(a2Id)).toEqual([T2]);
  });

  it("moves a token to whoever signs in on that phone, and rotates tokens on refresh", async () => {
    ok(await as(a2Token)(http().post("/api/lead-collection/agent/device-token")).send({ fcmToken: T1 }));
    expect(await tokensOf(a1Id)).toEqual([T1_DEAD]);
    expect(await tokensOf(a2Id)).toEqual([T1, T2].sort());
    ok(await as(a1Token)(http().post("/api/lead-collection/agent/device-token")).send({ fcmToken: T1 }));

    const rotated = tok("a2-rotated");
    ok(await as(a2Token)(http().put("/api/lead-collection/agent/device-token")).send({ oldToken: T2, fcmToken: rotated }));
    expect(await tokensOf(a2Id)).toEqual([rotated]);
    ok(await as(a2Token)(http().put("/api/lead-collection/agent/device-token")).send({ oldToken: rotated, fcmToken: T2 }));
    expect(await tokensOf(a2Id)).toEqual([T2]);
  });

  it("notifies the agent when a lead is assigned, pushes to every device and deletes dead tokens", async () => {
    sent.length = 0;
    const lead = ok(await as(adminToken)(http().post("/api/lead-collection/admin/leads")).send({ name: "Lakeview Homestay", assignedAgentId: a1Id })).body.data;
    await settled();
    const rows = await notificationsOf(a1Id, "lead_assigned");
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ title: "New lead assigned", push_status: "sent", push_sent_count: 1 });
    expect(rows[0].body).toContain("Lakeview Homestay");
    expect(rows[0].data).toMatchObject({ entity: "lead", entityId: String(lead._id) });

    expect(sent.map((m) => m.token).sort()).toEqual([T1_DEAD, T1].sort());
    const live = sent.find((m) => m.token === T1)!;
    expect(live.notification).toMatchObject({ title: "New lead assigned" });
    expect(live.data).toMatchObject({ event: "lead_assigned", entity: "lead", entityId: String(lead._id), notificationId: rows[0].id });
    expect(await tokensOf(a1Id)).toEqual([T1]); // the rejected token is gone
  });

  it("notifies only on a real change of assignee", async () => {
    const lead = ok(await as(adminToken)(http().post("/api/lead-collection/admin/leads")).send({ name: "Hilltop Stay" })).body.data;
    expect(await notificationsOf(a2Id, "lead_assigned")).toHaveLength(0);
    ok(await as(adminToken)(http().post(`/api/lead-collection/admin/leads/${lead._id}/assign`)).send({ agentId: a2Id }));
    ok(await as(adminToken)(http().post(`/api/lead-collection/admin/leads/${lead._id}/assign`)).send({ agentId: a2Id }));
    await settled();
    const rows = await notificationsOf(a2Id, "lead_assigned");
    expect(rows).toHaveLength(1);
    expect(rows[0].push_status).toBe("sent");
  });

  it("shows the agent their notification history and marks it read", async () => {
    const list = ok(await as(a1Token)(http().get("/api/lead-collection/agent/notifications"))).body;
    expect(list.data.map((n: any) => n.event)).toContain("lead_assigned");
    expect(list.unread).toBeGreaterThan(0);
    ok(await as(a1Token)(http().post("/api/lead-collection/agent/notifications/read-all")));
    expect(ok(await as(a1Token)(http().get("/api/lead-collection/agent/notifications?unread=true"))).body.data).toEqual([]);
  });

  it("sends admin announcements to every active user, in-app and as a push", async () => {
    await as(a1Token)(http().post("/api/lead-collection/admin/announcements")).send({ title: "Hi" }).expect(401);
    await as(adminToken)(http().post("/api/lead-collection/admin/announcements")).send({ title: "" }).expect(400);
    const out = ok(await as(adminToken)(http().post("/api/lead-collection/admin/announcements")).send({ title: "Office closed Friday", body: "Diwali holiday" })).body.data;
    expect(out.recipientCount).toBe(2);
    await settled();
    for (const id of [a1Id, a2Id]) expect((await notificationsOf(id, "admin_announcement"))[0]).toMatchObject({ title: "Office closed Friday", body: "Diwali holiday", push_status: "sent" });
    const list = ok(await as(adminToken)(http().get("/api/lead-collection/admin/announcements"))).body;
    expect(list.data[0]).toMatchObject({ title: "Office closed Friday", recipientCount: 2 });
  });

  it("reminds only people who have not checked in today, at most once a day", async () => {
    ok(await as(a2Token)(http().post("/api/lead-collection/agent/attendance/check-in")).send({ coords: { lat: 27.5, lng: 77.68, accuracy: 8 }, address: "Test Road" }));
    const { AttendanceReminderService } = await import("../src/modules/notifications/application/attendance-reminder.service");
    const reminder = app.get(AttendanceReminderService);
    expect(await reminder.run()).toBe(1);
    expect(await reminder.run()).toBe(0);
    expect(await notificationsOf(a1Id, "attendance_reminder")).toHaveLength(1);
    expect(await notificationsOf(a2Id, "attendance_reminder")).toHaveLength(0);
  });

  it("removes a device on logout, and never another agent's device", async () => {
    expect(ok(await as(a2Token)(http().delete("/api/lead-collection/agent/device-token")).send({ fcmToken: T1 })).body.data.removed).toBe(false);
    expect(await tokensOf(a1Id)).toEqual([T1]);
    expect(ok(await as(a1Token)(http().delete("/api/lead-collection/agent/device-token")).send({ fcmToken: T1 })).body.data.removed).toBe(true);
    expect(await tokensOf(a1Id)).toEqual([]);
  });

  it("keeps the history but records why no push went out", async () => {
    const lead = ok(await as(adminToken)(http().post("/api/lead-collection/admin/leads")).send({ name: "Riverside Rooms", assignedAgentId: a1Id })).body.data;
    await settled();
    const rows = await notificationsOf(a1Id, "lead_assigned");
    expect(rows.at(-1)).toMatchObject({ push_status: "no_device", push_sent_count: 0, data: expect.objectContaining({ entityId: String(lead._id) }) });

    const { PushNotificationService } = await import("../src/modules/notifications/application/push-notification.service");
    app.get(PushNotificationService).useMessaging(null);
    ok(await as(adminToken)(http().post("/api/lead-collection/admin/announcements")).send({ title: "Push off" }));
    await settled();
    expect((await notificationsOf(a2Id, "admin_announcement")).at(-1)).toMatchObject({ title: "Push off", push_status: "disabled" });
  });
});
