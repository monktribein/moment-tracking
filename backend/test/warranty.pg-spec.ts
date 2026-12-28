/**
 * Warranty tracking end to end on a fresh Postgres (npm run test:pg): claim within 30 days, days
 * left, no service when out of warranty, the bill check, and the expiry reminders to the customer
 * and the dealer. Uses only made-up people.
 */
import { execFileSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { ValidationPipe, VERSION_NEUTRAL, VersioningType, type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import request from "supertest";

const BACKEND = path.resolve(__dirname, "..");
const OWNER = { email: "warranty-owner@example.test", password: "Owner-Pass-1234", name: "Owner" };
const ADMIN = { email: "warranty-admin@example.test", password: "Admin-Pass-1234", name: "Warranty Admin" };
const CUSTOMER = { name: "Meena Test", mobile: "9900022233", password: "246810" };
const PNG = Buffer.concat([Buffer.from("89504e470d0a1a0a", "hex"), Buffer.alloc(64, 1)]);

describe("Warranty tracking (real Postgres)", () => {
  let app: INestApplication;
  let db: any;
  let dbName = "";
  let admin = "";
  let customer = "";
  let dealer = "";
  let dealerId = "";
  let dealerUser = "";
  let customerUser = "";

  const day = (offset: number) => new Date(Date.now() + 5.5 * 3_600_000 + offset * 86_400_000).toISOString().slice(0, 10);
  const http = () => request(app.getHttpServer());
  const as = (token: string) => (req: request.Test) => req.set("Authorization", `Bearer ${token}`);
  const data = (res: request.Response) => {
    if (res.status >= 300) throw new Error(`${res.status}: ${JSON.stringify(res.body)}`);
    return res.body.data;
  };
  const get = async (token: string, url: string) => data(await as(token)(http().get(`/api/v1${url}`)));
  const post = (token: string, url: string, body: object) => as(token)(http().post(`/api/v1${url}`)).send(body);
  const upload = async () => data(await as(customer)(http().post("/api/v1/uploads")).field("scope", "warranty").attach("file", PNG, "bill.png")).key as string;
  const titles = async (userId: string) => (await db.query(`SELECT title FROM leads.notifications WHERE user_id = $1 ORDER BY created_at`, [userId])).rows.map((r: any) => r.title);
  const register = async (serialNo: string, purchaseDate: string, bill = true) =>
    data(await post(customer, "/customer-products", { category: "inverter", model: "WT-1100", serialNo, purchaseDate, distributorId: dealerId, ...(bill ? { proofKey: await upload() } : {}) }));
  const complain = (customerProductId: string) => post(customer, "/complaints", { customerProductId, category: "inverter_not_working", description: "dead", serviceAddress: "1 Test Road" });

  beforeAll(async () => {
    const adminUrl = process.env.PG_TEST_URL;
    if (!adminUrl) throw new Error("PG_TEST_URL is not set (run with: npm run test:pg)");
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const { Client } = require("pg");
    dbName = `mt_warranty_${randomBytes(5).toString("hex")}`;
    const server = new Client({ connectionString: adminUrl });
    await server.connect();
    await server.query(`CREATE DATABASE ${dbName}`);
    await server.end();
    const dbUrl = adminUrl.replace(/\/[^/?]+(\?|$)/, `/${dbName}$1`);
    execFileSync(process.execPath, ["database/migrate.js"], { cwd: BACKEND, env: { ...process.env, SUPABASE_DB_URL: dbUrl, SUPABASE_MIGRATION_URL: dbUrl }, encoding: "utf8" });
    db = new Client({ connectionString: dbUrl });
    await db.connect();

    Object.assign(process.env, {
      NODE_ENV: "test", SUPABASE_DB_URL: dbUrl, SUPABASE_TTL_SWEEP: "false",
      JWT_SECRET: "test-admin-secret-with-at-least-32-characters", LEAD_JWT_SECRET: "test-agent-secret-with-at-least-32-characters",
      PLATFORM_OWNER_EMAIL: OWNER.email, PLATFORM_OWNER_PASSWORD: OWNER.password, PLATFORM_OWNER_NAME: OWNER.name,
      ADMIN_BCRYPT_ROUNDS: "4", LEAD_BCRYPT_ROUNDS: "4", ECO_BCRYPT_ROUNDS: "4", LEAD_AUTO_CHECKOUT_ENABLED: "false",
      WHATSAPP_PROVIDER: "log", WHATSAPP_RETRY_ENABLED: "false",
      STORAGE_DRIVER: "local", STORAGE_LOCAL_DIR: fs.mkdtempSync(path.join(os.tmpdir(), "warranty-private-")), STORAGE_SIGNING_SECRET: "test-storage-signing-secret",
      CLOUDINARY_CLOUD_NAME: "", CLOUDINARY_API_KEY: "", CLOUDINARY_API_SECRET: "", CORS_ORIGINS: "", DNS_SERVERS: "",
      FIREBASE_SERVICE_ACCOUNT_JSON: "", FCM_SERVICE_ACCOUNT: "",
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
    await app.listen(0);

    const owner = data(await http().post("/api/auth/login").send({ email: OWNER.email, password: OWNER.password })).token;
    data(await as(owner)(http().post("/api/platform/companies")).send({ name: "Warranty Co", adminName: ADMIN.name, adminEmail: ADMIN.email, adminPassword: ADMIN.password }));
    admin = data(await http().post("/api/auth/login").send({ email: ADMIN.email, password: ADMIN.password })).token;

    data(await post(admin, "/products", { category: "inverter", name: "Warranty inverter", model: "WT-1100", sku: "WT-1100", warrantyMonths: 24 }));
    const d = data(await post(admin, "/distributors", { firmName: "Dealer One", contactPerson: "Ravi Test", mobile: "9900044455", partnerType: "dealer" }));
    dealerId = d.id;
    const access = data(await post(admin, `/distributors/${dealerId}/portal-access`, { enabled: true }));
    const login = async (identifier: string, password: string) => data(await http().post("/api/v1/auth/login").send({ identifier, password }));
    const dl = await login("9900044455", access.temporaryPassword);
    [dealer, dealerUser] = [dl.token, dl.user.id];
    data(await post(admin, "/customers", CUSTOMER));
    const cl = await login(CUSTOMER.mobile, CUSTOMER.password);
    [customer, customerUser] = [cl.token, cl.user.id];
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

  it("starts the warranty at once for a claim with a bill within 30 days, and shows the days left", async () => {
    const p = await register("W-NEW", day(-10));
    expect(p).toMatchObject({ warrantyStatus: "eligible", warrantyState: "active", serviceBlockedReason: null });
    expect(p.warrantyDaysLeft).toBeGreaterThan(700);
    expect((await register("W-NOBILL", day(-5), false)).warrantyState).toBe("pending");
    expect(await titles(customerUser)).toContain("Warranty started");
    expect(await titles(dealerUser)).toContain("Customer warranty started");
    expect((await get(dealer, "/customer-products/sold")).map((x: any) => x.serialNo).sort()).toEqual(["W-NEW", "W-NOBILL"]);
    // A customer cannot choose their own end date.
    expect((await post(customer, "/customer-products", { category: "inverter", model: "WT-1100", serialNo: "W-CHEAT", warrantyEndDate: "2099-01-01" })).status).toBe(400);
  });

  it("refuses service after the claim window, until the bill is checked and approved", async () => {
    const p = await register("W-LATE", day(-45));
    expect(p).toMatchObject({ warrantyState: "not_covered", warrantyReason: "claim_window_closed" });
    const refused = await complain(p.id);
    expect(refused.status).toBe(422);
    expect(JSON.stringify(refused.body)).toContain("out of warranty");
    const byDealer = await post(dealer, "/complaints/for-customer", { customerName: CUSTOMER.name, customerMobile: CUSTOMER.mobile, productCategory: "inverter", model: "WT-1100", serialNo: "W-LATE", category: "inverter_not_working", description: "dead", serviceAddress: "1 Test Road" });
    expect(byDealer.status).toBe(422);

    const billKey = await upload();
    expect((await post(dealer, `/customer-products/${p.id}/bill`, { billKey })).status).toBe(403);
    expect(data(await post(customer, `/customer-products/${p.id}/bill`, { billKey }))).toMatchObject({ warrantyState: "pending", warrantyReason: "bill_review" });
    expect((await post(customer, `/customer-products/${p.id}/bill`, { billKey })).status).toBe(409);
    expect((await complain(p.id)).status).toBe(422);
    expect((await get(admin, "/customer-products?warrantyReason=bill_review")).map((x: any) => x.serialNo)).toEqual(["W-LATE"]);

    const approved = data(await post(admin, `/customer-products/${p.id}/warranty`, { status: "eligible" }));
    expect(approved).toMatchObject({ warrantyState: "active" });
    expect(await titles(customerUser)).toContain("Service is available for your product");
    const complaint = await complain(p.id);
    expect(complaint.status).toBeLessThan(300);
    // The engineer sees the warranty on the complaint.
    const detail = await get(admin, `/complaints/${data(complaint).id}`);
    expect(detail).toMatchObject({ warrantyState: "active", warrantyEndDate: approved.warrantyEndDate, warrantyDaysLeft: approved.warrantyDaysLeft });
  });

  it("tells the customer when the bill shows the warranty is over", async () => {
    const p = await register("W-OLD", day(-1200));
    data(await post(customer, `/customer-products/${p.id}/bill`, { billKey: await upload() }));
    expect(data(await post(admin, `/customer-products/${p.id}/warranty`, { status: "eligible" }))).toMatchObject({ warrantyState: "expired" });
    expect(await titles(customerUser)).toContain("Your product is out of warranty");
    expect((await complain(p.id)).status).toBe(422);
  });

  it("reminds the customer and the dealer once at each step and when the warranty ends", async () => {
    const { WarrantyReminderService } = await import("../src/modules/customers-complaints/application/warranty-reminder.service");
    const reminders = app.get(WarrantyReminderService);
    await db.query(`UPDATE leads.customer_products SET warranty_reminder_stage = 0 WHERE serial_no <> 'W-NEW'`);
    await db.query(`UPDATE leads.customer_products SET warranty_end_date = $1 WHERE serial_no = 'W-NEW'`, [day(20)]);
    expect(await reminders.run(day(0))).toBe(1);
    expect(await reminders.run(day(0))).toBe(0);
    expect(await reminders.run(day(6))).toBe(1); // 14 days left
    expect(await reminders.run(day(21))).toBe(1); // ended
    expect(await reminders.run(day(22))).toBe(0);
    expect((await titles(customerUser)).slice(-3)).toEqual(["Warranty ends in 20 days", "Warranty ends in 14 days", "Your product is out of warranty"]);
    expect((await titles(dealerUser)).slice(-3)).toEqual(["Customer warranty ends in 20 days", "Customer warranty ends in 14 days", "Customer product out of warranty"]);
  });
});
