/**
 * The pharma edition end to end on a real Postgres (npm run test:pg): the platform owner creates
 * a pharma company with a logo, its Super Admin sees only pharma modules, the field hierarchy
 * (ASM over MRs) scopes doctors, visits, DCRs and tour plans, and a marketing company cannot
 * reach any pharma route. Made-up people only.
 */
import { execFileSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { ValidationPipe, VERSION_NEUTRAL, VersioningType, type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import request from "supertest";

const BACKEND = path.resolve(__dirname, "../../../backend");
const OWNER = { email: "owner@pharma.test", password: "Owner-Pass-12345", name: "Pharma Test Owner" };
// A 1x1 PNG.
const LOGO = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";
const today = new Date().toLocaleDateString("en-CA", { timeZone: "Asia/Kolkata" });
const nextMonth = (() => {
  const [y, m] = today.split("-").map(Number);
  return m === 12 ? `${y + 1}-01` : `${y}-${String(m + 1).padStart(2, "0")}`;
})();
const GPS = { lat: 28.6139, lng: 77.209, accuracy: 15 };
const ALL_PHARMA = ["pharma_doctors", "pharma_trade", "pharma_products", "pharma_visits", "pharma_dcr", "pharma_tour_plans", "hr"];

describe("Pharma edition (real Postgres)", () => {
  let app: INestApplication;
  let dbUrl = "";
  const tokens: Record<string, string> = {};
  const ids: Record<string, string> = {};

  const http = () => request(app.getHttpServer());
  const v1 = (method: "get" | "post" | "put" | "patch", url: string, who: string) => http()[method](`/api/v1${url}`).set("Authorization", `Bearer ${tokens[who]}`);
  const console_ = (method: "get" | "post" | "put", url: string, who: string) => http()[method](`/api${url}`).set("Authorization", `Bearer ${tokens[who]}`);
  const data = (res: request.Response, status?: number) => {
    if (res.status < 200 || res.status >= 300 || (status !== undefined && res.status !== status)) throw new Error(`expected ${status ?? "2xx"}, got ${res.status}: ${JSON.stringify(res.body)}`);
    return res.body.data;
  };

  beforeAll(async () => {
    const adminUrl = process.env.PG_TEST_URL;
    if (!adminUrl) throw new Error("PG_TEST_URL is not set (run with: npm run test:pg)");
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const { Client } = require("pg");
    const dbName = `mt_pharma_${randomBytes(5).toString("hex")}`;
    const server = new Client({ connectionString: adminUrl });
    await server.connect();
    await server.query(`CREATE DATABASE ${dbName}`);
    await server.end();
    dbUrl = adminUrl.replace(/\/[^/?]+(\?|$)/, `/${dbName}$1`);
    execFileSync(process.execPath, ["database/migrate.js"], { cwd: BACKEND, env: { ...process.env, SUPABASE_DB_URL: dbUrl, SUPABASE_MIGRATION_URL: dbUrl }, encoding: "utf8" });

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
      WHATSAPP_RETRY_ENABLED: "false",
      STORAGE_DRIVER: "local",
      STORAGE_LOCAL_DIR: fs.mkdtempSync(path.join(os.tmpdir(), "pharma-private-")),
      STORAGE_SIGNING_SECRET: "test-storage-signing-secret",
      CLOUDINARY_CLOUD_NAME: "",
      CLOUDINARY_API_KEY: "",
      CLOUDINARY_API_SECRET: "",
      CORS_ORIGINS: "",
      DNS_SERVERS: "",
      PLATFORM_OWNER_EMAIL: OWNER.email,
      PLATFORM_OWNER_PASSWORD: OWNER.password,
      PLATFORM_OWNER_NAME: OWNER.name,
    });
    const { configureDatabase } = await import("../../../backend/src/database/database");
    configureDatabase();
    const { AppModule } = await import("../../../backend/src/app.module");
    const { ApiExceptionFilter } = await import("../../../backend/src/common/filters/api-exception.filter");
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication();
    app.setGlobalPrefix("api");
    app.enableVersioning({ type: VersioningType.URI, defaultVersion: VERSION_NEUTRAL });
    app.useGlobalPipes(new ValidationPipe({ transform: true, whitelist: true, forbidNonWhitelisted: true }));
    app.useGlobalFilters(new ApiExceptionFilter());
    await app.init();
  });

  afterAll(async () => {
    await app?.close();
    const { closePostgresDriver } = await import("../../../backend/src/database/pg/pg-driver");
    await closePostgresDriver();
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const { Client } = require("pg");
    const server = new Client({ connectionString: process.env.PG_TEST_URL });
    await server.connect();
    await server.query(`DROP DATABASE IF EXISTS ${dbUrl.split("/").pop()!.split("?")[0]} WITH (FORCE)`);
    await server.end();
  });

  // ------------------------------------------------------------------ companies
  it("the platform owner creates a pharma company with a logo; its type is fixed", async () => {
    tokens.owner = data(await http().post("/api/auth/login").send({ email: OWNER.email, password: OWNER.password })).token;

    // A pharma company cannot be sold the marketing modules.
    const wrong = await console_("post", "/platform/companies", "owner").send({ name: "Wrong Pharma", industry: "pharma", modules: ["sales", "pharma_doctors"], adminName: "Xavier", adminEmail: "x@pharma.test" });
    expect(wrong.status).toBe(400);
    expect(JSON.stringify(wrong.body)).toMatch(/Sales is not available for a pharma company/);
    expect((await console_("post", "/platform/companies", "owner").send({ name: "Bad Logo", industry: "pharma", logo: "data:image/svg+xml;base64,PHN2Zz4=", adminName: "Yusuf", adminEmail: "y@pharma.test" })).status).toBe(400);

    const created = data(await console_("post", "/platform/companies", "owner").send({ name: "Sunrise Pharma", industry: "pharma", logo: LOGO, adminName: "Asha Director", adminEmail: "admin@sunrise.test" }), 201);
    expect(created.company).toMatchObject({ industry: "pharma", modules: ALL_PHARMA, logo: LOGO });
    ids.pharmaCompany = created.company.id;
    tokens.admin = data(await http().post("/api/auth/login").send({ email: "admin@sunrise.test", password: created.temporaryPassword })).token;

    // The type cannot be changed later (the field is not accepted on update).
    expect((await console_("put", `/platform/companies/${ids.pharmaCompany}`, "owner").send({ industry: "marketing" })).status).toBe(400);
    // The logo can be replaced or removed.
    expect(data(await console_("put", `/platform/companies/${ids.pharmaCompany}`, "owner").send({ logo: "" })).logo).toBe("");
    expect(data(await console_("put", `/platform/companies/${ids.pharmaCompany}`, "owner").send({ logo: LOGO })).logo).toBe(LOGO);

    const listed = data(await console_("get", "/platform/companies?industry=pharma", "owner"));
    expect(listed.map((c: { name: string }) => c.name)).toEqual(["Sunrise Pharma"]);

    const marketing = data(await console_("post", "/platform/companies", "owner").send({ name: "Volt Marketing", adminName: "Vik Admin", adminEmail: "admin@volt.test" }), 201);
    expect(marketing.company).toMatchObject({ industry: "marketing", logo: "" });
    expect(marketing.company.modules).not.toContain("pharma");
    tokens.marketingAdmin = data(await http().post("/api/auth/login").send({ email: "admin@volt.test", password: marketing.temporaryPassword })).token;
  });

  it("the pharma Super Admin's profile carries the industry and logo, and only pharma routes open", async () => {
    const me = data(await console_("get", "/auth/me", "admin"));
    expect(me.company).toMatchObject({ name: "Sunrise Pharma", industry: "pharma", modules: ALL_PHARMA, logo: LOGO });
    const ecoMe = data(await v1("get", "/auth/me", "admin"));
    expect(ecoMe).toMatchObject({ industry: "pharma", modules: ALL_PHARMA, company: { name: "Sunrise Pharma", industry: "pharma", logo: LOGO } });

    const sales = await v1("get", "/sales/visits", "admin");
    expect(sales.status).toBe(403);
    expect(sales.body.code ?? sales.body.error?.code ?? JSON.stringify(sales.body)).toMatch(/MODULE_DISABLED/);
    expect((await v1("get", "/distributors", "admin")).status).toBe(403);
    expect((await v1("get", "/pharma/dashboard", "admin")).status).toBe(200);

    // A marketing company has no pharma module.
    expect((await v1("get", "/pharma/doctors", "marketingAdmin")).status).toBe(403);
  });

  it("a pharma company gets only the modules ticked for it, and their dependencies are checked", async () => {
    const needsVisits = await console_("post", "/platform/companies", "owner").send({ name: "Broken Pharma", industry: "pharma", modules: ["pharma_doctors", "pharma_dcr"], adminName: "Bina Admin", adminEmail: "b@pharma.test" });
    expect(needsVisits.status).toBe(400);
    expect(JSON.stringify(needsVisits.body)).toMatch(/Daily Call Reports needs Field visits/);

    const limited = data(await console_("post", "/platform/companies", "owner").send({ name: "Small Pharma", industry: "pharma", modules: ["pharma_doctors", "pharma_visits", "hr"], adminName: "Sam Admin", adminEmail: "admin@small.test" }), 201);
    expect(limited.company.modules).toEqual(["pharma_doctors", "pharma_visits", "hr"]);
    tokens.smallAdmin = data(await http().post("/api/auth/login").send({ email: "admin@small.test", password: limited.temporaryPassword })).token;
    expect(data(await console_("get", "/auth/me", "smallAdmin")).company.modules).toEqual(["pharma_doctors", "pharma_visits", "hr"]);

    expect((await v1("get", "/pharma/dashboard", "smallAdmin")).status).toBe(200);
    expect((await v1("get", "/pharma/doctors", "smallAdmin")).status).toBe(200);
    expect((await v1("get", "/pharma/visits", "smallAdmin")).status).toBe(200);
    for (const off of ["/pharma/chemists", "/pharma/stockists", "/pharma/products", "/pharma/dcr", "/pharma/tour-plans"]) expect((await v1("get", off, "smallAdmin")).status).toBe(403);

    // Doctors off would leave Visits with nothing to visit; ticking DCR later adds it at once.
    expect((await console_("put", `/platform/companies/${limited.company.id}`, "owner").send({ modules: ["pharma_visits", "hr"] })).status).toBe(400);
    const later = data(await console_("put", `/platform/companies/${limited.company.id}`, "owner").send({ modules: ["pharma_doctors", "pharma_visits", "pharma_dcr", "hr"] }));
    expect(later.modules).toEqual(["pharma_doctors", "pharma_visits", "pharma_dcr", "hr"]);
    expect((await v1("get", "/pharma/dcr", "smallAdmin")).status).toBe(200);
  });

  it("a pharma company gets the field-force roles, not tele-sales or engineers", async () => {
    const roles = data(await v1("get", "/roles", "admin")).roles.map((r: { code: string }) => r.code).sort();
    expect(roles).toEqual(["admin", "asm", "hr", "mr", "nsm", "rsm", "zsm"]);
    expect((await v1("post", "/employees", "admin").send({ name: "Wrong Role", mobile: "9100000099", roleCode: "field_sales" })).status).toBe(400);
    expect((await v1("post", "/employees", "marketingAdmin").send({ name: "Wrong Role", mobile: "9100000098", roleCode: "mr" })).status).toBe(400);

    const hire = async (key: string, name: string, mobile: string, roleCode: string, managerId?: string) => {
      const out = data(await v1("post", "/employees", "admin").send({ name, mobile, roleCode, managerId, joiningDate: "2026-01-01" }));
      ids[key] = out.employee.id;
      const session = data(await http().post("/api/v1/auth/login").send({ identifier: mobile, password: out.temporaryPassword }));
      tokens[key] = session.token;
      expect(session.user).toMatchObject({ role: roleCode, industry: "pharma" });
    };
    await hire("asm", "Arun Area", "9100000001", "asm");
    await hire("mr", "Meena Rep", "9100000002", "mr", ids.asm);
    await hire("mr2", "Mohit Rep", "9100000003", "mr");
  });

  // ------------------------------------------------------------------ masters
  it("masters: the admin adds products and stockists; an MR's doctors are theirs and their manager's", async () => {
    ids.product = data(await v1("post", "/pharma/products", "admin").send({ productCode: "PCM500", name: "Paracip 500", composition: "Paracetamol 500 mg", dosageForm: "tablet", packSize: "10x10", mrp: 30, ptr: 24 })).id;
    expect((await v1("post", "/pharma/products", "admin").send({ productCode: "PCM500", name: "Duplicate" })).status).toBe(409);
    expect((await v1("post", "/pharma/products", "mr").send({ productCode: "X1", name: "Not allowed" })).status).toBe(403);
    expect(data(await v1("get", "/pharma/products", "mr"))).toHaveLength(1);

    ids.stockist = data(await v1("post", "/pharma/stockists", "admin").send({ firmName: "Delhi Medi Distributors", kind: "stockist", city: "Delhi", gstin: "07abcde1234f1z5" })).id;

    const doctor = data(await v1("post", "/pharma/doctors", "mr").send({ name: "Dr. Kavita Rao", specialization: "General Physician", clinicName: "Rao Clinic", city: "Delhi", category: "A", visitsPerMonth: 2 }));
    expect(doctor.assignedEmployeeId).toBe(ids.mr);
    ids.doctor = doctor.id;
    ids.chemist = data(await v1("post", "/pharma/chemists", "mr").send({ firmName: "City Medicos", stockistId: ids.stockist, city: "Delhi" })).id;

    // An MR cannot give a doctor to someone outside their reporting line.
    expect((await v1("post", "/pharma/doctors", "mr").send({ name: "Dr. Other", assignedEmployeeId: ids.mr2 })).status).toBe(400);

    expect(data(await v1("get", "/pharma/doctors", "mr"))).toHaveLength(1);
    expect(data(await v1("get", "/pharma/doctors", "asm"))).toHaveLength(1); // the ASM sees their MR's doctors
    expect(data(await v1("get", "/pharma/doctors", "mr2"))).toHaveLength(0); // another MR does not
    expect((await v1("get", `/pharma/doctors/${ids.doctor}`, "mr2")).status).toBe(404);
    expect(data(await v1("get", "/pharma/doctors", "admin"))).toHaveLength(1);

    const team = data(await v1("get", "/pharma/team", "asm")).map((e: { id: string }) => e.id).sort();
    expect(team).toEqual([ids.asm, ids.mr].sort());
    // An MR can pick their own manager for joint working, though the ASM is above them.
    const partners = data(await v1("get", "/pharma/joint-partners", "mr"));
    expect(partners.map((p: { id: string }) => p.id)).toEqual([ids.asm]);
    expect(partners[0]).toMatchObject({ name: "Arun Area", role: "asm", isManager: true });
  });

  // ------------------------------------------------------------------ visits and DCR
  it("visits: GPS required, idempotent by clientRef, learns the clinic's location", async () => {
    expect((await v1("post", "/pharma/visits", "mr").send({ partyType: "doctor", partyId: ids.doctor, lat: 0, lng: 0 })).status).toBe(400);
    expect((await v1("post", "/pharma/visits", "mr2").send({ partyType: "doctor", partyId: ids.doctor, ...GPS })).status).toBe(400); // not in mr2's list
    expect((await v1("post", "/pharma/visits", "admin").send({ partyType: "doctor", partyId: ids.doctor, ...GPS })).status).toBe(403); // no employee record

    const body = { partyType: "doctor", partyId: ids.doctor, ...GPS, productIds: [ids.product], samples: [{ productId: ids.product, quantity: 2 }], jointEmployeeId: ids.asm, feedback: "Discussed dosing", clientRef: "visit-abc-0001" };
    const first = data(await v1("post", "/pharma/visits", "mr").send(body));
    const again = data(await v1("post", "/pharma/visits", "mr").send(body));
    expect(again.id).toBe(first.id);
    expect(first).toMatchObject({ visitDate: today, partyName: "Dr. Kavita Rao", jointEmployeeName: "Arun Area" });
    expect(first.products).toEqual([{ id: ids.product, name: "Paracip 500" }]);
    expect(first.samples[0]).toMatchObject({ quantity: 2, productName: "Paracip 500" });
    expect(first.distanceM).toBeNull();
    expect(data(await v1("get", `/pharma/doctors/${ids.doctor}`, "mr"))).toMatchObject({ lat: GPS.lat, lng: GPS.lng });

    // The second call at the same clinic now measures the distance from it.
    const second = data(await v1("post", "/pharma/visits", "mr").send({ partyType: "chemist", partyId: ids.chemist, ...GPS }));
    expect(second.partyType).toBe("chemist");

    expect(data(await v1("get", "/pharma/visits", "asm"))).toHaveLength(2);
    expect(data(await v1("get", "/pharma/visits", "mr2"))).toHaveLength(0);
  });

  it("DCR: built from the day's visits, locks the day, approved only by a manager in the line", async () => {
    const day = data(await v1("get", "/pharma/dcr/day", "mr"));
    expect(day.counts).toEqual({ doctorCalls: 1, chemistCalls: 1, stockistCalls: 0 });
    expect(day.canSubmit).toBe(true);

    expect((await v1("post", "/pharma/dcr", "mr2").send({ date: today })).status).toBe(400); // field day without visits
    const dcr = data(await v1("post", "/pharma/dcr", "mr").send({ date: today, area: "South Delhi", remarks: "Good day" }));
    expect(dcr).toMatchObject({ status: "submitted", doctorCalls: 1, chemistCalls: 1 });
    expect((await v1("post", "/pharma/dcr", "mr").send({ date: today })).status).toBe(409);
    expect((await v1("post", "/pharma/visits", "mr").send({ partyType: "stockist", partyId: ids.stockist, ...GPS })).status).toBe(409); // the day is locked

    expect((await v1("post", `/pharma/dcr/${dcr.id}/approve`, "mr").send({})).status).toBe(403); // MRs cannot approve
    expect((await v1("get", `/pharma/dcr?toReview=true`, "asm")).body.data).toHaveLength(1);
    const rejected = data(await v1("post", `/pharma/dcr/${dcr.id}/reject`, "asm").send({ note: "Add the area" }));
    expect(rejected).toMatchObject({ status: "rejected", reviewNote: "Add the area", reviewedByName: "Arun Area" });
    const resubmitted = data(await v1("post", "/pharma/dcr", "mr").send({ date: today, area: "South Delhi, Saket" }));
    expect(resubmitted).toMatchObject({ id: dcr.id, status: "submitted", reviewNote: null });
    expect(data(await v1("post", `/pharma/dcr/${dcr.id}/approve`, "asm").send({}))).toMatchObject({ status: "approved" });

    const notes = data(await v1("get", "/notifications", "mr"));
    expect(notes.map((n: { title: string }) => n.title)).toEqual(expect.arrayContaining([`DCR approved: ${today}`, `DCR rejected: ${today}`]));
  });

  // ------------------------------------------------------------------ tour plans
  it("tour plan: draft, submit, rejected and fixed, approved; planned against actual", async () => {
    const empty = data(await v1("get", `/pharma/tour-plans/mine?month=${nextMonth}`, "mr"));
    expect(empty).toMatchObject({ id: null, status: "draft", editable: true });

    expect((await v1("put", "/pharma/tour-plans/mine", "mr").send({ month: nextMonth, days: [{ date: `${today}`, doctorIds: [ids.doctor] }] })).status).toBe(400); // not in that month
    expect((await v1("put", "/pharma/tour-plans/mine", "mr2").send({ month: nextMonth, days: [{ date: `${nextMonth}-02`, doctorIds: [ids.doctor] }] })).status).toBe(400); // not mr2's doctor

    const saved = data(await v1("put", "/pharma/tour-plans/mine", "mr").send({
      month: nextMonth,
      days: [
        { date: `${nextMonth}-02`, area: "Saket", doctorIds: [ids.doctor], chemistIds: [ids.chemist], jointEmployeeId: ids.asm },
        { date: `${nextMonth}-03`, workType: "meeting", area: "Head office" },
      ],
    }));
    expect(saved).toMatchObject({ status: "draft", dayCount: 2 });
    expect(saved.names[ids.doctor]).toBe("Dr. Kavita Rao");
    // A draft is visible only to its owner.
    expect((await v1("get", `/pharma/tour-plans/${saved.id}`, "asm")).status).toBe(404);

    data(await v1("post", `/pharma/tour-plans/${saved.id}/submit`, "mr"));
    expect((await v1("put", "/pharma/tour-plans/mine", "mr").send({ month: nextMonth, days: [] })).status).toBe(409);
    data(await v1("post", `/pharma/tour-plans/${saved.id}/reject`, "asm").send({ note: "Plan more doctors" }));
    expect(data(await v1("get", `/pharma/tour-plans/mine?month=${nextMonth}`, "mr"))).toMatchObject({ status: "rejected", editable: true, reviewNote: "Plan more doctors" });
    data(await v1("put", "/pharma/tour-plans/mine", "mr").send({ month: nextMonth, days: [{ date: `${nextMonth}-02`, doctorIds: [ids.doctor] }] }));
    data(await v1("post", `/pharma/tour-plans/${saved.id}/submit`, "mr"));
    expect((await v1("post", `/pharma/tour-plans/${saved.id}/approve`, "mr2").send({})).status).toBe(403);
    const approved = data(await v1("post", `/pharma/tour-plans/${saved.id}/approve`, "asm").send({}));
    expect(approved).toMatchObject({ status: "approved", dayCount: 1 });
    // Next month has not happened yet: nothing counts so far.
    expect(approved.adherence).toMatchObject({ planned: 0, met: 0, percent: null });
  });

  it("the dashboard is scoped: the ASM sees their team, the admin the company", async () => {
    const asm = data(await v1("get", "/pharma/dashboard", "asm"));
    expect(asm).toMatchObject({ scope: "team", masters: { doctors: 1, chemists: 1, stockists: 1, products: 1, fieldForce: 2 } });
    expect(asm.today.visits).toEqual({ doctor: 1, chemist: 1, stockist: 0 });
    expect(asm.doctorCoverage).toEqual({ covered: 1, total: 1, percent: 100 });
    expect(asm.leaders[0]).toMatchObject({ employeeName: "Meena Rep", total: 2 });
    const admin = data(await v1("get", "/pharma/dashboard", "admin"));
    expect(admin).toMatchObject({ scope: "company", masters: { fieldForce: 3 } });
    const mr2 = data(await v1("get", "/pharma/dashboard", "mr2"));
    expect(mr2.masters.doctors).toBe(0);
    expect(mr2.today.visits.doctor).toBe(0);
  });
});
