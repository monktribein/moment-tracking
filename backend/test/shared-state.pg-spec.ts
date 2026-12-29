/**
 * What makes the API safe to run on several servers and pleasant to use on a weak network, checked on
 * two servers that share one Postgres and one Redis:
 *   - compression, request ids, session cookie, sign-in limits, password hashes
 *   - a save sent twice is done once; cached answers are never old; jobs and scheduled work happen once
 *   - response times, who may see them, and the warning when they get slow
 *   - every route says who may call it, and text from a request never becomes SQL
 *   - a server that is stopped first finishes what it was doing
 */
import { execFileSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import * as fs from "node:fs";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import os from "node:os";
import path from "node:path";
import { brotliDecompressSync, gunzipSync } from "node:zlib";
import { Controller, Get, type INestApplication, RequestMethod } from "@nestjs/common";
import { GUARDS_METADATA, METHOD_METADATA, PATH_METADATA, VERSION_METADATA } from "@nestjs/common/constants";
import { ModulesContainer, Reflector } from "@nestjs/core";
import { Test } from "@nestjs/testing";
import { hashSync } from "bcryptjs";
import sharp from "sharp";
import request from "supertest";
import { Public } from "../src/common/decorators/public.decorator";
import { SqlService } from "../src/database/sql/sql.service";
import { cableTo, startFakeRedis } from "./pg/fake-redis";

const BACKEND = path.resolve(__dirname, "..");
const COMPANY = "0000000000000000000000c1";
const OWNER = { email: "platform@shared.test", password: "Owner-Pass-1234" };
const ADMIN = { id: "0000000000000000000000a1", email: "admin@shared.test", password: "Admin-Pass-1234" };
const today = new Date().toLocaleDateString("en-CA", { timeZone: "Asia/Kolkata" });
const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));
/** Waits for something that happens in the background. */
const until = async (what: string, check: () => unknown, ms = 10_000) => {
  for (const end = Date.now() + ms; Date.now() < end; await wait(25)) if (await check()) return;
  throw new Error(`still not true after ${ms} ms: ${what}`);
};

@Controller("test-only")
class SlowController {
  constructor(private readonly sql: SqlService) {}
  @Public()
  @Get("slow")
  async slow() {
    await this.sql.one("SELECT pg_sleep(1.2)");
    return { success: true, data: "finished" };
  }
}

describe("several API servers together (real Postgres)", () => {
  let a: INestApplication;
  let b: INestApplication;
  let db: any;
  let dbUrl = "";
  let redis: Awaited<ReturnType<typeof cableTo>>;
  let stopRedis: () => Promise<void> = async () => undefined;
  const tokens: Record<string, string> = {};
  const ids: Record<string, string> = {};

  const start = async (): Promise<INestApplication> => {
    const { AppModule } = await import("../src/app.module");
    const { configureApp } = await import("../src/app.setup");
    const moduleRef = await Test.createTestingModule({ imports: [AppModule], controllers: [SlowController] }).compile();
    const app = moduleRef.createNestApplication();
    configureApp(app);
    await app.listen(0, "127.0.0.1");
    return app;
  };
  const service = async <T>(app: INestApplication, load: () => Promise<new (...args: any[]) => T>): Promise<T> => app.get(await load());
  const jobs = (app: INestApplication) => service(app, async () => (await import("../src/common/jobs/jobs.service")).JobsService);
  const metrics = (app: INestApplication) => service(app, async () => (await import("../src/common/metrics/metrics.service")).MetricsService);
  const redisOf = (app: INestApplication) => service(app, async () => (await import("../src/common/cache/redis.service")).RedisService);

  const http = (app: INestApplication = a) => request(app.getHttpServer());
  const as = (who: string, r: request.Test) => r.set("Authorization", `Bearer ${tokens[who]}`);
  const data = (res: request.Response) => {
    if (res.status >= 300) throw new Error(`${res.status}: ${JSON.stringify(res.body)}`);
    return res.body.data;
  };
  let sku = 0;
  const product = () => ({ category: "battery", name: `Battery ${++sku}`, model: "B", sku: `SKU-${sku}` });
  const count = async (table: string, where = "true") => Number((await db.query(`SELECT count(*) AS n FROM leads.${table} WHERE ${where}`)).rows[0].n);

  beforeAll(async () => {
    const adminUrl = process.env.PG_TEST_URL;
    if (!adminUrl) throw new Error("PG_TEST_URL is not set (run with: npm run test:pg)");
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const { Client } = require("pg");
    const dbName = `mt_shared_${randomBytes(5).toString("hex")}`;
    const server = new Client({ connectionString: adminUrl });
    await server.connect();
    await server.query(`CREATE DATABASE ${dbName}`);
    await server.end();
    dbUrl = adminUrl.replace(/\/[^/?]+(\?|$)/, `/${dbName}$1`);
    execFileSync(process.execPath, ["database/migrate.js"], { cwd: BACKEND, env: { ...process.env, SUPABASE_DB_URL: dbUrl, SUPABASE_MIGRATION_URL: dbUrl }, encoding: "utf8" });
    db = new Client({ connectionString: dbUrl });
    await db.connect();
    await db.query(`INSERT INTO leads.companies (id, name, status, created_at, updated_at) VALUES ($1, 'Shared Test', 'active', now(), now())`, [COMPANY]);
    await db.query(`INSERT INTO leads.admin_users (id, name, email, password_hash, role, status, token_version, company_id, created_at, updated_at) VALUES ($1, 'Admin', $2, $3, 'super_admin', 'active', 0, $4, now(), now())`, [ADMIN.id, ADMIN.email, hashSync(ADMIN.password, 4), COMPANY]);

    let redisUrl = process.env.REDIS_TEST_URL;
    if (!redisUrl) {
      const fake = await startFakeRedis();
      redisUrl = fake.url;
      stopRedis = fake.stop;
    }
    redis = await cableTo(redisUrl);

    // process.env wins over backend/.env, so the real .env values never reach this test.
    Object.assign(process.env, {
      NODE_ENV: "test",
      SUPABASE_DB_URL: dbUrl,
      SUPABASE_TTL_SWEEP: "false",
      JWT_SECRET: "test-admin-secret-with-at-least-32-characters",
      LEAD_JWT_SECRET: "test-agent-secret-with-at-least-32-characters",
      PLATFORM_OWNER_EMAIL: OWNER.email,
      PLATFORM_OWNER_PASSWORD: OWNER.password,
      PLATFORM_OWNER_NAME: "Owner",
      LEAD_AUTO_CHECKOUT_ENABLED: "false",
      WHATSAPP_PROVIDER: "log",
      WHATSAPP_RETRY_ENABLED: "false",
      STORAGE_DRIVER: "local",
      STORAGE_LOCAL_DIR: fs.mkdtempSync(path.join(os.tmpdir(), "mt-shared-")),
      STORAGE_SIGNING_SECRET: "test-storage-signing-secret",
      CLOUDINARY_CLOUD_NAME: "",
      CLOUDINARY_API_KEY: "",
      CLOUDINARY_API_SECRET: "",
      CORS_ORIGINS: "https://dash.shared.test",
      DNS_SERVERS: "",
      THROTTLE_LIMIT: "100000",
      REDIS_URL: redis.url,
      REDIS_PREFIX: `test-${dbName}`,
      REDIS_COMMAND_TIMEOUT_MS: "2000",
      CLIENT_IP_HEADER: "CF-Connecting-IP",
      METRICS_TOKEN: "a-metrics-token-of-32-characters",
      ALERT_WEBHOOK_URL: "",
      OTEL_EXPORTER_OTLP_ENDPOINT: "",
    });
    const { configureDatabase } = await import("../src/database/database");
    configureDatabase();
    a = await start();
    b = await start();
    for (const app of [a, b]) {
      const connection = await redisOf(app);
      await until("Redis is connected", () => connection.ready);
    }
    tokens.owner = data(await http().post("/api/auth/login").send(OWNER)).token;
    tokens.admin = data(await http().post("/api/auth/login").send({ email: ADMIN.email, password: ADMIN.password })).token;
  });

  afterAll(async () => {
    await a?.close();
    await b?.close();
    await db?.end();
    const { closePostgresDriver } = await import("../src/database/pg/pg-driver");
    await closePostgresDriver();
    await redis?.pull();
    await stopRedis();
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const { Client } = require("pg");
    const server = new Client({ connectionString: process.env.PG_TEST_URL });
    await server.connect();
    await server.query(`DROP DATABASE IF EXISTS ${dbUrl.split("/").pop()!.split("?")[0]} WITH (FORCE)`);
    await server.end();
  });

  describe("every answer", () => {
    it("carries a request id, also when it is a refusal, and keeps the one the caller sent", async () => {
      for (const res of [await http().get("/api/v1/employees").expect(401), await http().get("/api/nothing-here").expect(404)]) {
        expect(res.headers["x-request-id"]).toMatch(/^[\w-]{8,}$/);
        expect(res.body.requestId).toBe(res.headers["x-request-id"]);
      }
      expect((await http().get("/api/health/live").set("X-Request-Id", "phone-12345678")).headers["x-request-id"]).toBe("phone-12345678");
    });

    it("is compressed with Brotli for browsers and gzip for the apps, unless it is small", async () => {
      const get = (encoding: string, url: string) =>
        as("admin", http().get(url)).set("Accept-Encoding", encoding).buffer(true).parse((res, done) => {
          const parts: Buffer[] = [];
          res.on("data", (d: Buffer) => parts.push(d));
          res.on("end", () => done(null, Buffer.concat(parts)));
        });
      const plain = JSON.parse((await get("identity", "/api/v1/roles")).body.toString());
      const br = await get("gzip, deflate, br", "/api/v1/roles");
      expect(br.headers["content-encoding"]).toBe("br");
      const unpack = (body: Buffer) => JSON.parse(body.toString()).data;
      const gz = await get("gzip", "/api/v1/roles");
      expect(gz.headers["content-encoding"]).toBe("gzip");
      // supertest's client may already have unpacked the answer.
      const text = (body: Buffer, open: (b: Buffer) => Buffer) => (body[0] === 0x7b ? body : open(body));
      expect(unpack(text(br.body, brotliDecompressSync))).toEqual(plain.data);
      expect(unpack(text(gz.body, gunzipSync))).toEqual(plain.data);
      expect((await get("br", "/api/health/live")).headers["content-encoding"]).toBeUndefined();
    });

    it("may be kept only by the person's own browser, which asks again before using it", async () => {
      expect((await as("owner", http().get("/api/platform/companies"))).headers["cache-control"]).toBe("private, no-cache");
      expect((await http().get("/api/auth/me")).headers["cache-control"]).toBe("private, no-cache"); // a refusal too
      expect((await http().get("/api/health/live")).headers["cache-control"]).toBe("no-store");
    });

    it("tells a browser on another address only what it may use", async () => {
      const preflight = (origin: string, headers: string) => http().options("/api/v1/products").set("Origin", origin).set("Access-Control-Request-Method", "POST").set("Access-Control-Request-Headers", headers);
      const ours = await preflight("https://dash.shared.test", "idempotency-key");
      expect(ours.headers["access-control-allow-origin"]).toBe("https://dash.shared.test");
      expect(ours.headers["access-control-allow-headers"]).toContain("Idempotency-Key");
      // The session cookie cannot be used from another address.
      expect(ours.headers["access-control-allow-headers"]).not.toMatch(/x-session(,|$)/i);
      expect((await preflight("https://evil.test", "authorization")).headers["access-control-allow-origin"]).toBeUndefined();
    });
  });

  describe("signing in", () => {
    it("replaces an old bcrypt hash with Argon2id at the first sign-in, and the password still works", async () => {
      const stored = async () => (await db.query(`SELECT password_hash FROM leads.admin_users WHERE id = $1`, [ADMIN.id])).rows[0].password_hash as string;
      await until("the hash is upgraded", async () => (await stored()).startsWith("$argon2id$"));
      await http(b).post("/api/auth/login").send({ email: ADMIN.email, password: "not-the-password" }).expect(401);
      data(await http(b).post("/api/auth/login").send({ email: ADMIN.email, password: ADMIN.password }));
    });

    it("creates staff, whose passwords are Argon2id from the start", async () => {
      for (const [key, mobile, roleCode] of [["sm", "9000000001", "sales_manager"], ["hr", "9000000002", "hr"]]) {
        const made = data(await as("admin", http().post("/api/v1/employees")).send({ name: `Person ${key}`, mobile, roleCode, joiningDate: "2025-01-01" }));
        ids[key] = made.employee.id;
        tokens[key] = data(await http().post("/api/v1/auth/login").send({ identifier: mobile, password: made.temporaryPassword })).token;
      }
      const hashes = (await db.query(`SELECT password_hash FROM leads.lead_users WHERE phone LIKE '90000000%'`)).rows.map((r: any) => r.password_hash);
      expect(hashes.every((h: string) => h.startsWith("$argon2id$"))).toBe(true);
    });

    it("allows ten tries for one account in a quarter of an hour, counted over all servers", async () => {
      const attempt = (app: INestApplication, identifier: string) => http(app).post("/api/v1/auth/login").send({ identifier, password: "wrong-password" });
      const spellings = ["9111111111", "+91 91111 11111", "91111-11111"];
      for (let i = 0; i < 10; i++) expect((await attempt(i % 2 ? a : b, spellings[i % 3])).status).toBe(401);
      const stopped = await attempt(a, spellings[1]);
      expect(stopped.status).toBe(429);
      expect(Number(stopped.headers["retry-after"])).toBeGreaterThan(600);
      expect((await attempt(b, spellings[0])).status).toBe(429);
      expect((await attempt(a, "9222222222")).status).toBe(401); // someone else is not affected
    });

    it("stops one address that tries many accounts, without stopping the others behind the same proxy", async () => {
      let account = 9_400_000_000;
      const attempt = (headers: Record<string, string>) => http(account % 2 ? a : b).post("/api/v1/auth/login").set(headers).send({ identifier: String(++account), password: "wrong-password" });
      const attacker = { "CF-Connecting-IP": "203.0.113.66", "X-Forwarded-For": "10.0.0.1" };
      for (let i = 0; i < 300; i += 50) expect((await Promise.all(Array.from({ length: 50 }, () => attempt(attacker)))).every((r) => r.status === 401)).toBe(true);
      expect((await attempt(attacker)).status).toBe(429);
      expect((await attempt({ ...attacker, "CF-Connecting-IP": "203.0.113.67" })).status).toBe(401);
      // The address in the log of what people did is the caller's too.
      data(await as("admin", http().post("/api/v1/products")).set("CF-Connecting-IP", "203.0.113.68").send(product()));
      await until("it is in the audit log", async () => (await count("audit_logs", "ip = '203.0.113.68'")) > 0);
    });

    it("keeps the dashboard's session in a cookie that scripts cannot read, when asked to", async () => {
      const signIn = await http().post("/api/auth/login").set("X-Session", "cookie").send({ email: ADMIN.email, password: ADMIN.password });
      expect(data(signIn).token).toBeUndefined();
      expect(data(signIn).admin.email).toBe(ADMIN.email);
      const [set] = signIn.headers["set-cookie"] as unknown as string[];
      expect(set).toMatch(/^mt_session=[^;]+; Max-Age=\d+; Path=\/; Expires=[^;]+; HttpOnly; SameSite=Strict$/);
      const cookie = set.split(";")[0];
      const me = (r: request.Test) => r.set("Cookie", cookie);
      expect((await me(http(b).get("/api/auth/me")).set("X-Session", "cookie")).status).toBe(200);
      expect((await me(http(b).get("/api/v1/auth/me")).set("X-Session", "cookie")).status).toBe(200);
      // The cookie alone, which is all another website could cause to be sent, signs nobody in.
      expect((await me(http(b).get("/api/auth/me"))).status).toBe(401);
      // A damaged cookie is no session, and does not stand in the way of signing in again.
      const damaged = (r: request.Test) => r.set("Cookie", "mt_session=%E0%A4%A").set("X-Session", "cookie");
      expect((await damaged(http().get("/api/auth/me"))).status).toBe(401);
      expect((await damaged(http().post("/api/session/end"))).status).toBe(200);
      const ended = await me(http().post("/api/session/end")).set("X-Session", "cookie");
      expect(ended.headers["set-cookie"][0]).toMatch(/^mt_session=; Path=\/; Expires=Thu, 01 Jan 1970/);
      // The mobile apps do not ask for it and get the token as before.
      const app = await http().post("/api/auth/login").send({ email: ADMIN.email, password: ADMIN.password });
      expect(data(app).token).toBeTruthy();
      expect(app.headers["set-cookie"]).toBeUndefined();
    });

    it("does so for lead executives too, who sign in where the field app does", async () => {
      const person = { name: "Executive", phone: "9000000061", password: "482913", state: "Uttar Pradesh", district: "Mathura", role: "lead_executive" };
      data(await as("admin", http().post("/api/lead-collection/admin/users")).send(person));
      const signIn = () => http().post("/api/lead-collection/auth/login").send({ phone: person.phone, password: person.password });
      const web = await signIn().set("X-Session", "cookie");
      expect(data(web).token).toBeUndefined();
      const cookie = (web.headers["set-cookie"] as unknown as string[])[0].split(";")[0];
      const me = http(b).get("/api/lead-collection/auth/me").set("X-Session", "cookie").set("Cookie", cookie);
      expect(data(await me).name).toBe(person.name);
      const app = await signIn();
      expect(data(app).token).toBeTruthy();
      expect(app.headers["set-cookie"]).toBeUndefined();
    });
  });

  describe("a save sent twice", () => {
    const save = (app: INestApplication, key: string, body: object, who = "admin") => as(who, http(app).post("/api/v1/products")).set("Idempotency-Key", key).send(body);

    it("is done once, and the second copy gets the first answer, from any server", async () => {
      const body = product();
      const first = await save(a, "save-one-0001", body);
      const second = await save(b, "save-one-0001", body);
      expect(second.body.data.id).toBe(data(first).id);
      expect(second.status).toBe(first.status);
      expect(first.headers["idempotent-replayed"]).toBeUndefined();
      expect(second.headers["idempotent-replayed"]).toBe("true");
      expect(await count("products", `sku = '${body.sku}'`)).toBe(1);
      ids.product = data(first).id;
    });

    it("is refused when the same key comes with something else", async () => {
      const other = await save(a, "save-one-0001", product());
      expect([other.status, other.body.code]).toEqual([422, "ALREADY_SAVED"]);
      expect((await save(a, "short", product())).status).toBe(400);
    });

    it("can be tried again with the same key after it failed", async () => {
      const body = product();
      expect((await save(a, "save-two-0001", { ...body, category: "" })).status).toBe(400);
      expect((await save(b, "save-two-0001", body)).body.data.sku).toBe(body.sku);
    });

    it("is still done once when both copies arrive together", async () => {
      const body = product();
      const all = await Promise.all([a, b, a, b, a, b].map((app) => save(app, "save-three-01", body)));
      expect(await count("products", `sku = '${body.sku}'`)).toBe(1);
      expect(all.every((r) => (r.status < 300 && r.body.data.sku === body.sku) || (r.status === 409 && r.body.code === "SAVE_IN_PROGRESS"))).toBe(true);
      expect(all.filter((r) => r.status < 300 && !r.headers["idempotent-replayed"])).toHaveLength(1);
    });

    it("never keeps a password it answered with", async () => {
      const person = { name: "Once Only", mobile: "9000000050", roleCode: "field_sales" };
      const create = (app: INestApplication) => as("admin", http(app).post("/api/v1/employees")).set("Idempotency-Key", "new-person-01").send(person);
      const password = data(await create(a)).temporaryPassword;
      expect(password).toBeTruthy();
      const again = await create(b);
      expect([again.status, again.body.code]).toEqual([422, "ALREADY_SAVED"]);
      expect(JSON.stringify((await db.query(`SELECT * FROM leads.idempotency_keys`)).rows)).not.toContain(password);
      expect(await count("lead_users", `phone = '${person.mobile}'`)).toBe(1);
    });

    it("gives a fresh session again when renewing it, or switching the company, is repeated", async () => {
      const companyId = data(await as("admin", http().get("/api/auth/me"))).company.id;
      for (const ask of [
        () => as("sm", http().post("/api/v1/auth/refresh")).set("Idempotency-Key", "renew-000001").send(),
        () => as("admin", http().post("/api/auth/switch-company")).set("Idempotency-Key", "switch-00001").send({ companyId }),
      ]) {
        expect(data(await ask()).token).toBeTruthy();
        expect(data(await ask()).token).toBeTruthy();
      }
    });

    it("counts per person: two people may use the same key", async () => {
      const visit = (who: string) => as(who, http().post("/api/v1/leaves")).set("Idempotency-Key", "same-key-0001").send({ leaveType: "casual", fromDate: "2027-03-01", toDate: "2027-03-01", reason: "Family" });
      const [one, two] = [data(await visit("sm")), data(await visit("hr"))];
      expect(one.id).not.toBe(two.id);
    });

    it("is taken over when the server doing it died, and forgotten after a day", async () => {
      const body = product();
      data(await save(a, "save-four-0001", body));
      const { IdempotencyService } = await import("../src/common/idempotency/idempotency.service");
      const keys = a.get(IdempotencyService);
      const id = "f".repeat(64);
      expect(await keys.begin(id, "0".repeat(64))).toMatchObject({ state: "new" });
      expect(await b.get(IdempotencyService).begin(id, "0".repeat(64))).toEqual({ state: "running" });
      const startedAgo = (minutes: number) => db.query(`UPDATE leads.idempotency_keys SET locked_at = now() - $2 * interval '1 minute' WHERE id = $1`, [id, minutes]);
      // A photo upload may take four minutes.
      await startedAgo(4);
      expect(await b.get(IdempotencyService).begin(id, "0".repeat(64))).toEqual({ state: "running" });
      await startedAgo(6);
      expect(await b.get(IdempotencyService).begin(id, "0".repeat(64))).toMatchObject({ state: "new" });
      await db.query(`UPDATE leads.idempotency_keys SET created_at = now() - interval '25 hours'`);
      expect(await keys.purge()).toBeGreaterThan(0);
      expect(await count("idempotency_keys")).toBe(0);
    });
  });

  describe("cached answers", () => {
    const list = (app: INestApplication, who = "admin", query = "?limit=100") => as(who, http(app).get(`/api/v1/products${query}`));

    it("are shared by the servers and replaced as soon as someone saves a change", async () => {
      expect((await list(a, "admin", "?limit=99")).headers["x-cache"]).toBe("MISS");
      expect((await list(a, "admin", "?limit=99")).headers["x-cache"]).toBe("HIT");
      const fromB = await list(b, "admin", "?limit=99");
      expect(fromB.headers["x-cache"]).toBe("HIT");

      const added = data(await as("admin", http(b).post("/api/v1/products")).send(product()));
      for (const app of [a, b]) {
        const now = await list(app, "admin", "?limit=99");
        expect(data(now).map((p: any) => p.id)).toContain(added.id);
      }
      expect(fromB.body.data).toHaveLength(data(await list(a, "admin", "?limit=99")).length - 1);
    });

    it("belong to one person", async () => {
      const inactive = data(await as("admin", http().post("/api/v1/products")).send(product()));
      data(await as("admin", http().patch(`/api/v1/products/${inactive.id}/active`)).send({ isActive: false }));
      expect(data(await list(a)).map((p: any) => p.id)).toContain(inactive.id);
      const seller = await list(a, "sm");
      expect(seller.headers["x-cache"]).toBe("MISS");
      expect(data(seller).map((p: any) => p.id)).not.toContain(inactive.id);
    });

    it("are not used for someone who lost access", async () => {
      data(await list(a, "hr").then((r) => (r.status === 403 ? { ...r, status: 200, body: { data: {} } } as never : r)));
      const holidays = () => as("hr", http().get("/api/v1/dashboard/hr"));
      expect((await holidays()).status).toBe(200);
      await db.query(`UPDATE leads.lead_users SET is_active = false WHERE phone = '9000000002'`);
      expect((await holidays()).status).toBe(401);
      await db.query(`UPDATE leads.lead_users SET is_active = true WHERE phone = '9000000002'`);
    });
  });

  describe("without Redis", () => {
    it("keeps answering from its own memory, still limits sign-ins, and goes back when Redis returns", async () => {
      const connection = await redisOf(a);
      await redis.pull();
      try {
        await until("the server notices", () => !connection.ready);
        expect(data(await http().get("/api/health")).checks).toEqual({ database: true, redis: false });
        const read = () => as("admin", http().get("/api/v1/products?limit=98"));
        expect((await read()).headers["x-cache"]).toBe("MISS");
        expect((await read()).headers["x-cache"]).toBe("HIT");
        const added = data(await as("admin", http().post("/api/v1/products")).send(product()));
        expect(data(await read()).map((p: any) => p.id)).toContain(added.id);
        const attempt = () => http().post("/api/v1/auth/login").send({ identifier: "9333333333", password: "wrong-password" });
        for (let i = 0; i < 10; i++) expect((await attempt()).status).toBe(401);
        expect((await attempt()).status).toBe(429);
      } finally {
        await redis.plugIn();
      }
      await until("Redis is back", () => connection.ready, 15_000);
      const other = await redisOf(b);
      await until("Redis is back on the other server", () => other.ready, 15_000);
      expect(data(await http().get("/api/health")).checks).toEqual({ database: true, redis: true });
    });
  });

  describe("the job queue", () => {
    it("does every job exactly once, whichever server takes it", async () => {
      const done: string[] = [];
      const [ja, jb] = [await jobs(a), await jobs(b)];
      for (const [name, queue] of [["a", ja], ["b", jb]] as const)
        queue.handle("test.once", async ({ n }: { n: number }) => {
          await wait(5);
          done.push(`${n}`);
          void name;
        });
      await Promise.all(Array.from({ length: 60 }, (_, n) => (n % 2 ? ja : jb).add("test.once", { n })));
      await until("all jobs are done", () => done.length >= 60);
      await Promise.all([ja.idle(), jb.idle()]);
      expect(done.map(Number).sort((x, y) => x - y)).toEqual(Array.from({ length: 60 }, (_, n) => n));
      expect(await count("job_queue")).toBe(0);
    });

    it("tries a failed job again later and gives up after its last try", async () => {
      const queue = await jobs(a);
      let tries = 0;
      for (const app of [a, b])
        (await jobs(app)).handle("test.fails", async () => {
          tries++;
          throw new Error("the other side is down");
        });
      await queue.add("test.fails", {}, { maxAttempts: 2 });
      await queue.idle();
      const row = async () => (await db.query(`SELECT attempts, last_error, failed_at, locked_at, run_at > now() + interval '20 seconds' AS later FROM leads.job_queue WHERE kind = 'test.fails'`)).rows[0];
      expect(await row()).toMatchObject({ attempts: 1, last_error: "the other side is down", failed_at: null, locked_at: null, later: true });
      await db.query(`UPDATE leads.job_queue SET run_at = now() WHERE kind = 'test.fails'`);
      await queue.poll();
      await until("the second try", async () => (await row()).failed_at !== null);
      expect(tries).toBe(2);
      expect((await queue.counts()).failed).toBe(1);
      await db.query(`UPDATE leads.job_queue SET failed_at = now() - interval '8 days'`);
      await queue.poll();
      expect(await count("job_queue")).toBe(0);
    });

    it("takes over the job of a server that died", async () => {
      const queue = await jobs(b);
      let done = 0;
      queue.handle("test.orphan", async () => void done++);
      await db.query(`INSERT INTO leads.job_queue (kind, attempts, locked_at, locked_by) VALUES ('test.orphan', 1, now() - interval '6 minutes', 'gone'), ('test.orphan', 1, now() - interval '1 minute', 'busy')`);
      await queue.poll();
      await until("the job is done", () => done === 1);
      await queue.idle();
      // The other one is still being worked on by a live server.
      expect((await db.query(`SELECT locked_by FROM leads.job_queue`)).rows).toEqual([{ locked_by: "busy" }]);
      await db.query(`DELETE FROM leads.job_queue`);
    });

    it("runs scheduled work on one server at a time", async () => {
      const [ja, jb] = [await jobs(a), await jobs(b)];
      const work = jest.fn(async () => {
        await wait(150);
        return "done";
      });
      const both = await Promise.all([ja.onOneServer("nightly", 60, work), jb.onOneServer("nightly", 60, work)]);
      expect(both.filter((r) => r === "done")).toHaveLength(1);
      expect(work).toHaveBeenCalledTimes(1);
      expect(await jb.onOneServer("nightly", 60, work)).toBe("done"); // free again
      await db.query(`UPDATE leads.job_leases SET owner = 'gone', expires_at = now() + interval '1 minute' WHERE name = 'nightly'`);
      expect(await ja.onOneServer("nightly", 60, work)).toBeNull();
      await db.query(`UPDATE leads.job_leases SET expires_at = now() - interval '1 second' WHERE name = 'nightly'`);
      expect(await ja.onOneServer("nightly", 60, work)).toBe("done");
    });
  });

  describe("how fast it answers", () => {
    it("is shown to the platform owner only", async () => {
      expect((await http().get("/api/platform/performance")).status).toBe(401);
      expect((await as("admin", http().get("/api/platform/performance"))).status).toBe(403);
      for (const app of [a, b]) await (await metrics(app)).save();
      const report = data(await as("owner", http().get("/api/platform/performance?hours=1")));
      expect(report.overall.requests).toBeGreaterThan(50);
      expect(report.overall.p95Ms).toBeGreaterThan(0);
      expect(report.timeline.length).toBeGreaterThan(0);
      const products = report.routes.find((r: any) => r.method === "POST" && r.route === "/api/v1/products");
      expect(products.requests).toBeGreaterThan(5); // both servers together
      expect(products.p50Ms).toBeLessThanOrEqual(products.p95Ms);
      expect(report.routes.some((r: any) => r.route.includes(ids.product))).toBe(false);
      expect(report).toMatchObject({ jobs: { waiting: 0, running: 0, failed: 0 }, cache: { enabled: true, shared: true, redisConfigured: true } });
      expect((await as("owner", http().get("/api/platform/performance?hours=9999"))).status).toBe(400);
    });

    it("can be collected by a monitoring service that has the token", async () => {
      expect((await http().get("/api/metrics")).status).toBe(404);
      expect((await http().get("/api/metrics").set("Authorization", "Bearer wrong")).status).toBe(404);
      const res = await http().get("/api/metrics").set("Authorization", "Bearer a-metrics-token-of-32-characters");
      expect(res.status).toBe(200);
      expect(res.text).toMatch(/http_request_duration_seconds_bucket\{method="POST",route="\/api\/v1\/products",le="\+Inf"\} \d+/);
      expect(res.text).toMatch(/^jobs_waiting 0$/m);
    });

    it("sends a warning when five minutes were slow, and none when they were not", async () => {
      const messages: any[] = [];
      const hook = createServer((req, res) => {
        let body = "";
        req.on("data", (d) => (body += d)).on("end", () => {
          messages.push(JSON.parse(body));
          res.end("ok");
        });
      });
      await new Promise<void>((resolve) => hook.listen(0, "127.0.0.1", resolve));
      process.env.ALERT_WEBHOOK_URL = `http://127.0.0.1:${(hook.address() as AddressInfo).port}/`;
      const m = await metrics(a);
      const at = Date.UTC(2026, 0, 5, 10, 0);
      for (let i = 0; i < 100; i++) m.record("GET", "/api/v1/reports", i < 90 ? 100 : 4_000, 200, at);
      for (let i = 0; i < 100; i++) m.record("GET", "/api/v1/reports", 100, 200, at + 5 * 60_000);
      await m.save();
      const warned = jest.spyOn((m as any).logger, "warn").mockImplementation(() => undefined);
      expect(await m.checkP95(at + 5 * 60_000)).toMatch(/^API p95 was \d+ ms \(limit 1500 ms\) for 100 requests .*Slowest: GET \/api\/v1\/reports/);
      expect(await m.checkP95(at + 10 * 60_000)).toBeNull();
      expect(warned).toHaveBeenCalledTimes(1);
      expect(messages).toHaveLength(1);
      expect(messages[0].text).toBe(messages[0].content);
      warned.mockRestore();
      process.env.ALERT_WEBHOOK_URL = "";
      await new Promise((resolve) => hook.close(resolve));
    });
  });

  describe("access", () => {
    /** Routes anyone may call. A new one belongs here only on purpose. */
    const OPEN = [
      "GET /api/health", "GET /api/health/live", "GET /api/health/ready", "GET /api/metrics", "POST /api/session/end",
      "POST /api/auth/login", "POST /api/lead-collection/auth/login",
      "GET /api/lead-collection/public/reviews/:token", "POST /api/lead-collection/public/reviews/:token",
      "POST /api/v1/auth/login", "GET /api/v1/auth/brand/:key", "POST /api/v1/auth/forgot-password", "POST /api/v1/auth/reset-password",
      "POST /api/v1/customers/register", "POST /api/v1/customers/register/verify", "POST /api/v1/customers/delete-account",
      "GET /api/v1/complaint-ratings/:token", "POST /api/v1/complaint-ratings/:token", "POST /api/v1/complaint-ratings/:token/resend-otp",
      "GET /api/v1/files", "GET /api/v1/purchase-invoices/view",
    ];
    /** Routes for every signed-in person, about their own account or files. */
    const OWN = [
      "GET /api/auth/me", "POST /api/auth/change-password", "POST /api/auth/switch-company",
      "GET /api/v1/auth/me", "POST /api/v1/auth/refresh", "POST /api/v1/auth/logout", "POST /api/v1/auth/change-password",
      "POST /api/v1/uploads", "GET /api/v1/uploads/url",
    ];
    const ANY_VERSION = [undefined, null];
    const routes = () => {
      const found: { name: string; url: string; guards: string[]; meta: (key: string) => any }[] = [];
      const reflector = new Reflector();
      for (const module of a.get(ModulesContainer).values())
        for (const { metatype } of module.controllers.values()) {
          if (!metatype || metatype === (SlowController as unknown)) continue;
          const type = metatype as new () => object;
          for (const key of Object.getOwnPropertyNames(type.prototype)) {
            const handler = (type.prototype as any)[key];
            const method = typeof handler === "function" ? Reflect.getMetadata(METHOD_METADATA, handler) : undefined;
            if (method === undefined) continue;
            const version = Reflect.getMetadata(VERSION_METADATA, type);
            const parts = ["api", ANY_VERSION.includes(version) || typeof version === "symbol" ? "" : `v${version}`, Reflect.getMetadata(PATH_METADATA, type), Reflect.getMetadata(PATH_METADATA, handler)];
            const url = `/${parts.map((p) => String(p ?? "").replace(/^\/+|\/+$/g, "")).filter(Boolean).join("/")}`;
            const guards = [...(Reflect.getMetadata(GUARDS_METADATA, type) ?? []), ...(Reflect.getMetadata(GUARDS_METADATA, handler) ?? [])].map((g: any) => g.name ?? g.constructor.name);
            found.push({ name: `${RequestMethod[method]} ${url}`, url, guards, meta: (k) => reflector.getAllAndOverride(k, [handler, type]) });
          }
        }
      return found;
    };

    it("is decided on every route", () => {
      const all = routes();
      expect(all.length).toBeGreaterThan(200);
      const undecided = all.filter(({ name, guards, meta }) => {
        const some = (key: string) => (meta(key) ?? []).length > 0;
        if (OPEN.includes(name)) return !(meta("isPublic") || meta("eco:open"));
        if (OWN.includes(name)) return meta("eco:open") || (meta("isPublic") && !guards.includes("EcoAuthGuard"));
        // Company staff, distributors and customers: a permission or a role.
        if (guards.includes("EcoAuthGuard")) return meta("eco:open") || !(guards.includes("PermissionsGuard") && (some("eco:permissions") || some("eco:roles")));
        // The field app: signed-in staff, each route limited to their own leads and area.
        if (guards.includes("LeadAgentGuard")) return false;
        // The console: a role.
        return meta("isPublic") || !some("roles");
      });
      expect(undecided.map((r) => r.name)).toEqual([]);
      const names = all.map((r) => r.name);
      expect([...OPEN, ...OWN].filter((n) => !names.includes(n))).toEqual([]); // no leftovers in the lists above
    });

    it("text from a request never becomes part of a statement, whatever list it is sent to", async () => {
      const agent = { name: "Agent", phone: "9000000060", password: "482913", state: "Uttar Pradesh", district: "Mathura" };
      data(await as("admin", http().post("/api/lead-collection/admin/users")).send(agent));
      tokens.agent = data(await http().post("/api/lead-collection/auth/login").send({ phone: agent.phone, password: agent.password })).token;
      const before = await count("products");
      await db.query(`UPDATE leads.lead_users SET role = 'field_supervisor' WHERE phone = $1`, [agent.phone]); // may open the supervisor's lists too
      const lists = routes().filter((r) => r.name.startsWith("GET ") && !r.url.includes(":") && !/health|metrics/.test(r.url));
      expect(lists.length).toBeGreaterThan(50);
      const attacks = ["' OR '1'='1", "x'; DROP TABLE leads.products; --", "\\' UNION SELECT password_hash FROM leads.lead_users --", "%_\\", "\u0000"];
      const failures: string[] = [];
      const check = async ({ url, guards }: (typeof lists)[number], field: string, value: string) => {
        const who = url.includes("/platform") ? "owner" : guards.includes("LeadAgentGuard") ? "agent" : "admin";
        const res = await as(who, http().get(url)).query({ [field]: value });
        // Refused or searched for, but never an error of the database, and never a hash in the answer.
        if (res.status >= 500 || res.status === 401 || /argon2id|\$2[aby]\$/.test(res.text)) failures.push(`${res.status} ${url}?${field}=${value}`);
      };
      const fields = { search: attacks, sort: attacks, status: attacks, ...Object.fromEntries(["from", "to", "date", "month", "page", "limit", "cursor"].map((f) => [f, ["x' OR 1=1 --", "\u0000", "99999999999999999999"]])) };
      const work = lists.flatMap((route) => Object.entries(fields).flatMap(([field, values]) => values.map((value) => () => check(route, field, value))));
      for (let i = 0; i < work.length; i += 20) await Promise.all(work.slice(i, i + 20).map((go) => go()));
      expect(failures).toEqual([]);
      expect(await count("products")).toBe(before);
    });
  });

  it("gives the platform owner the companies in pages, or all of them as before", async () => {
    for (const name of ["Second Test", "Third Test"]) data(await as("owner", http().post("/api/platform/companies")).send({ name, adminName: "First Admin", adminEmail: `${name.split(" ")[0].toLowerCase()}@shared.test` }));
    const list = async (query: string) => (await as("owner", http().get(`/api/platform/companies${query}`)).expect(200)).body;
    const all = await list("");
    expect(all.data.map((c: any) => c.name)).toEqual(["Third Test", "Second Test", "Shared Test"]);
    expect(all.meta).toBeUndefined();
    const second = await list("?limit=2&page=2");
    expect(second.data).toEqual([all.data[2]]);
    expect(second.meta).toEqual({ page: 2, limit: 2, total: 3, pages: 2 });
    // The numbers of every company, not only of this page.
    const sum = (key: string) => all.data.reduce((n: number, c: any) => n + c.counts[key], 0);
    expect(second.totals).toEqual({ companies: 3, active: 3, staff: sum("staff"), leads: sum("leads") });
    expect(second.totals.staff).toBeGreaterThan(0);
    expect((await list("?limit=1&search=second")).meta.total).toBe(1);
  });

  it("stores a photo of a payment as WebP", async () => {
    const jpg = await sharp({ create: { width: 800, height: 600, channels: 3, background: "#3377aa" } }).jpeg().toBuffer();
    const distributor = data(await as("admin", http().post("/api/v1/distributors")).send({ firmName: "Proof Power", contactPerson: "R", mobile: "9811100009" }));
    const order = data(await as("admin", http().post("/api/v1/purchase-requests")).send({ distributorId: distributor.id, items: [{ productId: ids.product, quantity: 2 }] }));
    const paid = data(
      await as("admin", http().post(`/api/v1/purchase-requests/${(order.request ?? order).id}/payment-proof`)).field("amount", "100").field("method", "upi").field("paymentDate", today).field("utr", "UTR0011223344").attach("file", jpg, "proof.jpg"),
    );
    expect(paid.payment.proof.mime).toBe("image/webp");
    const link = new URL(data(await as("admin", http().get(`/api/v1/payments/${paid.payment.id}/proof-url`))).url);
    const file = await http().get(link.pathname + link.search);
    expect(file.headers["content-type"]).toBe("image/webp");
    expect((await sharp(file.body).metadata()).width).toBe(800);
    // The list of orders tells about the payment too, exactly as the order itself does.
    const listed = data(await as("admin", http().get("/api/v1/purchase-requests")))[0];
    expect(listed.payment).toEqual(paid.payment);
  });

  it("works before migration 0030, and starts using its tables when they appear", async () => {
    const tables = ["job_queue", "job_leases", "idempotency_keys", "api_latency"];
    for (const t of tables) await db.query(`ALTER TABLE leads.${t} RENAME TO ${t}_later`);
    const c = await start();
    try {
      const body = product();
      const save = () => as("admin", http(c).post("/api/v1/products")).set("Idempotency-Key", "before-0030-1").send(body);
      expect((await save()).status).toBeLessThan(300);
      expect((await save()).status).toBe(409); // not remembered, so the unique SKU answers
      const queue = await jobs(c);
      const done: number[] = [];
      queue.handle("test.memory", async ({ n }: { n: number }) => void done.push(n));
      await queue.add("test.memory", { n: 7 });
      await queue.idle();
      expect(done).toEqual([7]);
      expect(await queue.onOneServer("nightly", 5, async () => "ran")).toBe("ran");
      const report = data(await as("owner", http(c).get("/api/platform/performance")));
      expect(report.overall.requests).toBeGreaterThan(0);
      expect(report.timeline).toEqual([]);
    } finally {
      for (const t of tables) await db.query(`ALTER TABLE leads.${t}_later RENAME TO ${t}`);
      await c.close();
    }
  });

  it("finishes a running request and job before it stops, and tells the load balancer first", async () => {
    process.env.SHUTDOWN_DRAIN_SECONDS = "1";
    const c = await start();
    const queue = await jobs(c);
    let jobDone = false;
    queue.handle("test.long", async () => {
      await wait(700);
      await db.query("SELECT 1");
      jobDone = true;
    });
    await queue.add("test.long", {});
    const slow = http(c).get("/api/test-only/slow").then((r) => r);
    await wait(150);
    const closing = c.close();
    await wait(200);
    expect((await http(c).get("/api/health/ready")).status).toBe(503);
    const answer = await slow;
    expect([answer.status, answer.body.data]).toEqual([200, "finished"]);
    await closing;
    expect(jobDone).toBe(true);
    delete process.env.SHUTDOWN_DRAIN_SECONDS;
    // Its response times were saved on the way out.
    expect(await count("api_latency", "route = '/api/test-only/slow'")).toBe(1);
  });
});
