# Movement Tracking — dashboard

The web dashboard on top of the backend API (`../backend`). It is a separate app: the backend
serves no pages. It is shared by many companies, and has these sign-ins:

| Who | Signs in with | Can |
| --- | --- | --- |
| **Platform owner** | email + password (*Email* on the sign-in page) | **Companies**: add a company with its Super Admin, add more Super Admins, reset their passwords, suspend a company or an admin. Sees each company's totals, never its records. **API speed**: how fast the server answers (p95, against the limit), its slowest addresses and the state of its parts |
| **Super Admin** (per company) | email + password (*Email* on the sign-in page) | Everything inside their own company: overview, leads (review, assign, edit, delete), staff accounts of every role, attendance, live GPS tracking and routes, regions, own password. Never sees another company |
| **Lead executive** (and supervisors) | mobile number + password (*Mobile number* on the sign-in page) | Add leads and assign each one to a field agent of their own district; reassign while the lead is pending; see the district's field agents |

Field agents and document verifiers use the mobile app, not this dashboard.

Stack: React 19, TypeScript, Vite, React Router (plain addresses like /leads; the host must send every path to index.html: vercel.json does it on Vercel), Google
Maps JavaScript API for the Live tracking map.

## Run locally

The backend must be running (by default on `http://localhost:5100`).

```bash
cd admin-dashboard
npm install
npm run dev        # http://localhost:5173
```

To use another API, copy `.env.example` to `.env` and set `VITE_API_URL` (it must end in `/api`).
Outside production, the backend accepts any `http://localhost:*` origin, so no CORS change is needed
locally.

## How people stay signed in

| `VITE_API_URL` | The session is kept in |
| --- | --- |
| the API's full address, e.g. `https://moment-tracking.onrender.com/api` | this browser's storage, as a token |
| `/api` | a cookie that no script on the page can read (HttpOnly, Secure, SameSite=Strict) |

With `/api` the browser only talks to the dashboard's own address, and the host passes `/api/*` on to the API.
On Vercel `vercel.json` does that; change the address there when the API moves. `npm run dev` passes `/api` on to the
address in `vite.config.ts`, **which is the live API**.

To switch: set `VITE_API_URL=/api` for the *Preview* environment only, open that deployment, sign in, reload, upload a
photo and sign out. When all of it works, set it for *Production* too. Everybody has to sign in once more after the
switch. The API then sees the host's address instead of the visitor's; its limits per account are not affected.

## Google Maps key

Live tracking needs a Google Maps key in `VITE_GOOGLE_MAPS_API_KEY` (in `.env` locally, and in the
host's environment variables for the deployed dashboard). In Google Cloud Console:

1. Enable **Maps JavaScript API** for the project, with billing turned on.
2. Restrict the key to **Websites**: add `http://localhost:5173/*` and your dashboard's address,
   e.g. `https://moment-tracking.vercel.app/*`, and limit it to the Maps JavaScript API.

The key ships inside the page, so the website restriction is what stops others from using it.
Markers use Google's `DEMO_MAP_ID` unless you set your own map ID in `VITE_GOOGLE_MAPS_MAP_ID`.
If the key is missing or refused, the map shows a message saying so.

## Add a company

1. Sign in as the platform owner (the account from `PLATFORM_OWNER_EMAIL` in the backend's settings).
2. **Companies** → **Add company**: the company's name and contact, the **modules** it pays for
   (all are ticked to start with), then its Super Admin's name, email and password (a strong one is
   filled in; keep or change it).
3. Share the sign-in details shown after saving. The Super Admin signs in with **Email** and
   creates the company's staff. Suspending a company (power button) signs out everyone in it.

## Switch a company's modules on or off

Click a company in **Companies**. The **Modules** card at the top of its details has a checkbox for
each paid module: Sales, Orders & payments, Service, HR and Field tracking. Unticking one (after a
confirmation) takes it away from the company's Super Admins and staff at once: its pages leave their
menu and the server refuses its requests, in this dashboard and in the apps. Nothing is deleted;
ticking it again gives everything back. Dashboard, employees, reports and the audit log are always
included. The **Modules** column of the list shows how many modules each company has.

## Create a lead executive

1. Sign in as Super Admin → **Staff** → **Add staff**.
2. Role **Lead executive**, their mobile number and district; keep or change the generated password.
3. Share the sign-in details shown after saving. They choose **Mobile number** on the sign-in page.

A lead executive can only assign field agents of their own district, and only while the lead is
still pending review. The Super Admin can assign any active field agent at any time.

## Deploy (Vercel, live at https://moment-tracking.vercel.app)

| Setting | Value |
| --- | --- |
| Git repository | `monktribein/moment-tracking`, production branch `main` |
| Root Directory | `admin-dashboard` |
| Include files outside the root directory in the Build Step | On (the build also bundles `../pharma/dashboard`) |
| Framework preset | Vite (build `npm run build`, output `dist`) |
| Environment variable | `VITE_API_URL` = `https://moment-tracking.onrender.com/api` |
| Environment variable | `VITE_GOOGLE_MAPS_API_KEY` = your Google Maps key (see above) |

A merge to `main` deploys to production; other branches get a preview link. The backend's
`CORS_ORIGINS` must include `https://moment-tracking.vercel.app`.

## Deploy (Render static site, alternative)

| Setting | Value |
| --- | --- |
| Root Directory | `admin-dashboard` |
| Build Command | `npm ci && npm run build` |
| Publish Directory | `dist` |
| Environment variable | `VITE_API_URL` = your API's URL + `/api`, e.g. `https://movement-tracking-api.onrender.com/api` |
| Environment variable | `VITE_GOOGLE_MAPS_API_KEY` = your Google Maps key (see above) |

Then add the dashboard's address (e.g. `https://movement-tracking-dashboard.onrender.com`) to the
backend's `CORS_ORIGINS` and redeploy the backend; without it the browser blocks every request.
`VITE_*` values are built into the files, so changing one needs a new deploy of the dashboard.

## Loading, saving and speed

- Pages are loaded when they are opened (`src/lazyPage.ts`) and show grey shapes in the place of what comes
  (`src/components/Skeleton.tsx`), so nothing jumps. Fonts are part of the build; nothing is fetched from Google Fonts.
- `useAsync` (`src/hooks.ts`) keeps the last data on the screen while it refreshes. Its `optimistic` shows a change
  at once and takes it back when the server refuses it.
- Every save carries an `Idempotency-Key` (`src/api.ts`), so pressing twice or trying again saves once. Requests
  have a time limit, and reads are tried again after a network fault.
- Search boxes ask the server after a pause in the typing (`useDebounced`).

## Checks

```bash
npm run typecheck
npm run build
```
