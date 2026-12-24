/**
 * A field agent's visit to a customer's shop, end to end on a real Postgres (npm run test:pg): the steps the
 * server tells the app it can do, check-in and check-out, the OTP the customer tells the agent, and the
 * customer's review, given behind the WhatsApp link or in the customer app. Made-up people only; WhatsApp is
 * the "log" provider and the codes and links are read from a spy, because the API never returns them.
 */
import { execFileSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import path from "node:path";
import { ValidationPipe, VERSION_NEUTRAL, VersioningType, type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import { hashSync } from "bcryptjs";
import request from "supertest";

const BACKEND = path.resolve(__dirname, "..");
const COMPANY = "fe1d00000000000000000001";
const ADMIN = { id: "fe1d000000000000000000a0", email: "admin@visit.test", password: "Admin-Pass-12345" };
const RAVI = { name: "Ravi Test", phone: "9876500011", password: "1234", state: "Uttar Pradesh", district: "Mathura" };
const NEHA = { ...RAVI, name: "Neha Test", phone: "9876500012" };
const OWNER_PHONE = "9900044455";
const SHOP = { lat: 27.4924, lng: 77.6737 };
const HERE = { location: { ...SHOP, accuracy: 8 } };
const PHOTO = "https://res.cloudinary.com/demo/image/upload/visit.jpg";
const LEADS = "/api/lead-collection/agent/leads";
const REVIEWS = "/api/lead-collection/public/reviews";
const VISITS = "/api/v1/visit-reviews";

describe("Field visits (real Postgres)", () => {
  let app: INestApplication;
  let dbUrl = "";
  let db: any;
  let otps: string[] = [];
  let links: string[] = [];
  const tokens: Record<string, string> = {};

  const call = (method: "get" | "post" | "put", url: string, who?: string) => {
    const r = request(app.getHttpServer())[method](url);
    return who ? r.set("Authorization", `Bearer ${tokens[who]}`) : r;
  };
  const data = (res: request.Response) => {
    if (res.status < 200 || res.status >= 300) throw new Error(`got ${res.status}: ${JSON.stringify(res.body)}`);
    return res.body.data;
  };
  const refused = async (r: request.Test, status: number, message?: RegExp) => {
    const res = await r;
    if (res.status !== status) throw new Error(`expected ${status}, got ${res.status}: ${JSON.stringify(res.body)}`);
    if (message) expect(res.body.message).toMatch(message);
  };
  const signIn = (who: { phone: string; password: string }) => call("post", "/api/lead-collection/auth/login").send({ phone: who.phone, password: who.password });
  const newLead = async (who: string, extra: Record<string, unknown> = {}): Promise<string> =>
    data(await call("post", LEADS, who).send({ name: "Radhe Store", location: { address: "Test Road", city: "Mathura", coordinates: SHOP }, contact: { ownerName: "Kiran Test", phone: OWNER_PHONE }, ...extra }))._id;
  const wrong = (otp: string) => (otp === "000000" ? "111111" : "000000");
  /** Lets the wait between two codes pass. */
  const later = (seconds: number) => db.query(`UPDATE leads.lead_otps SET created_at = created_at - $1 * interval '1 second'`, [seconds]);
  const tokenOf = (link: string) => link.split("/lead-review/")[1];

  beforeAll(async () => {
    const adminUrl = process.env.PG_TEST_URL;
    if (!adminUrl) throw new Error("PG_TEST_URL is not set (run with: npm run test:pg)");
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const { Client } = require("pg");
    const dbName = `mt_visit_${randomBytes(5).toString("hex")}`;
    const server = new Client({ connectionString: adminUrl });
    await server.connect();
    await server.query(`CREATE DATABASE ${dbName}`);
    await server.end();
    dbUrl = adminUrl.replace(/\/[^/?]+(\?|$)/, `/${dbName}$1`);
    execFileSync(process.execPath, ["database/migrate.js"], { cwd: BACKEND, env: { ...process.env, SUPABASE_DB_URL: dbUrl, SUPABASE_MIGRATION_URL: dbUrl }, encoding: "utf8" });
    db = new Client({ connectionString: dbUrl });
    await db.connect();
    await db.query(`INSERT INTO leads.companies (id, name, status, created_at, updated_at) VALUES ($1, 'Visit Test Co', 'active', now(), now())`, [COMPANY]);
    await db.query(
      `INSERT INTO leads.admin_users (id, name, email, password_hash, role, status, token_version, company_id, created_at, updated_at) VALUES ($1, 'Test Admin', $2, $3, 'super_admin', 'active', 0, $4, now(), now())`,
      [ADMIN.id, ADMIN.email, hashSync(ADMIN.password, 4), COMPANY],
    );

    // process.env wins over backend/.env, so the real .env values never reach this test.
    Object.assign(process.env, {
      NODE_ENV: "test",
      SUPABASE_DB_URL: dbUrl,
      SUPABASE_TTL_SWEEP: "false",
      JWT_SECRET: "test-admin-secret-with-at-least-32-characters",
      LEAD_JWT_SECRET: "test-agent-secret-with-at-least-32-characters",
      ADMIN_BCRYPT_ROUNDS: "4",
      LEAD_BCRYPT_ROUNDS: "4",
      ECO_BCRYPT_ROUNDS: "4",
      OTP_BCRYPT_ROUNDS: "4",
      LEAD_AUTO_CHECKOUT_ENABLED: "false",
      WHATSAPP_PROVIDER: "log",
      WHATSAPP_LOG_OTP: "true",
      WHATSAPP_RETRY_ENABLED: "false",
      LEAD_VISIT_CHECK_IN: "",
      LEAD_OTP_REQUIRED: "",
      LEAD_REVIEW_REQUIRED: "",
      CLOUDINARY_CLOUD_NAME: "",
      CLOUDINARY_API_KEY: "",
      CLOUDINARY_API_SECRET: "",
      CORS_ORIGINS: "",
      DASHBOARD_URL: "https://dash.visit.test/",
      DNS_SERVERS: "",
    });
    const { configureDatabase } = await import("../src/database/database");
    configureDatabase();
    const { AppModule } = await import("../src/app.module");
    const { ApiExceptionFilter } = await import("../src/common/filters/api-exception.filter");
    const { WhatsAppService } = await import("../src/modules/notifications/application/whatsapp.service");
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication();
    app.setGlobalPrefix("api");
    app.enableVersioning({ type: VersioningType.URI, defaultVersion: VERSION_NEUTRAL });
    app.useGlobalPipes(new ValidationPipe({ transform: true, whitelist: true, forbidNonWhitelisted: true }));
    app.useGlobalFilters(new ApiExceptionFilter());
    await app.init();
    const whatsapp = app.get(WhatsAppService);
    const original = whatsapp.notify.bind(whatsapp);
    jest.spyOn(whatsapp, "notify").mockImplementation(async (input) => {
      if (input.otp) otps.push(input.otp);
      if (input.event === "lead_review_request") links.push(input.params![2]);
      return original(input);
    });

    tokens.admin = data(await call("post", "/api/auth/login").send({ email: ADMIN.email, password: ADMIN.password })).token;
    for (const [key, who] of [["ravi", RAVI], ["neha", NEHA]] as const) {
      data(await call("post", "/api/lead-collection/admin/users", "admin").send(who));
      tokens[key] = data(await signIn(who)).token;
    }
  });

  beforeEach(() => {
    otps = [];
    links = [];
  });

  afterAll(async () => {
    for (const key of ["WHATSAPP_LOG_OTP", "LEAD_VISIT_CHECK_IN", "LEAD_OTP_REQUIRED", "LEAD_REVIEW_REQUIRED", "DASHBOARD_URL"]) delete process.env[key];
    await app?.close();
    await db?.end();
    const { closePostgresDriver } = await import("../src/database/pg/pg-driver");
    await closePostgresDriver();
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const { Client } = require("pg");
    const server = new Client({ connectionString: process.env.PG_TEST_URL });
    await server.connect();
    await server.query(`DROP DATABASE IF EXISTS ${dbUrl.split("/").pop()!.split("?")[0]} WITH (FORCE)`);
    await server.end();
  });

  it("tells the field app which steps the server can do, on sign-in and later", async () => {
    const features = async () => data(await call("get", "/api/lead-collection/auth/me", "ravi")).features;
    const all = { visitCheckIn: true, customerOtp: "optional", customerReview: "optional" };
    expect(data(await signIn(RAVI)).features).toEqual(all);
    expect(await features()).toEqual(all);

    process.env.LEAD_OTP_REQUIRED = "true";
    process.env.LEAD_REVIEW_REQUIRED = "true";
    expect(await features()).toEqual({ visitCheckIn: true, customerOtp: "required", customerReview: "required" });
    process.env.LEAD_OTP_REQUIRED = "";
    process.env.LEAD_REVIEW_REQUIRED = "";

    // Without WhatsApp no code and no link can arrive, so neither is offered, and the calls say why.
    process.env.WHATSAPP_LOG_OTP = "";
    process.env.LEAD_VISIT_CHECK_IN = "false";
    expect(await features()).toEqual({ visitCheckIn: false, customerOtp: "off", customerReview: "off" });
    const id = await newLead("ravi");
    await refused(call("post", `${LEADS}/${id}/send-otp`, "ravi"), 503, /WhatsApp messages are not set up/);
    await refused(call("post", `${LEADS}/${id}/review-request`, "ravi"), 503, /WhatsApp messages are not set up/);
    process.env.WHATSAPP_LOG_OTP = "true";
    process.env.LEAD_VISIT_CHECK_IN = "";
    expect(otps).toHaveLength(0);
    expect(links).toHaveLength(0);
  });

  it("a visit: check in, the customer's OTP, update, check out; the company sees all of it", async () => {
    const id = await newLead("ravi");
    const url = `${LEADS}/${id}`;
    await refused(call("post", `${url}/check-out`, "ravi").send(HERE), 400, /not checked in/);
    await refused(call("post", `${url}/check-in`, "ravi").send({}), 400);
    // A colleague in the same district can see the lead, but not work on it.
    await refused(call("post", `${url}/check-in`, "neha").send(HERE), 403, /not assigned to you/);
    const checkedIn = data(await call("post", `${url}/check-in`, "ravi").send(HERE));
    expect(checkedIn.distanceFromShopM).toBe(0);
    await refused(call("post", `${url}/check-in`, "ravi").send(HERE), 409, /already checked in/);

    await refused(call("post", `${url}/send-otp`, "neha"), 403, /not assigned to you/);
    const sent = await call("post", `${url}/send-otp`, "ravi");
    expect(data(sent)).toEqual({ sent: true, resendAfterSeconds: 30 });
    expect(otps).toHaveLength(1);
    expect(otps[0]).toMatch(/^\d{6}$/);
    expect(JSON.stringify(sent.body)).not.toContain(otps[0]);
    await refused(call("post", `${url}/send-otp`, "ravi"), 429, /just sent/);
    await refused(call("post", `${url}/verify-otp`, "ravi").send({ otp: "12" }), 400, /6-digit/);
    await refused(call("post", `${url}/verify-otp`, "ravi").send({ otp: wrong(otps[0]) }), 400, /4 attempts left/);
    expect(data(await call("post", `${url}/verify-otp`, "ravi").send({ otp: otps[0] }))).toEqual({ verified: true });
    await refused(call("post", `${url}/verify-otp`, "ravi").send({ otp: otps[0] }), 400, /No OTP is waiting/); // single use

    data(await call("put", url, "ravi").send({ agentNotes: "Owner wants a demo" }));
    const out = data(await call("post", `${url}/check-out`, "ravi").send(HERE));
    expect(out.checkedInAt).toBe(checkedIn.checkedInAt);
    await refused(call("post", `${url}/check-out`, "ravi").send(HERE), 400, /not checked in/);

    for (const res of [await call("get", url, "ravi"), await call("get", `/api/lead-collection/admin/leads/${id}`, "admin")]) {
      const { visit } = data(res);
      expect(visit).toMatchObject({ agentName: RAVI.name, checkedInAt: checkedIn.checkedInAt, checkedOutAt: out.checkedOutAt, distanceFromShopM: 0 });
      expect(new Date(visit.otpVerifiedAt).getTime()).toBeGreaterThanOrEqual(new Date(checkedIn.checkedInAt).getTime());
    }
    const stored = await db.query("SELECT otp_hash FROM leads.lead_otps WHERE lead_id = $1", [id]);
    expect(stored.rows).toHaveLength(1);
    expect(stored.rows[0].otp_hash).toMatch(/^\$2[aby]\$/);

    // Another visit starts without a verified OTP.
    data(await call("post", `${url}/check-in`, "ravi").send(HERE));
    expect(data(await call("get", url, "ravi")).visit).toMatchObject({ checkedOutAt: null, otpVerifiedAt: null });
  });

  it("OTP limits: a new code replaces the old one, five wrong tries lock it, three an hour for a lead", async () => {
    await later(4000); // the codes of the tests before are more than an hour old
    const id = await newLead("ravi");
    const url = `${LEADS}/${id}`;
    data(await call("post", `${url}/send-otp`, "ravi"));
    await later(31);
    data(await call("post", `${url}/send-otp`, "ravi"));
    if (otps[0] !== otps[1]) await refused(call("post", `${url}/verify-otp`, "ravi").send({ otp: otps[0] }), 400, /not correct/);
    for (let i = otps[0] !== otps[1] ? 1 : 0; i < 5; i++) await refused(call("post", `${url}/verify-otp`, "ravi").send({ otp: wrong(otps[1]) }), 400);
    await refused(call("post", `${url}/verify-otp`, "ravi").send({ otp: otps[1] }), 400, /Too many wrong attempts/);
    await later(31);
    data(await call("post", `${url}/send-otp`, "ravi"));
    await db.query("UPDATE leads.lead_otps SET expires_at = now() - interval '1 second' WHERE lead_id = $1", [id]);
    await refused(call("post", `${url}/verify-otp`, "ravi").send({ otp: otps[2] }), 400, /expired/);
    await later(31);
    await refused(call("post", `${url}/send-otp`, "ravi"), 429, /Too many OTPs/);
    expect(otps).toHaveLength(3);
  });

  it("the update waits for the OTP only with LEAD_OTP_REQUIRED=true, and never on a lead without a phone number", async () => {
    await later(4000);
    const id = await newLead("ravi");
    const update = (who: string, lead: string, body: object = { agentNotes: "Met the owner" }) => call("put", `${LEADS}/${lead}`, who).send(body);
    data(await update("ravi", id));

    process.env.LEAD_OTP_REQUIRED = "true";
    await refused(update("ravi", id), 400, /Verify the customer's OTP/);
    data(await call("post", `${LEADS}/${id}/send-otp`, "ravi"));
    data(await call("post", `${LEADS}/${id}/verify-otp`, "ravi").send({ otp: otps[0] }));
    data(await update("ravi", id));
    // A new visit needs a new OTP: the one from before it does not count.
    data(await call("post", `${LEADS}/${id}/check-in`, "ravi").send(HERE));
    await refused(update("ravi", id), 400, /Verify the customer's OTP/);
    await later(31);
    data(await call("post", `${LEADS}/${id}/send-otp`, "ravi"));
    data(await call("post", `${LEADS}/${id}/verify-otp`, "ravi").send({ otp: otps[1] }));
    data(await update("ravi", id));

    const noPhone = await newLead("ravi", { contact: { ownerName: "Kiran Test" } });
    await refused(call("post", `${LEADS}/${noPhone}/send-otp`, "ravi"), 400, /no valid 10-digit phone/);
    data(await update("ravi", noPhone, { contact: { ownerName: "Kiran Test", phone: OWNER_PHONE } })); // how the number gets there
    await refused(update("ravi", noPhone), 400, /Verify the customer's OTP/);
    process.env.LEAD_OTP_REQUIRED = "";
  });

  it("review by link: only the signed link works, once, and it may come after the lead was completed", async () => {
    const id = await newLead("ravi");
    const url = `${LEADS}/${id}`;
    data(await call("put", url, "ravi").send({ agentNotes: "Met the owner" }));
    const complete = { ...HERE, images: [PHOTO], note: "Done" };
    process.env.LEAD_REVIEW_REQUIRED = "true";
    await refused(call("post", `${url}/complete`, "ravi").send(complete), 400, /not reviewed this visit yet/);
    process.env.LEAD_REVIEW_REQUIRED = "";

    data(await call("post", `${url}/check-in`, "ravi").send(HERE));
    await db.query(`UPDATE leads.leads SET visit = jsonb_set(visit, '{checkedInAt}', to_jsonb(to_char((now() - interval '25 minutes') AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'))) WHERE id = $1`, [id]);
    data(await call("post", `${url}/check-out`, "ravi").send(HERE));
    expect(data(await call("get", `${url}/review-status`, "ravi"))).toEqual({ status: "waiting", requested: false });
    expect(data(await call("post", `${url}/review-request`, "ravi"))).toMatchObject({ sent: true });
    await refused(call("post", `${url}/review-request`, "ravi"), 429, /just sent/);
    expect(links[0]).toMatch(/^https:\/\/dash\.visit\.test\/lead-review\/[A-Za-z0-9]+\.[A-Za-z0-9_-]+$/);
    const page = `${REVIEWS}/${tokenOf(links[0])}`;

    // No sign-in, and nothing private on the page.
    const view = await call("get", page);
    expect(data(view)).toMatchObject({ shopName: "Radhe Store", agentName: RAVI.name, done: false, rating: null });
    expect(JSON.stringify(view.body)).not.toMatch(new RegExp(`${OWNER_PHONE}|Test Road`));
    await refused(call("get", `${page.slice(0, -1)}${page.endsWith("A") ? "B" : "A"}`), 404);
    const other = await newLead("ravi");
    await refused(call("get", page.replace(id, other)), 404);

    // The agent completes the lead without waiting; the customer answers later.
    const done = data(await call("post", `${url}/complete`, "ravi").send(complete));
    expect(done.completion.review ?? null).toBeNull();
    await refused(call("post", page).send({ rating: 6 }), 400, /1 to 5 stars/);
    expect(data(await call("post", page).send({ rating: 4, comment: "  Explained it well " }))).toMatchObject({ done: true, rating: 4, comment: "Explained it well" });
    await refused(call("post", page).send({ rating: 1 }), 400, /already reviewed/);
    expect(data(await call("get", page))).toMatchObject({ done: true, rating: 4 });
    expect(data(await call("get", `${url}/review-status`, "ravi"))).toMatchObject({ status: "done", rating: 4, otpVerified: false });
    expect(data(await call("get", `/api/lead-collection/admin/leads/${id}`, "admin")).review).toMatchObject({ rating: 4, comment: "Explained it well", minutes: 25, otpVerified: false });
  });

  it("review in the customer app: only the phone it was asked on, confirmed with an OTP, once in either place", async () => {
    await later(4000);
    const register = async (key: string, name: string, mobile: string) => {
      otps = [];
      data(await call("post", "/api/v1/customers/register").send({ name, mobile, password: "1234", companyId: COMPANY }));
      data(await call("post", "/api/v1/customers/register/verify").send({ mobile, otp: otps[0] }));
      const session = data(await call("post", "/api/v1/auth/login").send({ identifier: mobile, password: "1234" }));
      tokens[key] = session.token;
      return session.user;
    };
    expect((await register("kiran", "Kiran Test", OWNER_PHONE)).features).toEqual(["visit_reviews"]);
    await register("other", "Someone Else", "9900077788");
    otps = [];

    const id = await newLead("ravi", { name: "Kiran Traders" });
    data(await call("post", `${LEADS}/${id}/review-request`, "ravi"));
    const mine = data(await call("get", VISITS, "kiran"));
    expect(mine).toHaveLength(2); // this one, and the one reviewed by link before
    expect(mine[0]).toMatchObject({ id, shopName: "Kiran Traders", agentName: RAVI.name, status: "waiting", phoneMasked: "99••••4455", rating: null, comment: "" });
    expect(mine[1]).toMatchObject({ shopName: "Radhe Store", status: "done", rating: 4, minutes: 25 });
    expect(data(await call("get", `${VISITS}/${id}`, "kiran")).id).toBe(id);

    // Nobody else sees or reviews it.
    expect(data(await call("get", VISITS, "other"))).toEqual([]);
    await refused(call("get", `${VISITS}/${id}`, "other"), 404);
    await refused(call("post", `${VISITS}/${id}/send-otp`, "other"), 404);
    await refused(call("post", `${VISITS}/${id}/submit`, "other").send({ rating: 1, otp: "123456" }), 404);
    expect(data(await call("get", VISITS, "admin"))).toEqual([]);
    await refused(call("post", `${VISITS}/${id}/submit`, "admin").send({ rating: 1, otp: "123456" }), 404);
    await refused(call("get", VISITS), 401);

    await refused(call("post", `${VISITS}/${id}/submit`, "kiran").send({ rating: 5, otp: "123456" }), 400, /No OTP is waiting/);
    const sent = await call("post", `${VISITS}/${id}/send-otp`, "kiran");
    expect(data(sent)).toEqual({ sent: true, resendAfterSeconds: 30, phoneMasked: "99••••4455" });
    expect(JSON.stringify(sent.body)).not.toContain(otps[0]);
    // The customer's review code is not the code an agent asks for.
    await refused(call("post", `${LEADS}/${id}/verify-otp`, "ravi").send({ otp: otps[0] }), 400, /No OTP is waiting/);
    await refused(call("post", `${VISITS}/${id}/submit`, "kiran").send({ rating: 5, otp: wrong(otps[0]) }), 400, /not correct/);
    const reviewed = data(await call("post", `${VISITS}/${id}/submit`, "kiran").send({ rating: 5, comment: "Very helpful", otp: otps[0] }));
    expect(reviewed).toMatchObject({ id, status: "done", rating: 5, comment: "Very helpful" });

    await refused(call("post", `${VISITS}/${id}/send-otp`, "kiran"), 400, /already reviewed/);
    await refused(call("post", `${REVIEWS}/${tokenOf(links[0])}`).send({ rating: 1 }), 400, /already reviewed/);
    await refused(call("post", `${LEADS}/${id}/review-request`, "ravi"), 400, /already reviewed/);
    expect(data(await call("get", `${LEADS}/${id}/review-status`, "ravi"))).toMatchObject({ status: "done", rating: 5, otpVerified: true });

    // The review travels into the completion.
    data(await call("put", `${LEADS}/${id}`, "ravi").send({ agentNotes: "Met the owner" }));
    process.env.LEAD_REVIEW_REQUIRED = "true";
    const done = data(await call("post", `${LEADS}/${id}/complete`, "ravi").send({ ...HERE, images: [PHOTO] }));
    process.env.LEAD_REVIEW_REQUIRED = "";
    expect(done.completion).toMatchObject({ review: { rating: 5, comment: "Very helpful" }, otpVerified: true });
  });

  it("the customer app offers visit reviews only while the server can deliver the OTP and field tracking is on", async () => {
    const features = async () => data(await call("get", "/api/v1/auth/me", "kiran")).features;
    expect(await features()).toEqual(["visit_reviews"]);
    process.env.WHATSAPP_LOG_OTP = "";
    expect(await features()).toEqual([]);
    process.env.WHATSAPP_LOG_OTP = "true";
  });
});
