# Movement Tracking — backend

The Movement Tracking API: field agents, leads, regions, attendance (check-in / check-out), GPS
movement tracking and supervisor tools, for **many companies** on one server. A **platform owner**
creates each company and its **Super Admin**; each Super Admin manages only their own company.
No UI here: the web dashboard lives in `../admin-dashboard` and the field app is built separately, both
on the API below.

Stack: NestJS 11 and Postgres (Supabase) through the model layer in `src/database`, with its own
migration tools in `database/`. Every route lives under `/api`; the lead system's routes are
`/api/lead-collection/...`.

## Folders

| Path | What it is |
| --- | --- |
| `src/modules/lead-collection/` | The lead system: leads, field agents, regions, attendance, GPS tracking, supervisors |
| `src/modules/super-admin/` | Console sign-in (platform owner and Super Admins), password change |
| `src/modules/platform/` | The platform owner's API: companies and their Super Admin accounts |
| `src/modules/uploads/` | Cloudinary uploads (agent photos / documents) |
| `src/database/` | Postgres model layer + `pg/registry.generated.ts` (table map) |
| `database/` | `migrate.js`, `verify.js`, `backup.js`, `restore.js`, `generate.js` and `migrations/` |
| `test/movement-tracking.pg-spec.ts` | Whole-API test on a fresh, throw-away Postgres, including company isolation |
| `test/companies-upgrade.pg-spec.ts` | Upgrading a database from before companies (migration 0003) |

## First run (local)

1. **Create the database.** A new Supabase project (use its *Session pooler* URL, port 5432) or a
   local Postgres database. It must be a new, empty database.
2. **Settings.** Copy `.env.example` to `.env` and fill it in: the database URL in
   `SUPABASE_DB_URL`, two random secrets, the platform owner login and the Cloudinary keys.
   `.env.example` explains every setting. Never commit `.env`.
3. **Install and create the tables:**
   ```bash
   npm install
   npm run db:migrate     # creates the 7 tables in schema "leads"
   npm run db:verify      # optional: confirms the layout
   ```
4. **Start:** `npm run start:dev` (watch mode) or `npm run build && npm run start:prod`.
   The API listens on `http://localhost:5100/api`; API docs at `/api/docs`; health at `/api/health`.

## Companies, platform owner and Super Admins

| Who | Does | Routes |
| --- | --- | --- |
| **Platform owner** (one account, the higher authority) | Creates companies, each with its Super Admin; adds more Super Admins; resets their passwords; suspends a company or a Super Admin. Sees each company's totals, never its staff, leads or tracking | `/api/platform/*` |
| **Super Admin** (one or more per company) | Everything inside their own company: staff, leads, regions, attendance, tracking | `/api/lead-collection/admin/*` |
| **Staff** (field agents, lead executives, supervisors, verifiers) | As before, inside their own company | `/api/lead-collection/agent/*`, `/supervisor/*` |

How companies are kept apart:
- Every staff account, lead, region, attendance row and GPS point stores its `companyId`. The
  company always comes from the signed-in account, never from the request, and every query filters
  on it. Another company's record answers **404**, as if it did not exist.
- Regions are per company: two companies may both add the same district.
- A mobile number (staff sign-in) and an admin email are unique across **all** companies, because
  that is what people sign in with. Reusing one gives 409.
- Suspending a company signs out its Super Admins and staff at once and blocks their sign-in until
  it is activated again. Nothing is deleted.

Modules per company (companies pay for different parts):
- The platform owner switches each module on or off per company: `sales` (distributors, visits,
  follow-ups, calls), `orders` (purchase requests, payments, products, distributor portal),
  `service` (complaints, customers, customer app), `hr` (attendance, route tracking, expenses,
  leave, holidays, payroll) and `field_tracking` (the lead pages and the field-agent app). Dashboard,
  employees, roles, reports of the modules that are on, notifications and the audit log are always on.
- `PUT /api/platform/companies/:id` with `{ "modules": [...] }` lists every module the company may
  use; `POST companies` takes the same list (leave it out for all). Stored as
  `companies.disabled_modules` (migration 0012); NULL or empty means every module, so existing
  companies keep everything.
- It takes effect on the next request, without signing anyone out: a switched-off module answers
  **403** with `"code": "MODULE_DISABLED"` for everyone in the company, the Super Admin too
  (`@RequireModule(...)` on the `/api/v1` controllers; `FieldTrackingGuard` on
  `/api/lead-collection/admin/*`). Distributors cannot sign in without `orders`, customers without
  `service`, field agents without `field_tracking`. Nothing is deleted; switching it on again
  restores access, open sessions included.
- `GET /api/auth/me` (console) returns the company's `modules`, and `GET /api/v1/auth/me` returns
  `modules`, so the dashboard and the apps show only what is on.

Platform owner:
- On first start, if no platform owner exists, one is created from `PLATFORM_OWNER_EMAIL`,
  `PLATFORM_OWNER_PASSWORD` and `PLATFORM_OWNER_NAME` in `.env`. Later edits to these never change
  the existing account. (`SUPER_ADMIN_*` settings are no longer used: Super Admins are created by
  the platform owner.)
- Routes (platform owner token): `GET`/`POST companies`, `GET`/`PUT companies/:id`
  (`{ name, status: "active" | "suspended", contactPerson, contactEmail, contactPhone, notes, modules }`),
  `POST companies/:id/admins` (`{ name, email, password? }`), `PUT admins/:adminId`
  (`{ name, email, status }`), `POST admins/:adminId/reset-password` (`{ password? }`).
  `POST companies` takes `{ name, ..., adminName, adminEmail, adminPassword? }` and creates the
  company with its first Super Admin. Without a password, a strong one is generated and returned
  once as `temporaryPassword`.

Sign-in (both kinds of admin):
- `POST /api/auth/login` with `{ "email", "password" }` → `data.token` and `data.admin`, whose
  `role` is `platform_owner` or `super_admin`; a Super Admin's also carries `company`
  (`{ id, name, status, modules }`). Send the token as `Authorization: Bearer <token>`.
- A Super Admin token gets 403 on `/api/platform/*`, and the platform owner's gets 403 on
  `/api/lead-collection/admin/*`.
- Change the password after the first sign-in: `POST /api/auth/change-password` with
  `{ "currentPassword", "newPassword" }` (6+ characters). This signs out every other session and
  returns a new token.
- A Super Admin token never works on field-agent routes, and a field-agent token never works on
  admin routes (separate secrets, issuer, audience and scope).

## API map

All responses are `{ "success": true, "data": ... }`. Request bodies are validated; unknown fields
are rejected.

**Admin sign-in** (platform owner and Super Admins) — `POST /api/auth/login`, `GET /api/auth/me`, `POST /api/auth/change-password`

**Platform owner** (`/api/platform`, platform owner token) — see *Companies, platform owner and Super Admins* above.

**Super Admin console** (`/api/lead-collection/admin`, Super Admin token; everything is limited to the admin's own company)

| Area | Routes |
| --- | --- |
| Leads | `GET leads`, `GET leads/stats`, `GET leads/:id`, `POST leads`, `PUT leads/:id`, `DELETE leads/:id`, `POST leads/:id/assign` (`{ agentId }`, `null` unassigns), `POST leads/:id/approve` · `reject` · `convert` · `reopen` (`{ note }`) |
| Regions | `GET regions`, `POST regions` (`{ state, district }`), `DELETE regions?state=&district=` |
| Field agents | `GET users`, `GET users/:id`, `POST users`, `PUT users/:id`, `POST users/:id/reset-password`, `DELETE users/:id` |
| Attendance | `GET attendance/summary`, `GET attendance/agent/:id` |
| Tracking | `GET tracking/live`, `GET agents/:agentId/tracking`, `GET agents/:agentId/tracking/history`, `GET agents/:agentId/shifts/:attendanceId/route` |

**Field agents** (lead app)

| Area | Routes |
| --- | --- |
| Sign-in | `POST /api/lead-collection/auth/login` (`{ phone, password }`), `GET /api/lead-collection/auth/me`. Both return `features`: the visit steps this server can do (see *A field agent's visit* below) |
| Leads | `/api/lead-collection/agent/leads`: `GET`, `GET stats`, `GET field-agents`, `GET :id`, `POST`, `PUT :id`, `DELETE :id`, `POST :id/assign` (lead executives and supervisors), `POST :id/complete` (field agents, after updating the lead: `{ location: { lat, lng, accuracy? }, images: [url], note? }`) |
| Visits | on a lead that is the agent's own: `POST :id/check-in`, `POST :id/check-out` (`{ location: { lat, lng, accuracy? } }`), `POST :id/send-otp`, `POST :id/verify-otp` (`{ otp }`), `POST :id/review-request`, `GET :id/review-status` |
| Attendance | `/api/lead-collection/agent/attendance`: `POST check-in` (`{ coords: { lat, lng, accuracy } }`), `POST check-out`, `GET today`, `GET history` |
| Tracking | `/api/lead-collection/agent/tracking`: `GET`/`POST consent`, `POST fixes` (batch of up to 100 GPS points, `recordedAt` in UTC ISO), `GET today`, `GET day`, `GET history` |
| Uploads | `POST /api/lead-collection/agent/uploads` (multipart `file`) |

**Field supervisors** (agent token with role `field_supervisor`) — `/api/lead-collection/supervisor`:
`GET dashboard`, `GET`/`POST agents`, `GET`/`PUT`/`DELETE agents/:agentId`,
`POST agents/:agentId/reset-password`, `GET agents/:agentId/leads`, `GET`/`PUT agents/:agentId/leads/:leadId`,
`GET attendance/summary`, `GET agents/:agentId/attendance`, `GET agents/:agentId/shifts/:attendanceId/route`,
`GET agents/:agentId/tracking`, `GET agents/:agentId/tracking/history`, `GET tracking/live`.

**Lead executives** (agent token with role `lead_executive`) sign in like field agents
(`POST /api/lead-collection/auth/login`), add leads with `POST /agent/leads` and assign them to a
field agent: `assignedAgentId` on create / update, or `POST /agent/leads/:id/assign` with
`{ agentId }` (`null` unassigns). `GET /agent/leads/field-agents` lists who they can choose.

Assignment rules:
- Only lead executives, supervisors and the Super Admin assign, and only to agents of the same company. A field agent who sends a different
  `assignedAgentId` gets 403; sending the current one back unchanged is fine.
- The assignee must be an active `field_agent`. Lead executives and supervisors may only pick agents
  of their own district, and only while the lead is `pending`.
- The assignee's name and code are read from their account (`assignedAgentName` /
  `assignedAgentCode` sent by a client are ignored).
- A field agent sees their own and their assigned leads in any district, and can delete only leads
  they added themselves.

### A field agent's visit

Check in at the shop → the customer's OTP → update the lead → check out → ask for the customer's review → complete.
The app offers only the steps in `features`: `{ visitCheckIn: true|false, customerOtp, customerReview: "off"|"optional"|"required" }`.

- **Check-in / check-out:** saved as `visit` on the lead, with both positions and the distance from the shop. One
  open visit at a time. `LEAD_VISIT_CHECK_IN=false` hides it.
- **OTP:** sent to the phone on the lead; the customer tells it to the agent. 6 digits, 10 minutes, 5 tries, 30
  seconds between sends, 3 an hour for a lead and 10 for a phone. Only a hash is stored (`lead_otps`, migration 0028).
  With `LEAD_OTP_REQUIRED=true` an update is refused without it, except on a lead without a valid phone number.
- **Review:** a WhatsApp link to `DASHBOARD_URL/lead-review/<token>`, no sign-in; the signed link is the proof
  (`GET`/`POST /api/lead-collection/public/reviews/:token`, `{ rating, comment? }`). Customers who use the customer app
  find the same visit there and confirm the review with an OTP (`/api/v1/visit-reviews`). It can be given once, in
  either place, also after the lead was completed. With `LEAD_REVIEW_REQUIRED=true` completing waits for it.
- Without a WhatsApp provider that delivers (`WHATSAPP_PROVIDER=log`) the OTP and the review are `off`.

Rules: check-in needs GPS coordinates; shifts left open are closed 9 hours
after check-in (`LEAD_AUTO_CHECKOUT_ENABLED=false` turns this off); raw GPS points are kept 180 days.

## Eco Sor Business Operations API (`/api/v1`)

Distributors, purchase requests and payment verification, sales visits, customer complaints with OTP closure, HR and payroll (spec: `docs/Eco_Sor_SRS_V2.docx`). Swagger lists every route at `/api/docs`.

- **Sign in:** `POST /api/v1/auth/login` with `{ identifier, password }` (email or 10-digit mobile). Staff, distributors and customers use the same endpoint; `GET /api/v1/auth/me` returns the role and permissions, `partnerType` for a distributor login (`distributor` or `dealer`; the role is `distributor` for both) and `features`, the extra parts of the customer app this server can do (`visit_reviews`). A company Super Admin's console token also works on `/api/v1/*`, as the `admin` role. Sessions last `ECO_JWT_EXPIRES_IN` (default 8h); deactivating a user, logging out or changing the password ends them at once.
- **Authorization:** every route is checked on the server by `@RequireRoles` / `@Permissions` (modules/rbac). The nine roles and their default permissions are in `rbac.constants.ts`; they are created for each company on first use and editable with `PUT /api/v1/roles/:id/permissions`. A new default permission needs a higher `GRANTS_VERSION` and an entry in `GRANTS_ADDED`: companies then get just that one, and what their admin took away stays away.
- **Ownership:** a distributor sees only its own requests and payments, tele/field sales only their assigned distributors, an engineer only their assigned complaints, a customer only their own. Anything else is "not found".
- **Data access:** these tables are SQL-managed (migrations 0004+), so the modules use raw SQL through `SqlService` (real transactions, `FOR UPDATE` row locks, partial unique indexes), not the Mongoose-style models. Never add a `NOT NULL` column to a model-backed table such as `lead_users` without a default trigger: the model layer inserts NULL for registered columns it does not set (see 0011).
- **Audit:** every state change calls `AuditService.log(...)` inside the same transaction; `audit_logs` is append-only (`GET /api/v1/audit-logs`, admin).
- **Purchase requests:** state machine in `modules/purchases/domain/purchase-state.ts`. `Idempotency-Key` header on `POST /purchase-requests`; approval needs a verified payment and runs under a row lock; a verified UTR can never be allocated twice.
- **Private files:** payment proofs and receipts go to private storage (`STORAGE_DRIVER=local|s3`) and are opened only through short-lived signed links (`GET /payments/:id/proof-url`, `GET /uploads/url`). **On Render use `s3`:** `local` files are lost there at every deploy and restart, and on a free server each time it goes to sleep (after 15 minutes without visitors).
- **Route recording on duty:** the Employee app sends its points to `POST /api/v1/attendance/tracking/fixes` (batches of up to 100) between check-in and check-out, after the person agrees once (`POST /attendance/tracking/consent`; `GET /attendance/tracking` gives consent, duty and today's km). It reuses the field-agent tracking (`LeadTrackingService`, exported by `LeadCollectionModule`): same `lead_location_pings` table, filters, duplicate guard and distance rules, so points outside the shift are dropped and repeats ignored. Check-out saves the day's `distance_km`. HR, managers and admin read `GET /attendance/live` and `GET /attendance/:id/route` (the person can read their own route).
- **WhatsApp:** `WHATSAPP_PROVIDER=log|meta|interakt|gupshup|aknexus` (credentials in env only; `aknexus` sends plain text with `WHATSAPP_INSTANCE_ID` and `WHATSAPP_API_KEY` = its Access Token; the words are `TEXT_MESSAGES` in `whatsapp-providers.ts`). Every message is saved in `whatsapp_logs`; failures are retried up to 3 times every minute. One-time codes are never stored or logged and are never retried.
- **Complaints:** raised by the customer (`POST /complaints`), or by a distributor or dealer for their customer (`POST /complaints/for-customer`; a dealer is a distributor record with `partnerType: dealer`, same portal). Support, and distributors and dealers for their own customers, assign the engineer (`GET /complaints/engineers`, `POST /complaints/:id/assign` / `reassign`, permission `complaints.assign`). Closing always goes: service report `resolved` -> the customer gets a rating request (app and WhatsApp link `DASHBOARD_URL/rate/<token>`, no sign-in) -> their rating (`POST /complaints/:id/feedback` or `POST /complaint-ratings/:token`) sends the OTP to their WhatsApp -> the engineer, support, distributor or dealer enters it (`verify-otp`, then `close`). Without a rating given after the last report no OTP is sent and `close` is refused. A rated complaint whose OTP is not given closes by itself after `COMPLAINT_AUTO_CLOSE_DAYS` (default 2, 0 = never; checked every 10 minutes); an unrated one stays open. See `ComplaintClosureService`.
- **Push notifications:** the Employee, customer and distributor apps and the web dashboard register their Firebase (FCM) token after sign-in with `POST /api/v1/notifications/devices` (`{ token, platform: android|ios|web, app: employee|customer|distributor|web }`; table `push_devices`, migrations 0013 and 0029); a phone can take itself off with `POST /api/v1/notifications/devices/remove`. A logout, password change or password reset ends every session and forgets all of the person's phones. Every in-app notification is then also pushed to the person's phones (FCM HTTP v1 with a service account, no SDK) once `FCM_SERVICE_ACCOUNT` is set; without it nothing is sent, and tokens are still saved. A failed push is not retried (the in-app notification is there either way); tokens Firebase reports as gone are deleted. Who gets one: customers about their complaints, the creator of a purchase request about its progress, a distributor about its shipments and its customers' complaints, an engineer about a new or reassigned job (`job_assigned`), and a sales executive about a new or rescheduled visit (`visit_assigned`).
- **Tests:** `npm test` (rules), `npm run test:pg` (`test/eco-flow.pg-spec.ts` runs the whole API on a real Postgres, `test/field-visit.pg-spec.ts` a field agent's visit).

## Deploying (separate server)

1. Server env: everything in `.env.example`, with `NODE_ENV=production`, the production database
   URL, `CORS_ORIGINS` (the web dashboard's URL(s); required), `TRUST_PROXY=true` behind nginx, and no
   `SWAGGER_ENABLED=true`: that opens the API docs to everyone. `JWT_SECRET` and `LEAD_JWT_SECRET`
   must be 32+ characters (the API refuses to start otherwise).
2. Each deploy:
   ```bash
   npm ci
   npm run build
   npm run db:migrate     # before restarting: the API refuses to start if tables and code disagree
   npm run start:prod     # or: pm2 start dist/main.js --name movement-tracking-api
   ```
3. `GET /api/health/live` = process up; `GET /api/health` = database reachable too.

Node 22.15 up to 24 (`engines` in `package.json`). Render reads it from there, unless `NODE_VERSION` is set in its environment.

### Upgrading a server from before companies

1. Add `PLATFORM_OWNER_EMAIL`, `PLATFORM_OWNER_PASSWORD` (6+ characters) and `PLATFORM_OWNER_NAME`
   to the server's environment. Use an email that is **not** the existing Super Admin's.
2. Deploy as usual. `npm run db:migrate` applies `0003_companies.sql`, which puts the existing
   Super Admin(s), staff, leads, regions, attendance and GPS points into one company called
   **Default company**. They keep signing in as before and see the same data.
3. Sign in to the dashboard as the platform owner, rename *Default company*, and add the other
   companies. `SUPER_ADMIN_*` can be removed from the environment.

### First release with Argon2id (migration 0030)

1. Make a backup (below) and run `npm run db:migrate`. The API also starts without migration 0030, but then background
   jobs, remembered saves and response times stay on one server and are lost at a restart.
2. Set `PASSWORD_UPGRADE_ON_LOGIN=false` for this release. Older releases cannot read Argon2id: without it, everyone who
   signed in on the new release would be locked out if you went back. New and changed passwords are Argon2id at once.
3. When the release has run well for a few days, remove the setting. Hashes are then replaced as people sign in.

### Deploying with automatic rollback

Render keeps the old version when a new one does not build, start or reach the database, if the service has the health
check path `/api/health/ready` (Settings > Health Checks, or `render.yaml`). `tools/deploy-backend.mjs` also catches a
version that starts but does not work: it deploys, watches the API for 5 minutes, and puts the old version back after
three failed checks in a row or when more than 5% of the requests fail.

```bash
RENDER_API_KEY=... RENDER_SERVICE_ID=srv-... API_URL=https://<your-api>/api METRICS_TOKEN=... node tools/deploy-backend.mjs
node tools/deploy-backend.mjs --rollback     # the same settings: only put the previous version back
```

The same from GitHub: Actions > *Deploy the API* > Run workflow. It needs the secrets `RENDER_API_KEY` and `METRICS_TOKEN`
and the variables `RENDER_SERVICE_ID` and `API_URL` (repository Settings > Secrets and variables > Actions). A rollback
changes the code, never the database, which is why migrations only add.

## Backups

```bash
BACKUP_PASSPHRASE=... npm run db:backup                                    # writes backups/movement-tracking-<time>.sql.gz.enc
BACKUP_PASSPHRASE=... RESTORE_DATABASE_URL=... npm run db:restore -- <file>  # into a new, empty database
```

- The backup reads the database in `SUPABASE_DB_URL` as it was at one moment, while the API runs. A restore makes the
  tables with the migrations, loads the rows and checks them. It refuses a database that has something in it.
- **Every night:** `.github/workflows/backup.yml` makes an encrypted backup at 02:00 (India), restores it into an empty
  Postgres to prove that it works, and keeps it for 30 days in GitHub. To switch it on (repository Settings > Secrets and
  variables > Actions): the secrets `BACKUP_DATABASE_URL` (the Session pooler address: GitHub cannot reach the direct one)
  and `BACKUP_PASSPHRASE` (20+ characters), and the variable `BACKUPS_ENABLED` = `true`. Then run it once by hand
  (Actions > *Back up the database* > Run workflow). GitHub sends an email when a night fails. The workflow must be on the
  main branch, together with all migrations the database has.
- **While the repository is public** anyone could download the backups from GitHub. So they go only to your bucket (next
  point), and without a bucket none is made. GitHub also switches nightly jobs of a public repository off after 60 days
  without a change in it.
- **A copy in a private S3-compatible bucket** (7 days and 12 months): the variables `BACKUP_S3_BUCKET`,
  `BACKUP_S3_ENDPOINT`, `BACKUP_S3_REGION` and the secrets `BACKUP_S3_ACCESS_KEY`, `BACKUP_S3_SECRET_KEY`.
- **Write the passphrase down** somewhere safe. Without it nobody can open the backups.
- Not in a backup: photos (Cloudinary) and private files (the storage bucket).
- After a restore: `npm run db:migrate` if the code is newer, then point `SUPABASE_DB_URL` to the new database.

## Running several servers

The API keeps nothing a second server would miss, so you can run as many as you like behind a load balancer; no
"sticky sessions" are needed.

| What | Where it is kept |
| --- | --- |
| Sign-ins | in the token (or the dashboard's cookie), checked against the database |
| Cache, rate limits | Redis (`REDIS_URL`); without it in each server's memory |
| Background jobs, timed work, remembered saves (`Idempotency-Key`), response times | Postgres, migration 0030 |
| Payment proofs and receipts | the bucket (`STORAGE_DRIVER=s3`). `local` keeps them on one server's disk |

So before the second server: `REDIS_URL` and `STORAGE_DRIVER=s3`. On Render: Scaling > number of instances (paid plans);
`render.yaml` has the rest. Behind your own nginx: `TRUST_PROXY=true` and:

```nginx
upstream movement_tracking {
  least_conn;
  server 10.0.0.11:5100 max_fails=3 fail_timeout=10s;
  server 10.0.0.12:5100 max_fails=3 fail_timeout=10s;
  keepalive 32;
}
server {
  listen 443 ssl;
  client_max_body_size 12m;            # the largest upload is 10 MB
  location /api/ {
    proxy_pass http://movement_tracking;
    proxy_http_version 1.1;
    proxy_set_header Connection "";
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-For $remote_addr;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_read_timeout 250s;           # longer than the longest upload
  }
}
```

A server that stops first finishes its requests and jobs. Behind a balancer that asks `/api/health/ready` (HAProxy, AWS,
Kubernetes; plain nginx does not), set `SHUTDOWN_DRAIN_SECONDS=15`: the server says "not ready" for that long before it closes.

Each server opens up to `SUPABASE_POOL_MAX` + `ECO_PG_POOL_MAX` connections (15): keep the sum below your Supabase limit.

## Speed, errors and traces

- **Response times:** `GET /api/platform/performance` (platform owner sign-in) gives p50, p95 and p99 per route, kept for 14 days. When
  the p95 of 5 minutes goes above `P95_ALERT_MS`, the log gets a warning and `ALERT_WEBHOOK_URL` a message.
- **Logs:** in production one JSON line per request, with the request id that is also in the `X-Request-Id` header and in every
  error answer. Passwords, tokens, codes and search texts are never written.
- **Traces:** set `OTEL_EXPORTER_OTLP_ENDPOINT` and `OTEL_EXPORTER_OTLP_HEADERS`; each trace shows a request with its queries
  and calls to other services.
- **When another service is down:** after 5 failures in a row WhatsApp, push, photo storage and file storage are left alone for
  30 seconds, so requests fail fast instead of waiting. `GET /api/platform/performance` shows which.
- **Saving twice:** any `POST`, `PUT`, `PATCH` or `DELETE` may send an `Idempotency-Key` (8 to 128 characters). The same key
  gives the first answer again for a day, with `Idempotent-Replayed: true`, instead of saving a second time.

## Push notifications (Firebase Cloud Messaging)

One push system serves the Eco Sor Employee and Customer apps, the distributor app, the web dashboard
and the Movement Tracking field app: `PushService` + `FcmClient` (FCM HTTP v1, no SDK) and the
`leads.push_devices` table (migrations 0013, 0016 and 0029). Super Admins get theirs
in the admin app (migration 0034); the platform owner has no notifications. Every notification goes through `WhatsAppService.notify()`: it writes
the in-app row in `leads.notifications` (what the app's notification list shows) and pushes it, in
the background, to every phone of that person. A failed push is not retried (the in-app
notification is there either way); tokens Firebase reports as gone are deleted at once. A phone
can belong to one person at a time: registering a token again moves it.

Sent automatically:

| Event | When | To |
|---|---|---|
| `lead_assigned` / `lead_reassigned` | a lead is created with, assigned or reassigned to a field agent (only when the agent actually changes) | the new agent |
| `job_assigned` | a service complaint is assigned or reassigned to an engineer | the engineer |
| `visit_assigned` | a sales visit is assigned or rescheduled | the sales executive |
| `leave_approved` / `leave_rejected` | a leave is decided | the employee |
| `leave_requested` / `expense_requested` | an employee applies for leave or sends an expense | HR and the employee's manager (with the approve permission); the admins if there is nobody |
| `expense_approved` / `expense_rejected` | an expense is decided | the employee |
| `payslip_ready` | a payroll row is finalized | the employee |
| `followup_due` | `FOLLOWUP_REMINDER_CRON` (default every hour 09:00-18:00 IST) | sales staff with pending follow-ups due today, once a day |
| `complaint_cancelled` | the customer cancels their complaint, or deletes their account while it is open | its engineer, the distributor or dealer, the support managers |
| `complaint_registered` / `complaint_reopened` | a customer raises a complaint / a complaint is reopened | the support managers |
| `complaint_registered` | a customer raises a complaint | also the distributor or dealer who sold the product |
| `shipment_rejected` / `shipment_cancelled` | a delivery fails / a shipment is cancelled | the distributor and who placed the order |
| `invoice_ready` | the invoice of an order is made (`POST /purchase-requests/:id/invoice`) | the distributor and who placed the order |
| `attendance_reminder` | `ATTENDANCE_REMINDER_CRON` (default 09:30 Mon-Sat IST) | active staff with a phone who have not checked in (not on company holidays; once a day) |
| `admin_announcement` | an admin posts an announcement | every active user, or only the given roles |
| existing events with a user (complaint registered, purchase request progress, ...) | as before | that user |

Endpoints:

| Method | Path | Who |
|---|---|---|
| POST | `/api/v1/notifications/devices` (`{ token, platform, app: employee\|customer\|distributor\|web }`), `/devices/remove` | Eco Sor apps, distributor app and dashboard, after sign-in / at sign-out |
| POST / PUT / DELETE | `/api/lead-collection/agent/device-token` (`{ fcmToken, platform?, oldToken? }`) | field app: register / refresh / remove on logout |
| GET | `/api/lead-collection/agent/notifications` (`?unread=true&page=&limit=`) | field app history |
| POST | `/api/lead-collection/agent/notifications/:id/read`, `.../read-all` | field app |
| POST / GET | `/api/lead-collection/admin/announcements` | console: super_admin, hr, executive |
| POST / GET | `/api/v1/notifications/announcements` | Eco Sor company admin |

### Deploying push on Render

1. Firebase console > Project settings > Service accounts > **Generate new private key**. Keep the
   file off git.
2. Render > the API service > Environment: set `FCM_SERVICE_ACCOUNT` (or `FIREBASE_SERVICE_ACCOUNT_JSON`,
   the same thing; `FCM_SERVICE_ACCOUNT` wins if both are set) to the file's contents, base64-encoded
   (`base64 -w0 key.json`; PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("key.json"))`)
   or as one line of JSON. Optional: `ATTENDANCE_REMINDER_CRON`, `ATTENDANCE_REMINDER_ENABLED`,
   `PUSH_ENABLED=false` (kill switch), `FCM_PROJECT_ID`.
3. Apply the migrations to the production database **before** the new code serves traffic:
   `npm run db:migrate` (0012 announcements, 0016 lets `push_devices` hold the field app's phones
   and carries over any phones saved in an earlier `leads.device_tokens`, 0029 the distributor app's phones
   and dashboard browsers; nothing is dropped), either
   from a machine with `SUPABASE_MIGRATION_URL` set, or in the build command:
   `npm ci --include=dev && npm run build && npm run db:migrate`.
4. Deploy. The log shows `Push notifications are on (Firebase project <id>)` and
   `Attendance reminder scheduled`. Without a key push stays off and tokens are still saved.
5. Check: sign in on a phone, then `SELECT user_id, app, last_seen_at FROM leads.push_devices`
   shows it; assign a lead or post an announcement and the phone shows it.

On the free Render plan the service sleeps when idle, so the 09:30 reminder only runs if the
service is awake: use a paid instance (or an external ping) for reliable reminders.

## Changing the database layout

Edit the model schema, then `npm run db:generate -- <name>` (writes the next
`database/migrations/NNNN_<name>.sql` and updates the registry; touches no database), review it,
and `npm run db:migrate`. Migrations only add — never drop or alter.

## Checks

```bash
npm run lint && npm run typecheck && npm test
npm run test:pg        # starts its own throw-away Postgres; REDIS_TEST_URL=redis://... tests with a real Redis
```
