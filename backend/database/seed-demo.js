/**
 * npm run db:seed-demo -- --company <companyId>
 *
 * Fills one MARKETING company with demo data for testing, in every module: staff for each role,
 * products, distributors (some with portal logins), sales visits, follow-ups and call logs,
 * purchase requests in every status with payment proofs, customers with products and complaints
 * in every status, attendance with recorded routes, leave, expenses, holidays and payroll.
 *
 * It goes through the real API (validation, document numbers, status history, audit log), run in
 * this process against SUPABASE_DB_URL (backend/.env), with:
 *   - WhatsApp in log mode: nothing is sent to anyone (codes are read inside the process);
 *   - no push notifications and no background jobs (TTL sweep, auto check-out, retries).
 * Payment proofs and receipts go to this process's storage (STORAGE_DRIVER, default local disk).
 *
 * The company's existing Super Admin acts as the admin (a token is signed in-process; no password
 * needed, no extra account). Every demo login gets one password: DEMO_PASSWORD from the environment
 * (4 to 6 characters), or a random one printed once at the end. Run it once per company: it stops if the demo products
 * are already there.
 */
const path = require("path");
const crypto = require("crypto");
const { BACKEND_DIR, registerTypeScript, loadEnv } = require("./lib");

const arg = (name) => {
  const i = process.argv.indexOf(`--${name}`);
  return i > 0 ? process.argv[i + 1] : undefined;
};
const COMPANY = arg("company");
if (!COMPANY) {
  console.error("Usage: npm run db:seed-demo -- --company <companyId>");
  process.exit(1);
}
const PASSWORD = process.env.DEMO_PASSWORD || String(crypto.randomInt(100_000, 1_000_000)); // staff passwords have 4 to 6 characters
const MARKER_SKU = "DEMO-INV-1100";

Object.assign(process.env, loadEnv(), {
  WHATSAPP_PROVIDER: "log",
  WHATSAPP_RETRY_ENABLED: "false",
  SUPABASE_TTL_SWEEP: "false",
  LEAD_AUTO_CHECKOUT_ENABLED: "false",
  FCM_SERVICE_ACCOUNT: "",
  FCM_PROJECT_ID: "",
  REQUEST_LOG: "false",
});
registerTypeScript();

/** A made-up slip as a real picture, so payment proofs and receipts can be opened in the demo. */
const slip = (title) => {
  const line = (y, width) => `<rect x="40" y="${y}" width="${width}" height="14" rx="7" fill="#cbd5e1"/>`;
  return require(path.join(BACKEND_DIR, "node_modules/sharp"))(
    Buffer.from(
      `<svg xmlns="http://www.w3.org/2000/svg" width="480" height="640"><rect width="480" height="640" fill="#f8fafc"/><rect width="480" height="96" fill="#1e40af"/>` +
        `<text x="40" y="60" font-family="Arial, sans-serif" font-size="30" font-weight="700" fill="#fff">${title}</text>` +
        [140, 180, 220, 280, 320, 360, 420, 460].map((y, i) => line(y, [300, 380, 240, 340, 400, 260, 360, 200][i])).join("") +
        `<text x="40" y="580" font-family="Arial, sans-serif" font-size="22" fill="#64748b">Demo picture, not a real slip</text></svg>`,
    ),
  )
    .png()
    .toBuffer();
};
const day = (offsetDays = 0) => new Date(Date.now() + offsetDays * 864e5).toLocaleDateString("en-CA", { timeZone: "Asia/Kolkata" });
const today = day(0);

(async () => {
  const [PAYMENT_SLIP, RECEIPT] = await Promise.all([slip("Payment slip"), slip("Receipt")]);
  const request = require(path.join(BACKEND_DIR, "node_modules/supertest"));
  const { ValidationPipe, VERSION_NEUTRAL, VersioningType } = require(path.join(BACKEND_DIR, "node_modules/@nestjs/common"));
  const { NestFactory } = require(path.join(BACKEND_DIR, "node_modules/@nestjs/core"));
  const { configureDatabase } = require(path.join(BACKEND_DIR, "src/database/database"));
  configureDatabase();
  const { closePostgresDriver } = require(path.join(BACKEND_DIR, "src/database/pg/pg-driver"));
  const { AppModule } = require(path.join(BACKEND_DIR, "src/app.module"));
  const { ApiExceptionFilter } = require(path.join(BACKEND_DIR, "src/common/filters/api-exception.filter"));
  const { WhatsAppService } = require(path.join(BACKEND_DIR, "src/modules/notifications/application/whatsapp.service"));
  const { AdminAuthService } = require(path.join(BACKEND_DIR, "src/modules/super-admin/application/admin-auth.service"));
  const { SqlService } = require(path.join(BACKEND_DIR, "src/database/sql/sql.service"));

  const app = await NestFactory.create(AppModule, { logger: ["error"] });
  app.setGlobalPrefix("api");
  app.enableVersioning({ type: VersioningType.URI, defaultVersion: VERSION_NEUTRAL });
  app.useGlobalPipes(new ValidationPipe({ transform: true, whitelist: true, forbidNonWhitelisted: true }));
  app.useGlobalFilters(new ApiExceptionFilter());
  await app.init();
  const server = app.getHttpServer();

  // Codes (customer sign-up, complaint closing) are read here; the log provider sends nothing.
  const otps = [];
  const whatsapp = app.get(WhatsAppService);
  const notify = whatsapp.notify.bind(whatsapp);
  whatsapp.notify = async (input) => {
    if (input.otp) otps.push(input.otp);
    return notify(input);
  };

  const tokens = {};
  const call = (method, url, who) => {
    const r = request(server)[method](`/api/v1${url}`);
    return who ? r.set("Authorization", `Bearer ${tokens[who]}`) : r;
  };
  const ok = async (req, label) => {
    const res = await req;
    if (res.status < 200 || res.status >= 300) throw new Error(`${label}: ${res.status} ${JSON.stringify(res.body?.message ?? res.body)}`);
    return res.body.data;
  };
  const login = async (identifier, password) => (await ok(call("post", "/auth/login").send({ identifier, password }), `login ${identifier}`)).token;

  const report = [];
  const section = async (name, fn) => {
    try {
      const note = await fn();
      report.push(`OK    ${name}${note ? `: ${note}` : ""}`);
    } catch (e) {
      report.push(`FAIL  ${name}: ${e.message}`);
    }
  };

  try {
    // ------------------------------------------------------------ the company and its admin
    const sql = app.get(SqlService);
    const company = await sql.one(`SELECT id, name, status, industry FROM leads.companies WHERE id = $1`, [COMPANY]);
    if (!company) throw new Error(`No company with id ${COMPANY}`);
    if (company.industry === "pharma") throw new Error(`${company.name} is a pharma company; this script fills marketing companies.`);
    if (company.status !== "active") throw new Error(`${company.name} is not active.`);
    if (await sql.one(`SELECT 1 FROM leads.products WHERE company_id = $1 AND sku = $2`, [COMPANY, MARKER_SKU])) throw new Error(`${company.name} already has the demo data (product ${MARKER_SKU}).`);
    const auth = app.get(AdminAuthService);
    const admin = await auth.admins.findOne({ companyId: COMPANY, role: "super_admin", status: "active" }).lean();
    if (!admin) throw new Error(`${company.name} has no active Super Admin.`);
    tokens.admin = (await auth.switchCompany(String(admin._id), COMPANY)).token;
    console.log(`Filling ${company.name} (${COMPANY}) with demo data, acting as its Super Admin ${admin.email}...`);

    // -------------------------------------------------------------------------------- staff
    const ids = {};
    const staff = [
      ["sm", "Rohit Verma", "7300000101", "sales_manager", "Sales Manager", "Sales", 55000, null],
      ["ts", "Neha Gupta", "7300000102", "tele_sales", "Tele-Sales Executive", "Sales", 22000, "sm"],
      ["fs1", "Imran Sheikh", "7300000103", "field_sales", "Field Sales Executive", "Sales", 28000, "sm"],
      ["fs2", "Pooja Nair", "7300000104", "field_sales", "Field Sales Executive", "Sales", 27000, "sm"],
      ["sup", "Anil Deshmukh", "7300000105", "support_manager", "Service Manager", "Service", 48000, null],
      ["eng1", "Sanjay Yadav", "7300000106", "field_support", "Service Engineer", "Service", 26000, "sup"],
      ["eng2", "Vikas Meena", "7300000107", "field_support", "Service Engineer", "Service", 25000, "sup"],
      ["hr", "Kavita Joshi", "7300000108", "hr", "HR Executive", "HR", 35000, null],
    ];
    await section("Staff (8, one login per role)", async () => {
      for (const [key, name, mobile, roleCode, designation, department, fixedSalary, manager] of staff) {
        const body = { name, mobile, roleCode, designation, department, fixedSalary, password: PASSWORD, email: `${name.toLowerCase().replace(/ /g, ".")}.demo@example.com`, joiningDate: day(-200), weeklyOff: ["sunday"], address: "Jaipur, Rajasthan" };
        if (manager) body.managerId = ids[manager];
        const out = await ok(call("post", "/employees", "admin").send(body), `employee ${name}`);
        ids[key] = out.employee.id;
        tokens[key] = await login(mobile, PASSWORD);
      }
    });

    // ----------------------------------------------------------------------------- products
    const products = {};
    await section("Products (8, one inactive)", async () => {
      const list = [
        ["inv1100", "inverter", "Pure Sine 1100VA", "PS1100", MARKER_SKU, "Home inverter for 2-3 BHK", 6490],
        ["inv1500", "inverter", "Pure Sine 1500VA", "PS1500", "DEMO-INV-1500", "Inverter for shops and large homes", 8990],
        ["inv2500", "inverter", "Solar Hybrid 2.5kVA", "SH2500", "DEMO-INV-2500", "Solar-ready hybrid inverter", 18500],
        ["inv850", "inverter", "Square Wave 850VA", "SW850", "DEMO-INV-850", "Entry inverter", 3990],
        ["bat150", "battery", "Tall Tubular 150Ah", "TT150", "DEMO-BAT-150", "36-month warranty", 13250],
        ["bat200", "battery", "Tall Tubular 200Ah", "TT200", "DEMO-BAT-200", "48-month warranty", 16800],
        ["bat100", "battery", "Flat Plate 100Ah", "FP100", "DEMO-BAT-100", "Budget battery", 7450],
        ["old", "battery", "Short Tubular 120Ah (old)", "ST120", "DEMO-BAT-120-OLD", "Discontinued model", 9900],
      ];
      for (const [key, category, name, model, sku, description, price] of list) products[key] = (await ok(call("post", "/products", "admin").send({ category, name, model, sku, description, price }), `product ${sku}`)).id;
      await ok(call("patch", `/products/${products.old}/active`, "admin").send({ isActive: false }), "deactivate old product");
    });

    // ------------------------------------------------------------------------- distributors
    const dist = {};
    const city = {
      d1: [26.9124, 75.7873], d2: [26.4499, 74.6399], d3: [25.2138, 75.8648], d4: [24.5854, 73.7125],
      d5: [26.2389, 73.0243], d6: [28.0229, 73.3119], d7: [27.553, 76.6346], d8: [27.6094, 75.1399],
    };
    await section("Distributors (8, 3 with portal logins)", async () => {
      const list = [
        ["d1", "Sharma Power House", "Ramesh Sharma", "7300000201", "Jaipur", "302001", "fs1", "08AABCS1429B1ZB"],
        ["d2", "Gupta Electricals", "Sunil Gupta", "7300000202", "Ajmer", "305001", "fs1", null],
        ["d3", "Kota Battery World", "Mahesh Jain", "7300000203", "Kota", "324001", "fs1", null],
        ["d4", "Lake City Traders", "Farhan Ali", "7300000204", "Udaipur", "313001", "fs2", "08AAFCL2231K1Z5"],
        ["d5", "Sun City Inverters", "Deepak Bhati", "7300000205", "Jodhpur", "342001", "fs2", null],
        ["d6", "Bikaner Energy Point", "Gopal Swami", "7300000206", "Bikaner", "334001", "fs2", null],
        ["d7", "Alwar Power Solutions", "Manoj Yadav", "7300000207", "Alwar", "301001", "ts", null],
        ["d8", "Shekhawati Electric Co.", "Rakesh Saini", "7300000208", "Sikar", "332001", "ts", null],
      ];
      for (const [key, firmName, contactPerson, mobile, cityName, pin, exec, gstin] of list) {
        const body = { firmName, contactPerson, mobile, city: cityName, state: "Rajasthan", pin, address: `Main Market, ${cityName}`, assignedExecutiveId: ids[exec], remarks: "Demo distributor" };
        if (gstin) body.gstin = gstin;
        dist[key] = (await ok(call("post", "/distributors", "admin").send(body), `distributor ${firmName}`)).id;
      }
      for (const key of ["d1", "d2", "d4"]) {
        const portal = await ok(call("post", `/distributors/${dist[key]}/portal-access`, "admin").send({ enabled: true }), `portal ${key}`);
        const mobile = list.find((l) => l[0] === key)[3];
        tokens[key] = await login(mobile, portal.temporaryPassword);
        await ok(call("post", "/auth/change-password", key).send({ currentPassword: portal.temporaryPassword, newPassword: PASSWORD }), `password ${key}`);
        tokens[key] = await login(mobile, PASSWORD);
      }
    });

    // ------------------------------------------------- attendance and routes (field tracking)
    await section("Attendance today with recorded routes (field tracking)", async () => {
      const startIst = Math.max(Date.now() - 4 * 3600e3, new Date(`${today}T07:00:00+05:30`).getTime());
      const route = async (who, from, toward, end) => {
        await ok(call("post", "/attendance/tracking/consent", who).send({ granted: true, deviceLabel: "Demo phone" }), `consent ${who}`);
        const fixes = [];
        const steps = Math.max(2, Math.floor((end - from) / (5 * 60e3)));
        for (let i = 1; i <= steps; i++) {
          const f = i / steps;
          const wobble = Math.sin(i / 2) * 0.004;
          fixes.push({ lat: +(toward[0] * f + city.d1[0] * (1 - f) + wobble).toFixed(6), lng: +(toward[1] * f + city.d1[1] * (1 - f) - wobble).toFixed(6), accuracy: 12, recordedAt: new Date(from + (i * (end - from)) / (steps + 1)).toISOString(), source: "background" });
        }
        for (let i = 0; i < fixes.length; i += 40) await ok(call("post", "/attendance/tracking/fixes", who).send({ fixes: fixes.slice(i, i + 40) }), `fixes ${who}`);
        return fixes.at(-1);
      };
      // Field staff: GPS check-in, HR moves the check-in to the start of the shift, then the day's route.
      const field = [
        ["fs1", [26.8505, 75.8047], false],
        ["fs2", [26.95, 75.71], true],
        ["eng1", [26.88, 75.74], false],
        ["eng2", [26.98, 75.85], true],
      ];
      for (const [who, toward, checkOut] of field) {
        const inn = await ok(call("post", "/attendance/check-in", who).send({ mode: "field", lat: city.d1[0], lng: city.d1[1], accuracy: 10, notes: "Started from Jaipur office" }), `check-in ${who}`);
        await ok(call("post", "/attendance/corrections", "hr").send({ attendanceId: inn.id, checkInTime: new Date(startIst).toISOString(), reason: "Demo data: shift started in the morning" }), `correction ${who}`);
        const end = checkOut ? Date.now() - 20 * 60e3 : Date.now() - 60e3;
        const last = await route(who, startIst, toward, end);
        if (checkOut) await ok(call("post", "/attendance/check-out", who).send({ mode: "field", lat: last.lat, lng: last.lng, accuracy: 10 }), `check-out ${who}`);
      }
      for (const [who, out] of [["sm", true], ["ts", false], ["sup", false], ["hr", true]]) {
        await ok(call("post", "/attendance/check-in", who).send({ mode: "office" }), `check-in ${who}`);
        if (out) await ok(call("post", "/attendance/check-out", who).send({ mode: "office" }), `check-out ${who}`);
      }
      return "Imran and Sanjay are on duty now (live map); Pooja and Vikas checked out";
    });

    // ------------------------------------------------------------------------------- sales
    await section("Sales visits, follow-ups and call logs", async () => {
      const visit = (distributorId, employeeId, visitDate, purpose, priority = "normal") => ok(call("post", "/sales/visits", "sm").send({ distributorId, employeeId, visitDate, purpose, priority, instructions: "Check stock and collect the next order" }), `visit ${purpose}`);
      const checkIn = (v, who, key) => ok(call("post", `/sales/visits/${v.id}/check-in`, who).send({ lat: city[key][0] + 0.001, lng: city[key][1] + 0.001, accuracy: 15 }), "visit check-in");
      const plan = [
        ["fs1", "d1", "completed", "Monthly stock review", "high"],
        ["fs1", "d2", "reported", "New 2.5kVA hybrid demo", "normal"],
        ["fs1", "d3", "checked_in", "Payment follow-up", "urgent"],
        ["fs2", "d4", "completed", "Festive season order", "high"],
        ["fs2", "d5", "reported", "Battery replacement scheme", "normal"],
        ["fs2", "d6", "scheduled", "Introduce the 200Ah battery", "low"],
      ];
      for (const [who, d, end, purpose, priority] of plan) {
        const v = await visit(dist[d], ids[who], today, purpose, priority);
        if (end === "scheduled") continue;
        await checkIn(v, who, d);
        if (end === "checked_in") continue;
        await ok(call("post", `/sales/visits/${v.id}/report`, who).send({ notes: `${purpose}: the distributor wants more stock before the season. Shared the scheme and price list.`, transcriptLang: "hi-en", nextFollowupDate: day(3), productRequirements: [{ productId: products.bat150, quantity: 20 }, { productId: products.inv1100, quantity: 6, note: "Needs delivery in a week" }] }), "visit report");
        if (end === "completed") await ok(call("post", `/sales/visits/${v.id}/complete`, "sm"), "visit complete");
      }
      for (const [who, d, off, purpose] of [["fs1", "d1", 2, "Collect the signed order"], ["fs1", "d2", 5, "Display board installation"], ["fs2", "d4", 1, "Warranty claims pickup"], ["fs2", "d5", 6, "Quarterly review"]]) await visit(dist[d], ids[who], day(off), purpose);
      const cancelled = await visit(dist.d3, ids.fs1, day(1), "Shop closed visit");
      await ok(call("post", `/sales/visits/${cancelled.id}/cancel`, "sm").send({ reason: "Distributor is travelling this week" }), "visit cancel");
      const moved = await visit(dist.d6, ids.fs2, day(2), "Scheme briefing");
      await ok(call("post", `/sales/visits/${moved.id}/reschedule`, "sm").send({ visitDate: day(4), reason: "Distributor asked for Thursday" }), "visit reschedule");

      const calls = [
        ["fs1", "d1", "out", "Confirmed the order quantity"], ["fs1", "d2", "out", "Interested in the hybrid inverter"], ["fs1", "d3", "in", "Asked about a pending payment"],
        ["fs2", "d4", "out", "Will place the order next week"], ["fs2", "d5", "out", "Not reachable, call back"], ["ts", "d7", "out", "Interested, wants a visit"], ["ts", "d8", "out", "Asked for the price list"], ["ts", "d7", "in", "Called back about the scheme"],
      ];
      const callIds = {};
      for (const [who, d, direction, outcome] of calls) callIds[`${who}:${d}`] = (await ok(call("post", "/sales/call-logs", who).send({ distributorId: dist[d], direction, outcome, notes: outcome }), `call ${who}`)).id;
      // A call follow-up points at the call it came from.
      for (const [who, d, off, notes] of [["ts", "d7", 0, "Share the scheme on WhatsApp"], ["ts", "d8", 1, "Send the new price list"], ["fs2", "d5", 2, "Call back, was not reachable"], ["fs1", "d3", 0, "Payment reminder"]]) await ok(call("post", "/sales/followups", who).send({ distributorId: dist[d], source: "call", callLogId: callIds[`${who}:${d}`], dueDate: day(off), notes }), `follow-up ${who}`);
      const pending = await ok(call("get", "/sales/followups?status=pending", "fs1"), "follow-ups");
      if (pending[0]) await ok(call("post", `/sales/followups/${pending[0].id}/complete`, "fs1"), "follow-up complete");
      return "13 visits (completed, reported, checked in, scheduled, cancelled, rescheduled), 8 calls, follow-ups due today and later";
    });

    // --------------------------------------------------------------------------- purchases
    await section("Purchase requests in every status, with payment proofs", async () => {
      let n = 0;
      const utr = () => `UTRDEMO${Date.now().toString().slice(-6)}${String(++n).padStart(3, "0")}`;
      const create = async (who, items, remarks, distributorId) => (await ok(call("post", "/purchase-requests", who).send({ items, remarks, ...(distributorId ? { distributorId } : {}) }), `request ${remarks}`)).request;
      const pay = (who, pr, amount, method = "upi") => ok(call("post", `/purchase-requests/${pr.id}/payment-proof`, who).field("amount", String(amount)).field("method", method).field("paymentDate", today).field("utr", utr()).attach("file", PAYMENT_SLIP, "proof.png"), "payment proof");
      const submit = (who, pr) => ok(call("post", `/purchase-requests/${pr.id}/submit`, who), "submit");
      const it = (a, qa, b, qb) => [{ productId: products[a], quantity: qa }, ...(b ? [{ productId: products[b], quantity: qb }] : [])];

      const p1 = await create("d1", it("inv1100", 10, "bat150", 20), "Diwali stock");
      await pay("d1", p1, 186000, "neft");
      await submit("d1", p1);
      await ok(call("post", `/purchase-requests/${p1.id}/verify-payment`, "admin").send({ note: "Matched with the bank statement" }), "verify p1");
      await ok(call("post", `/purchase-requests/${p1.id}/approve`, "admin"), "approve p1");
      await ok(call("post", `/purchase-requests/${p1.id}/process`, "admin").send({ externalInvoiceRef: "INV-DEMO-0001" }), "process p1");

      const p2 = await create("d2", it("inv1500", 4, "bat200", 8), "Shop restock");
      await pay("d2", p2, 98000);
      await submit("d2", p2);
      await ok(call("post", `/purchase-requests/${p2.id}/verify-payment`, "admin").send({ note: "UPI received" }), "verify p2");
      await ok(call("post", `/purchase-requests/${p2.id}/approve`, "admin"), "approve p2");

      const p3 = await create("d4", it("bat150", 30), "Battery scheme order");
      await pay("d4", p3, 135000, "rtgs");
      await submit("d4", p3);

      const p4 = await create("d1", it("inv2500", 2), "Solar hybrid trial");
      await pay("d1", p4, 64000);
      await submit("d1", p4);
      await ok(call("post", `/purchase-requests/${p4.id}/reject-payment`, "admin").send({ reason: "The amount does not match the bank record" }), "reject payment p4");

      const p5 = await create("d2", it("inv850", 15), "Budget inverters");
      await pay("d2", p5, 72000);
      await submit("d2", p5);
      await ok(call("post", `/purchase-requests/${p5.id}/verify-payment`, "admin"), "verify p5");
      await ok(call("post", `/purchase-requests/${p5.id}/reject`, "admin").send({ reason: "Model out of stock this month; please order the 1100VA instead" }), "reject p5");

      await create("d4", it("bat100", 12, "inv1100", 3), "Draft for next month");
      const p7 = await create("d1", it("bat200", 5), "Duplicate order");
      await ok(call("post", `/purchase-requests/${p7.id}/cancel`, "d1").send({ reason: "Placed twice by mistake" }), "cancel p7");

      const p8 = await create("fs1", it("inv1100", 6, "bat150", 20), "Order taken on the visit", dist.d3);
      await pay("fs1", p8, 112000, "cheque");
      await submit("fs1", p8);
      return "8 requests: processed, approved, submitted, correction needed, rejected, draft, cancelled, and one from a sales visit";
    });

    // ------------------------------------------------------------- customers and complaints
    await section("Customers, their products and complaints in every status", async () => {
      const people = [
        ["c1", "Meena Rao", "7300000301", "12 MG Road, Jaipur", "Jaipur", "302001"],
        ["c2", "Arjun Singh", "7300000302", "45 Civil Lines, Ajmer", "Ajmer", "305001"],
        ["c3", "Fatima Khan", "7300000303", "8 Station Road, Kota", "Kota", "324002"],
        ["c4", "Vijay Kumawat", "7300000304", "22 Malviya Nagar, Jaipur", "Jaipur", "302017"],
        ["c5", "Sneha Agarwal", "7300000305", "3 Fatehpura, Udaipur", "Udaipur", "313004"],
      ];
      for (const [key, name, mobile, address, cityName, pin] of people) {
        otps.length = 0;
        await ok(call("post", "/customers/register").send({ name, mobile, password: PASSWORD, address, city: cityName, state: "Rajasthan", pin, companyId: COMPANY }), `register ${name}`);
        await ok(call("post", "/customers/register/verify").send({ mobile, otp: otps.at(-1) }), `verify ${name}`);
        tokens[key] = await login(mobile, PASSWORD);
      }
      const owned = {};
      const items = [
        ["c1", "inverter", "PS1100", "SN-DEMO-0001", -300, "d1"], ["c1", "battery", "TT150", "SN-DEMO-0002", -300, "d1"],
        ["c2", "inverter", "PS1500", "SN-DEMO-0003", -120, "d2"], ["c3", "battery", "TT200", "SN-DEMO-0004", -500, "d3"],
        ["c4", "inverter", "SH2500", "SN-DEMO-0005", -60, "d1"], ["c5", "battery", "TT150", "SN-DEMO-0006", -200, "d4"], ["c5", "inverter", "PS1100", "SN-DEMO-0007", -200, "d4"],
      ];
      for (const [who, category, model, serialNo, off, d] of items) owned[serialNo] = await ok(call("post", "/customer-products", who).send({ category, model, serialNo, purchaseDate: day(off), distributorId: dist[d] }), `product ${serialNo}`);
      for (const serial of ["SN-DEMO-0001", "SN-DEMO-0003", "SN-DEMO-0005"]) await ok(call("post", `/customer-products/${owned[serial].id}/warranty`, "sup").send({ status: "eligible", note: "Within warranty" }), "warranty eligible");
      await ok(call("post", `/customer-products/${owned["SN-DEMO-0004"].id}/warranty`, "sup").send({ status: "not_eligible", note: "Warranty ended" }), "warranty not eligible");

      const raise = (who, serial, category, description) => ok(call("post", "/complaints", who).send({ customerProductId: owned[serial].id, category, description }), `complaint ${serial}`);
      const assign = (c, eng, off = 0) => ok(call("post", `/complaints/${c.id}/assign`, "sup").send({ engineerId: ids[eng], scheduledDate: day(off) }), "assign");
      const visit = (c, eng) => ok(call("post", `/complaints/${c.id}/check-in`, eng).send({ lat: 26.9124, lng: 75.7873, accuracy: 10 }), "engineer check-in");

      await raise("c1", "SN-DEMO-0001", "inverter_not_working", "Inverter does not switch on after the power cut");
      await raise("c3", "SN-DEMO-0004", "battery_low_backup", "Backup has dropped to 30 minutes");
      const a = await raise("c2", "SN-DEMO-0003", "inverter_error_code", "Shows E04 and beeps continuously");
      await assign(a, "eng1", 1);
      const b = await raise("c4", "SN-DEMO-0005", "inverter_power_or_charging", "Not charging from the solar panel");
      await assign(b, "eng1");
      await visit(b, "eng1");
      const c = await raise("c5", "SN-DEMO-0006", "battery_not_charging", "Battery not charging fully");
      await assign(c, "eng2");
      await visit(c, "eng2");
      await ok(call("post", `/complaints/${c.id}/service-report`, "eng2").send({ diagnosis: "One cell is weak", actionTaken: "Checked the charging voltage", outcome: "pending", furtherAction: "Replace the battery under warranty" }), "report pending");
      const d = await raise("c1", "SN-DEMO-0002", "battery_discharge_or_not_working", "Battery drains overnight");
      await assign(d, "eng2");
      await visit(d, "eng2");
      await ok(call("post", `/complaints/${d.id}/service-report`, "eng2").send({ diagnosis: "Loose terminal", actionTaken: "Cleaned and tightened the terminals", outcome: "resolved" }), "report resolved");
      const e = await raise("c5", "SN-DEMO-0007", "other_inverter_battery", "Fan makes a loud noise");
      await assign(e, "eng1");
      await visit(e, "eng1");
      await ok(call("post", `/complaints/${e.id}/service-report`, "eng1").send({ diagnosis: "Dust in the cooling fan", actionTaken: "Cleaned the fan and the vents", outcome: "resolved" }), "report resolved 2");
      // The customer rates the service first; that sends them the code the engineer closes the complaint with.
      otps.length = 0;
      await ok(
        call("post", `/complaints/${e.id}/feedback`, "c5").send({
          rating: 4,
          comment: [
            "The engineer came the same day and was very polite.",
            "He cleaned the fan and the vents properly and the noise is gone.",
            "He also showed me how to keep the vents free of dust.",
            "Only wish he had called before coming.",
          ].join("\n"),
        }),
        "customer review",
      );
      await ok(call("post", `/complaints/${e.id}/verify-otp`, "eng1").send({ otp: otps.at(-1) }), "verify OTP");
      await ok(call("post", `/complaints/${e.id}/close`, "eng1"), "close");
      return "5 customers (they sign in on the customer app), 7 products, 7 complaints: open x2, assigned, in progress, pending, resolved, closed (with a 4-star customer review)";
    });

    // ---------------------------------------------------------- leave, expenses, holidays
    await section("Holidays, leave and expenses", async () => {
      for (const [holidayDate, name] of [["2026-12-25", "Christmas"], ["2027-01-01", "New Year"], ["2027-01-26", "Republic Day"], ["2027-03-22", "Holi"], ["2027-08-15", "Independence Day"], ["2027-10-02", "Gandhi Jayanti"]]) {
        const res = await call("post", "/holidays", "hr").send({ holidayDate, name });
        if (res.status !== 201 && res.status !== 200 && res.status !== 409) throw new Error(`holiday ${name}: ${res.status}`);
      }
      const leave = (who, from, to, leaveType, reason) => ok(call("post", "/leaves", who).send({ fromDate: day(from), toDate: day(to), leaveType, reason }), `leave ${who}`);
      const l1 = await leave("fs1", 8, 9, "casual", "Family function");
      await ok(call("post", `/leaves/${l1.id}/approve`, "hr").send({ note: "Approved" }), "approve leave");
      await leave("fs2", 3, 3, "sick", "Doctor appointment");
      const l3 = await leave("eng2", 12, 16, "earned", "Trip home");
      await ok(call("post", `/leaves/${l3.id}/reject`, "hr").send({ note: "Peak service season; please pick dates next month" }), "reject leave");
      await leave("ts", 20, 20, "other", "Exam");

      const receipt = async (who) => (await ok(call("post", "/uploads", who).field("scope", "receipt").attach("file", RECEIPT, "receipt.png"), "receipt upload")).key;
      const expense = async (who, off, category, amount, description, withReceipt) => ok(call("post", "/expenses", who).send({ expenseDate: day(off), category, amount, description, ...(withReceipt ? { receiptKey: await receipt(who) } : {}) }), `expense ${who}`);
      const e1 = await expense("fs1", -3, "Travel", 1450, "Jaipur to Ajmer and back", true);
      await ok(call("post", `/expenses/${e1.id}/approve`, "hr"), "approve e1");
      await ok(call("post", `/expenses/${e1.id}/reimburse`, "hr").send({ reference: "NEFT-DEMO-001" }), "reimburse e1");
      await expense("fs1", -1, "Food", 320, "Lunch on the Kota visit", false);
      const e3 = await expense("fs2", -2, "Travel", 860, "Udaipur local travel", true);
      await ok(call("post", `/expenses/${e3.id}/approve`, "hr"), "approve e3");
      const e4 = await expense("eng1", -4, "Spare parts", 2200, "Bought a fan locally", true);
      await ok(call("post", `/expenses/${e4.id}/reject`, "hr").send({ reason: "Parts must come from the store" }), "reject e4");
      await expense("eng2", 0, "Fuel", 450, "Bike fuel for service calls", false);
      return "6 holidays, 4 leave requests (approved, pending x2, rejected), 5 expenses (reimbursed, approved, rejected, submitted x2)";
    });

    await section("Payroll for this month", async () => {
      const month = today.slice(0, 7);
      const gen = await ok(call("post", `/payroll/generate?month=${month}`, "hr").send({}), "generate payroll");
      const list = await ok(call("get", `/payroll?month=${month}&limit=100`, "hr"), "payroll list");
      const imran = list.find((p) => p.employeeId === ids.fs1);
      if (imran) {
        await ok(call("patch", `/payroll/${imran.id}/adjustment`, "hr").send({ adjustments: 1500, note: "Sales incentive" }), "adjust");
        await ok(call("post", `/payroll/${imran.id}/approve`, "hr"), "approve payroll");
      }
      return `${gen.created} drafts for ${month}; Imran's has an incentive and is approved (none finalized, so you can test that)`;
    });
  } catch (e) {
    report.push(`STOP  ${e.message}`);
  } finally {
    await app.close();
    await closePostgresDriver(); // its idle connections would keep this process open for minutes
  }

  console.log("\n" + report.join("\n"));
  if (report.some((r) => r.startsWith("OK"))) {
    console.log(`\nDemo logins (one password for all): ${PASSWORD}${process.env.DEMO_PASSWORD ? " (from DEMO_PASSWORD)" : "  <- shown once"}`);
    console.log("  Staff (Employee app or dashboard, sign in with the mobile number):");
    console.log("    7300000101 Rohit Verma (Sales Manager)    7300000102 Neha Gupta (Tele-Sales)");
    console.log("    7300000103 Imran Sheikh (Field Sales)     7300000104 Pooja Nair (Field Sales)");
    console.log("    7300000105 Anil Deshmukh (Support Mgr)    7300000106 Sanjay Yadav (Engineer)");
    console.log("    7300000107 Vikas Meena (Engineer)         7300000108 Kavita Joshi (HR)");
    console.log("  Distributor portal (/#/portal): 7300000201 Sharma Power House, 7300000202 Gupta Electricals, 7300000204 Lake City Traders");
    console.log("  Customers (customer app): 7300000301 to 7300000305");
  }
  process.exitCode = report.some((r) => !r.startsWith("OK")) ? 1 : 0;
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
