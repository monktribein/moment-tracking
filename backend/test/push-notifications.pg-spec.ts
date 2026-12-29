/**
 * Movement Tracking push notifications end to end on a fresh Postgres (npm run test:pg), through
 * the one push system (PushService -> leads.push_devices), with Firebase replaced by a fake:
 *   - field agents register, refresh and remove device tokens (several devices each),
 *   - assigning / reassigning a lead notifies the agent: history row + push to every device,
 *   - tokens Firebase reports as gone are deleted,
 *   - admin announcements reach every active user; the attendance reminder reaches only
 *     those who have not checked in, once a day,
 *   - an agent can never remove another agent's device.
 * Uses only made-up people.
 */
import { execFileSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import path from "node:path";
import { ValidationPipe, VERSION_NEUTRAL, VersioningType, type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import request from "supertest";

const BACKEND = path.resolve(__dirname, "..");
const OWNER = { email: "push-owner@example.test", password: "Owner-Pass-1234", name: "Push Owner" };
const ADMIN = { email: "push-admin@example.test", password: "Admin-Pass-1234", name: "Push Admin" };
const A1 = { name: "Agent One", phone: "9876511001", password: "1234", state: "Uttar Pradesh", district: "Mathura" };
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

  const fakeSender = {
    async send(token: string, message: { title: string; body: string; data?: Record<string, string> }) {
      sent.push({ token, notification: { title: message.title, body: message.body }, data: message.data });
      return token.includes("dead") ? { ok: false, invalidToken: true, error: "404 UNREGISTERED" } : { ok: true };
    },
  };

  const http = () => request(app.getHttpServer());
  const as = (token: string) => (req: request.Test) => req.set("Authorization", `Bearer ${token}`);
  const ok = (res: request.Response) => {
    if (res.status >= 300) throw new Error(`${res.status}: ${JSON.stringify(res.body)}`);
    return res;
  };
  const tokensOf = async (userId: string) => (await db.query(`SELECT token FROM leads.push_devices WHERE user_id = $1 ORDER BY token`, [userId])).rows.map((r: any) => r.token);
  const notificationsOf = async (userId: string, event: string) =>
    (await db.query(`SELECT id, title, body, data FROM leads.notifications WHERE user_id = $1 AND event = $2 ORDER BY created_at`, [userId, event])).rows;
  /** Pushes run in the background: wait until every one has finished. */
  const settled = async () => (await pushService()).settle();
  const pushService = async () => {
    const { PushService } = await import("../src/modules/notifications/application/push.service");
    return app.get(PushService);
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
      FCM_SERVICE_ACCOUNT: "",
    });
    const { configureDatabase } = await import("../src/database/database");
    configureDatabase();
    const { AppModule } = await import("../src/app.module");
    const { ApiExceptionFilter } = await import("../src/common/filters/api-exception.filter");
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication();
    app.setGlobalPrefix("api");
    app.enableVersioning({ type: VersioningType.URI, defaultVersion: VERSION_NEUTRAL });
    app.useGlobalPipes(new ValidationPipe({ transform: true, whitelist: true, forbidNonWhitelisted: true }));
    app.useGlobalFilters(new ApiExceptionFilter());
    await app.init();
    (await pushService()).sender = fakeSender;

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
    expect(rows[0]).toMatchObject({ title: "New lead assigned" });
    expect(rows[0].body).toContain("Lakeview Homestay");
    expect(rows[0].data).toMatchObject({ entity: "lead", entityId: String(lead._id) });

    expect(sent.map((m) => m.token).sort()).toEqual([T1_DEAD, T1].sort());
    const live = sent.find((m) => m.token === T1)!;
    expect(live.notification).toMatchObject({ title: "New lead assigned" });
    expect(live.data).toMatchObject({ event: "lead_assigned", entity: "lead", entityId: String(lead._id), notificationId: rows[0].id });
    expect(await tokensOf(a1Id)).toEqual([T1]); // the rejected token is gone
  });

  it("tells the Super Admin when a lead is created and when it is done, in the bell and by push", async () => {
    const adminId = (await db.query(`SELECT id FROM leads.admin_users WHERE email = $1`, [ADMIN.email])).rows[0].id as string;
    const web = tok("admin-browser");
    ok(await as(adminToken)(http().post("/api/v1/notifications/devices")).send({ token: web, platform: "web", app: "web" }));
    const phone = tok("admin-phone");
    ok(await as(adminToken)(http().post("/api/v1/notifications/devices")).send({ token: phone, platform: "android", app: "admin" }));
    await as(adminToken)(http().post("/api/v1/notifications/devices")).send({ token: phone, platform: "android", app: "employee" }).expect(400);
    sent.length = 0;

    const byAgent = ok(await as(a1Token)(http().post("/api/lead-collection/agent/leads")).send({ name: "Agent Added Shop" })).body.data;
    const bySales = ok(await as(adminToken)(http().post("/api/v1/sales/leads")).send({ name: "Sales Shop" })).body.data;
    await settled();
    const created = await notificationsOf(adminId, "lead_created");
    expect(created.map((r: any) => r.data.entityId)).toEqual(expect.arrayContaining([String(byAgent._id), bySales.id]));
    // Both on the dashboard and on the phone with the Admin app, which opens the lead by its id.
    expect(sent.filter((m) => m.token === web && m.data?.event === "lead_created")).toHaveLength(2);
    expect(sent.filter((m) => m.token === phone).map((m) => m.data)).toEqual(expect.arrayContaining([expect.objectContaining({ entity: "lead", entityId: String(byAgent._id), notificationId: expect.any(String) })]));

    // Done: the agent completes their lead; a sales lead is converted (told once).
    ok(await as(a1Token)(http().put(`/api/lead-collection/agent/leads/${byAgent._id}`)).send({ name: "Agent Added Shop" }));
    ok(await as(a1Token)(http().post(`/api/lead-collection/agent/leads/${byAgent._id}/complete`)).send({ location: { lat: 27.4, lng: 77.6 }, images: ["https://example.test/shop.jpg"] }));
    for (let i = 0; i < 2; i++) ok(await as(adminToken)(http().patch(`/api/v1/sales/leads/${bySales.id}/status`)).send({ status: "converted" }));
    await settled();
    const done = await notificationsOf(adminId, "lead_completed");
    expect(done.map((r: any) => r.data.entityId).sort()).toEqual([String(byAgent._id), bySales.id].sort());

    const bell = ok(await as(adminToken)(http().get("/api/v1/notifications"))).body;
    expect(bell.unread).toBeGreaterThanOrEqual(4);
    expect(bell.data.map((n: any) => n.title)).toEqual(expect.arrayContaining(["New lead created", "Lead completed"]));
    for (const token of [web, phone]) ok(await as(adminToken)(http().post("/api/v1/notifications/devices/remove")).send({ token }));
  });

  it("notifies only on a real change of assignee", async () => {
    const lead = ok(await as(adminToken)(http().post("/api/lead-collection/admin/leads")).send({ name: "Hilltop Stay" })).body.data;
    expect(await notificationsOf(a2Id, "lead_assigned")).toHaveLength(0);
    ok(await as(adminToken)(http().post(`/api/lead-collection/admin/leads/${lead._id}/assign`)).send({ agentId: a2Id }));
    ok(await as(adminToken)(http().post(`/api/lead-collection/admin/leads/${lead._id}/assign`)).send({ agentId: a2Id }));
    await settled();
    const rows = await notificationsOf(a2Id, "lead_assigned");
    expect(rows).toHaveLength(1);
    expect(rows[0].title).toBe("New lead assigned");

    // Moving it to someone else tells the new agent it was reassigned to them.
    ok(await as(adminToken)(http().post(`/api/lead-collection/admin/leads/${lead._id}/assign`)).send({ agentId: a1Id }));
    await settled();
    const moved = await notificationsOf(a1Id, "lead_reassigned");
    expect(moved).toHaveLength(1);
    expect(moved[0]).toMatchObject({ title: "Lead reassigned to you", data: expect.objectContaining({ entityId: String(lead._id) }) });
    expect(await notificationsOf(a2Id, "lead_assigned")).toHaveLength(1);
  });

  it("tells the agent when their lead is approved, rejected or reopened, and a reopened lead can be worked on again", async () => {
    const lead = ok(await as(a2Token)(http().post("/api/lead-collection/agent/leads")).send({ name: "Reopen Shop" })).body.data;
    const agentUrl = `/api/lead-collection/agent/leads/${lead._id}`;
    const adminUrl = `/api/lead-collection/admin/leads/${lead._id}`;
    const finish = async (image: string) => {
      ok(await as(a2Token)(http().put(agentUrl)).send({ name: "Reopen Shop" }));
      return as(a2Token)(http().post(`${agentUrl}/complete`)).send({ location: { lat: 27.4, lng: 77.6 }, images: [image] });
    };
    ok(await finish("https://example.test/first.jpg"));
    await as(a2Token)(http().put(agentUrl)).send({ name: "Reopen Shop" }).expect(403);

    // Completed, not decided yet: sent back to the agent, with the first proof kept in the audit log.
    const open = ok(await as(adminToken)(http().post(`${adminUrl}/reopen`)).send({ note: "Photo is not clear" })).body.data;
    expect(open).toMatchObject({ status: "pending", completion: null });
    await settled();
    expect(await notificationsOf(a2Id, "lead_reopened")).toEqual([expect.objectContaining({ body: "Reopen Shop · Photo is not clear", data: { entity: "lead", entityId: String(lead._id) } })]);
    const kept = (await db.query(`SELECT old_values FROM leads.audit_logs WHERE action = 'lead.reopened' AND entity_id = $1`, [String(lead._id)])).rows;
    expect(kept).toHaveLength(1);
    expect(kept[0].old_values.completion.images).toEqual(["https://example.test/first.jpg"]);

    // An open lead that is reopened again is no news.
    ok(await as(adminToken)(http().post(`${adminUrl}/reopen`)).send({}));
    ok(await finish("https://example.test/second.jpg"));
    ok(await as(adminToken)(http().post(`${adminUrl}/approve`)).send({}));
    ok(await as(adminToken)(http().post(`${adminUrl}/approve`)).send({}));
    ok(await as(adminToken)(http().post(`${adminUrl}/reject`)).send({ note: "Closed shop" }));
    ok(await as(adminToken)(http().post(`${adminUrl}/reopen`)).send({}));
    await settled();
    expect(await notificationsOf(a2Id, "lead_approved")).toHaveLength(1);
    expect((await notificationsOf(a2Id, "lead_rejected")).map((n: any) => n.body)).toEqual(["Reopen Shop · Closed shop"]);
    expect(await notificationsOf(a2Id, "lead_reopened")).toHaveLength(2);
    expect(sent.some((m) => m.token === T2 && m.data?.event === "lead_approved")).toBe(true);
    ok(await finish("https://example.test/third.jpg"));

    // The admin's edit form sends the whole lead back: the same status changes nothing.
    const saved = ok(await as(adminToken)(http().put(adminUrl)).send({ name: "Reopen Shop", status: "pending" })).body.data;
    expect(saved.completion).toBeTruthy();
    expect(await notificationsOf(a2Id, "lead_reopened")).toHaveLength(2);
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
    for (const id of [a1Id, a2Id]) expect((await notificationsOf(id, "admin_announcement"))[0]).toMatchObject({ title: "Office closed Friday", body: "Diwali holiday" });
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

  it("migration 0016 carries phones from an old leads.device_tokens table over, once, without touching others", async () => {
    const company = (await db.query(`SELECT company_id FROM leads.lead_users WHERE id = $1`, [a1Id])).rows[0].company_id;
    const old = tok("legacy-phone");
    const existing = tok("a2-legacy-clash");
    await db.query(`CREATE TABLE leads.device_tokens (id text PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24), company_id text, user_id text, fcm_token text, platform text, last_seen_at timestamptz DEFAULT now(), created_at timestamptz DEFAULT now())`);
    try {
      await db.query(`INSERT INTO leads.device_tokens (company_id, user_id, fcm_token, platform) VALUES ($1, $2, $3, 'android'), ($1, $4, $5, 'android')`, [company, a1Id, old, a1Id, existing]);
      await db.query(`INSERT INTO leads.push_devices (company_id, user_id, token, platform, app) VALUES ($1, $2, $3, 'android', 'employee')`, [company, a2Id, existing]);
      // eslint-disable-next-line @typescript-eslint/no-require-imports
      const sql = require("node:fs").readFileSync(path.join(BACKEND, "database/migrations/0016_push_devices_field_app.sql"), "utf8");
      await db.query(sql);
      await db.query(sql); // running it again changes nothing
      expect(await tokensOf(a1Id)).toContain(old);
      const clash = (await db.query(`SELECT user_id, app FROM leads.push_devices WHERE token = $1`, [existing])).rows;
      expect(clash).toEqual([{ user_id: a2Id, app: "employee" }]); // an existing registration is never overwritten
      expect((await db.query(`SELECT app FROM leads.push_devices WHERE token = $1`, [old])).rows[0].app).toBe("field");
    } finally {
      await db.query(`DROP TABLE leads.device_tokens`);
      await db.query(`DELETE FROM leads.push_devices WHERE token = ANY($1::text[])`, [[old, existing]]);
    }
  });

  it("keeps the history but records why no push went out", async () => {
    const lead = ok(await as(adminToken)(http().post("/api/lead-collection/admin/leads")).send({ name: "Riverside Rooms", assignedAgentId: a1Id })).body.data;
    await settled();
    const rows = await notificationsOf(a1Id, "lead_assigned");
    expect(rows.at(-1)).toMatchObject({ data: expect.objectContaining({ entityId: String(lead._id) }) });

    expect(sent.some((m) => m.data?.entityId === String(lead._id))).toBe(false); // no phone registered: history only
    (await pushService()).sender = null;
    ok(await as(adminToken)(http().post("/api/lead-collection/admin/announcements")).send({ title: "Push off" }));
    await settled();
    expect((await notificationsOf(a2Id, "admin_announcement")).at(-1)).toMatchObject({ title: "Push off" });
  });
});
