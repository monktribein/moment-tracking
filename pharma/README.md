# Eco Sor Pharma

All code for the pharma edition is in this folder. It is not a separate server or website: the pharma API runs inside the
main backend, and the pharma pages are part of the main dashboard. There is one login, one database and one deploy.
A company's industry (`marketing` or `pharma`) is chosen when the company is created, and decides what its users see.

| Folder | What it is | Built and shipped by |
| --- | --- | --- |
| `api/` | NestJS module under `/api/v1/pharma/*`: doctors, chemists, stockists, products, GPS visits, Daily Call Reports, tour plans, the pharma dashboard and reporting-line scoping (NSM > ZSM > RSM > ASM > MR) | `backend/` (`npm run build`, Render) |
| `api/test/` | `pharma-flow.pg-spec.ts`: the whole pharma flow against a real Postgres | `backend/` (`npm run test:pg`) |
| `dashboard/` | Pharma dashboard pages (`pages/`) and their API calls (`pharmaApi.ts`) | `admin-dashboard/` (`npm run build`, Vercel) |
| `app/` | **Eco Sor Pharma** Flutter app for Android (`com.ecosor.pharma`) | Flutter, by hand (see below) |

## Working on it

Run everything from the usual places. The backend and dashboard pick these files up themselves.

```bash
cd backend && npm run typecheck && npm run lint && npm test && npm run test:pg
cd admin-dashboard && npm run build

cd pharma/app
flutter pub get && flutter analyze && flutter test
flutter run --dart-define=API_URL=https://moment-tracking.onrender.com/api
flutter build apk --release --dart-define=API_URL=https://moment-tracking.onrender.com/api
```

The app uses the shared package `mobile/eco_core` (sign-in, API client, push notifications), like the Employee and
customer apps. Release signing is the same as for the other apps: `android/key.properties` (see the example file) and,
for push notifications, `android/app/google-services.json`.

To look around without the server, run `flutter run --dart-define=DEMO=true`: sample records only. The login numbers for
each role are in `mobile/README.md`.

## What stays in the shared code

These parts serve both editions, so they stay where they are:

- **Database migrations** `backend/database/migrations/0014_company_industry_logo.sql` and `0015_pharma_field_force.sql`.
  All migrations run in one numbered sequence, and the live database records them by these names.
- **Generated database files** `backend/src/database/drizzle/schema.generated.ts` and `backend/src/database/pg/registry.generated.ts`
  (regenerated with `npm run db:generate`).
- **Companies, roles and paid modules**: the industry and logo on companies, the pharma roles, and the pharma modules
  the owner ticks per company (`backend/src/modules/platform`, `backend/src/modules/rbac`).
- **Dashboard wiring**: `admin-dashboard/src/eco/routes.tsx` (which loads the pages in `dashboard/pages`), the menu,
  access rules and module list, and the industry and logo on the Companies page.
- **Shared app code**: `mobile/eco_core` stores the company's industry at sign-in.

## Deploys

- **Render (API)**: the backend build also compiles `pharma/api`. A change only under `pharma/` does not start an
  automatic deploy if the Render service's root directory is `backend`. Add `pharma/api/**` to the service's build
  filters (Settings > Build & Deploy), or start the deploy by hand.
- **Vercel (dashboard)**: the dashboard build also bundles `pharma/dashboard`. In the Vercel project settings, keep
  "Include files outside the root directory in the Build Step" switched on.
