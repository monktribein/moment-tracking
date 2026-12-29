# Movement Tracking — mobile apps (Flutter)

Everything in this folder is Flutter (Dart). There is no Expo or React Native app any more.

| Folder | App | Users |
| --- | --- | --- |
| `./` (`lib/`, `test/`, `android/`, `ios/`) | **Movement Tracking** field-agent app | Field agents |
| `eco_employee/` | **Eco Sor Employee** (Android) | Every Eco Sor staff member |
| `../pharma/app/` | **Eco Sor Pharma** (Android), kept with the rest of the pharma code in `pharma/` | Medical representatives and their managers in pharma companies |
| `eco_customer/` | **Eco Sor** (Android and iOS) | Customers |
| `eco_core/` | Package shared by the two Eco Sor apps | — |
| `app_kit/` | Small parts every app uses: loading shapes, search box, photos, one save per press | — |
| `distributor_app/` | **ES Distributor App** (Android), see its `README.md` | Distributors and dealers |
| `admin_app/` | **Moment Admin** (Android), see its `README.md` | Company Super Admins and the platform owner |

Staff, managers, Super Admins, the platform owner and distributors can also use the web dashboard (`admin-dashboard/`).

**Try an app with sample records:** `flutter run --dart-define=DEMO=true` in the Field, Employee, Customer, Admin,
Distributor or Pharma app. Nothing is read from or written to the live server, and any password works. Field app: a number ending in
`02` signs in as a supervisor, any other as a field agent. Employee app: `9000000001` field sales, `02` tele sales, `03` sales
manager, `04` field support, `05` support manager, `06` HR, `07` logistics, `08` a custom role (accounts). Customer app:
`9000000010`. Pharma app: `9000000001` MR, `02` ASM, `03` RSM, `04` ZSM, `05` NSM, `06` HR.

---

# Field-agent app (root of `mobile/`)

The field agents' app for the Movement Tracking API (`/api/lead-collection/*`). It talks to the
deployed backend, `https://moment-tracking.onrender.com/api`. Build or run it with
`--dart-define=API_URL=https://api.example.com/api` to use another one.

## Sign-in

Field agents sign in with their 10-digit mobile number and password. Their company's Super Admin
creates the account, with its state and district, on the web dashboard. The app signs out by itself
when the server rejects the session: expired, password reset, account or company suspended, or the
platform owner switched the company's **Field tracking** module off. The session token is kept in the
phone's secure storage (Android Keystore / iOS Keychain); people who were signed in stay signed in after
the update that moved it there.

## Screens

| Tab | What the agent does |
| --- | --- |
| **Shift** | **Check In & Start Shift** (records the agent's route-tracking consent and a GPS fix) and **End Shift & Check Out**. Shows today's distance and the upload status of the route. **Capture Customer / Lead** |
| **My Leads** | Search their leads and filter them by day and status. Add a lead with the property, location, owner contact, rooms, interest and voice notes (recorded on the phone with live Hinglish speech-to-text) |
| A lead | **Check in at the shop** (GPS), update the lead, confirm the visit with the **OTP** the customer gets on WhatsApp, ask the customer for a **review**, complete the lead, **check out**. The server says which of these steps are on and which are compulsory (`LEAD_*` settings, "A field agent's visit" in `backend/README.md`); on an older server they are hidden |
| **Team** (supervisors) | The district's agents with today's attendance, a live map, each agent's routes and leads; add an agent, edit, reset the password; assign a lead to an agent |
| **Profile** | **My attendance** (past shifts and routes), assigned state and district, mobile, employee code, today's check-in, check-out and distance, the server it uses, **Sign Out from Device** |

## Route recording on duty

- From check-in to check-out the app records a GPS point about every 30 seconds. On Android a
  notification shows while it records, which keeps it running with the screen off.
- Points wait in a queue on the phone, saved per agent and across restarts (up to about a day:
  3000 points). Every minute they go to `POST /api/lead-collection/agent/tracking/fixes`, up to 100
  at a time. Without signal they stay queued and go out later.
- The server drops points outside the shift and ignores repeats, so a retry never counts twice.
  The Super Admin sees the live position and each day's route on the dashboard's **Live tracking**
  page.

## Run, test, build

```bash
cd mobile
flutter pub get
flutter run                    # a connected Android phone or an emulator
flutter analyze
flutter test                   # leads, tracking, voice notes and Hinglish tests in test/
flutter build apk --release    # -> build/app/outputs/flutter-apk/app-release.apk
```

To hand the APK to agents on the same Wi-Fi, copy it to the repository root as
`MovementTracking.apk` and run `node serve_apk.js` there. Phones open `http://<this computer's IP>:3000`
and tap download. APK files are git-ignored.

---

# Eco Sor apps (Flutter)

Two Flutter apps for the Eco Sor Business Operations Platform live next to the field-agent app in this folder. They talk to the backend's `/api/v1` routes (the same API the web dashboard uses) and share one package:

| Folder | What it is | Platforms |
| --- | --- | --- |
| `eco_core/` | Shared package: API client, sign-in and session, theme, widgets, common screens, helpers | — |
| `eco_employee/` | **Eco Sor Employee**: every staff member (attendance, expenses, leave), plus Field Sales and Field Support work | Android (`com.ecosor.employee`) |
| `../pharma/app/` | **Eco Sor Pharma**: the field force of pharma companies (MR, ASM, RSM, ZSM, NSM, HR): doctors, chemists, stockists, GPS visits, Daily Call Reports, tour plans, approvals, plus attendance, expenses and leave | Android (`com.ecosor.pharma`) |
| `eco_customer/` | **Eco Sor**: customers register products, raise service requests and track them | Android and iOS (`com.ecosor.customer`) |

The field-agent tracking app at the root of `mobile/` (`lib/`, `android/`, `ios/`, ...) is separate and unchanged. `mobile/analysis_options.yaml` excludes the three Eco Sor folders and `app_kit/`, so `flutter analyze` run in `mobile/` still checks only the field-agent app.

## Requirements

- Flutter **3.29 or newer** (Dart 3.7+): `flutter --version`
- Android Studio with the Android SDK (the apps need Android 7.0 / API 24 or newer) and JDK 17+ (Android Studio's bundled JDK works)
- For the customer app on iOS: a Mac with Xcode 15+ and CocoaPods; iOS 15.5 or newer

## First-time setup

The pharma app (Eco Sor Pharma) is in `pharma/app` at the repo root; see `pharma/README.md`. It uses `mobile/eco_core` like the apps below.

```bash
cd mobile/eco_core     && flutter pub get
cd ../eco_employee     && flutter pub get
cd ../eco_customer     && flutter pub get
```

## Settings (`--dart-define`)

| Name | Needed | Example | Used for |
| --- | --- | --- | --- |
| `API_URL` | No, only to use another backend | `https://api.example.com/api` | Backend base URL ending in `/api`. Default: `https://moment-tracking.onrender.com/api` (the live backend). For a backend on your computer seen from the Android emulator: `http://10.0.2.2:5100/api` |
| `SUPPORT_PHONE` | Customer app | `919876543210` | "Call support" (digits with country code) |
| `SUPPORT_WHATSAPP` | Customer app, optional | `919876543210` | "WhatsApp chat"; falls back to `SUPPORT_PHONE` |
| `COMPANY_ID` | Customer app, only when the platform hosts several companies | the company's id | Which company a self-registering customer belongs to |

Google Play asks for a web address where a customer can delete their account: `<dashboard>/delete-account`. In the app it is
Profile > Delete account.

Debug builds accept `http://` (the Android emulator's `10.0.2.2`, the iOS simulator's `localhost`). Release builds need an `https://` API URL.

## Run

```bash
cd mobile/eco_employee
flutter run --dart-define=API_URL=https://api.example.com/api

cd mobile/eco_customer
flutter run --dart-define=API_URL=https://api.example.com/api --dart-define=SUPPORT_PHONE=919876543210

cd pharma/app
flutter run --dart-define=API_URL=https://api.example.com/api
```

On a real phone, `API_URL` must be an address the phone can reach (your computer's LAN IP, or the deployed backend).

## Build

Android (either app):

```bash
flutter build apk --release --dart-define=API_URL=https://api.example.com/api
# -> build/app/outputs/flutter-apk/app-release.apk

flutter build appbundle --dart-define=API_URL=https://api.example.com/api
# -> build/app/outputs/bundle/release/app-release.aab (for Google Play)
```

Release signing (every app in this folder and `pharma/app`): copy `android/key.properties.example` to `android/key.properties` and follow the steps in it. Without that file a release build is signed with the debug key (fine for testing, refused by Google Play). `key.properties` and keystores are git-ignored: never commit them.

iOS (customer app, on a Mac):

```bash
cd mobile/eco_customer
flutter build ios --config-only --dart-define=API_URL=https://api.example.com/api
cd ios && pod install && cd ..
open ios/Runner.xcworkspace      # set your Team under Signing & Capabilities
flutter build ipa --dart-define=API_URL=https://api.example.com/api
```

## App icon and splash screen

The Eco Sor icon and splash are already in the platform folders (artwork in `assets/branding/`). After changing the artwork, regenerate them in that app's folder:

```bash
dart run flutter_launcher_icons
dart run flutter_native_splash:create
```

## Push notifications (Firebase, optional)

The apps start Firebase Cloud Messaging only when its config files are present. Without them the apps work normally: in-app notifications and WhatsApp messages still arrive, there are just no push notifications.

1. In the Firebase console, open the project the field-agent app already uses (the backend sends to one project only) and add the apps: Android `com.ecosor.employee`, Android `com.ecosor.pharma`, Android `com.ecosor.customer`, Android `com.movementtracking.vyapar_setu` (the distributor app), Android `com.movementtracking.admin_app`, iOS `com.ecosor.customer`.
2. Android: download `google-services.json` after adding them and put it in each app's `android/app/` folder. The file lists every Android app of the project, so the same one fits them all. Nothing else to change: the build uses the file when it is there.
3. iOS: add `GoogleService-Info.plist` to `ios/Runner/` through Xcode (so it is part of the Runner target), turn on the **Push Notifications** capability, and upload an APNs key in the Firebase project settings. Background "remote notifications" is already set in `Info.plist`.
4. On the backend, set `FCM_SERVICE_ACCOUNT` to the project's service account key (Firebase console → Project settings → Service accounts → **Generate new private key**; paste the JSON on one line, or base64-encode it) and restart it. Its log then says `Push notifications are on (Firebase project ...)`.
5. Run the app and sign in: the device token is printed in the debug console as `FCM token: ...`, and the app sends it to the backend (`POST /api/v1/notifications/devices`).

The config files are git-ignored. Every in-app notification is then also pushed to the person's phones: customers hear about their complaints (registered, engineer assigned, status, closed), engineers about a new or reassigned job, sales executives about a new or rescheduled visit and about their order requests, distributors about their shipments and their customers' complaints. Super Admins hear in the Admin app about new and completed leads, complaints and warranty bills. A push that arrives while the app is open shows at the bottom of the screen. When the person logs out, changes or resets their password, every session ends and the backend forgets their phones.

## Permissions

Each permission is explained in a dialog before the system asks for it.

| Permission | App | When |
| --- | --- | --- |
| Location (while using the app) | Employee | A GPS fix at attendance check-in and check-out, at a field-visit check-in and at a service check-in, and the route while on duty (see below). Nothing after check-out. |
| Camera | Both | Before taking a photo (receipt, payment proof, visit or service photo, warranty card) and before scanning a serial number |
| Microphone | Employee | When the mic is tapped for Hindi / English voice-to-text notes. The phone's speech recognition turns speech into text; Eco Sor saves only the text. |
| Notifications | Both, and the distributor app (after sign-in) | At first start, once Firebase is set up |

## Route recording on duty (Employee app)

From check-in to check-out the Employee app records the person's route, also with the screen off or another app open. Nothing is recorded before check-in or after check-out.

- **Before the first check-in** the app explains route recording and asks the person to agree. The agreement is saved on the server and in the audit log; check-in does not go ahead without it.
- **How:** a GPS point about every 30 seconds, through an Android foreground service with a notification ("Eco Sor: on duty"). It is started while the app is open, so "while in use" location permission is enough. Points less accurate than 100 m, or outside India (emulators, fake-GPS apps), are not saved.
- **Upload:** points wait on the phone and go to `POST /api/v1/attendance/tracking/fixes` every minute, up to 100 at a time. Without internet they stay saved on the phone (also across restarts) and go out later. At check-out the app sends what is left first, then checks out; the server then saves the day's distance on the attendance record.
- **Server rules** (shared with the field-agent app): points outside the shift are dropped, repeats are ignored, impossible jumps (over 150 km/h) and GPS jitter are filtered out, and a stay of 5 minutes or more within 120 m counts as a stop.
- **Who sees it:** the person (Attendance screen: on or paused, last point, km today, points waiting), and HR, managers and admin on the web dashboard: **HR → Live tracking** (everyone on duty on a map, refreshed every 30 seconds) and the **Route** button on **HR → Attendance** (map, distance, stops, timeline). The Super Admin's console **Live tracking** page shows them too.
- **If it stops:** when location is off, permission is removed or only "approximate" location is allowed, the app says so and offers **Open settings**. Some phones (Xiaomi, Oppo, Vivo, Realme, Samsung) stop background work to save battery: set **Settings → Apps → Eco Sor Employee → Battery → Unrestricted**, and do not swipe the app away while on duty. If the phone closes the app, recording resumes the next time it is opened, and the map shows the gap.

## Sign-in, session and offline behaviour

- Sign in with the 10-digit mobile number and password. Each app accepts only its own roles: staff use the Employee app, customers the Eco Sor app, distributors and dealers the distributor app, admins the admin app (both also have the web dashboard).
- The platform owner decides per company which modules it has (Sales, Orders & payments, Service, HR, Field tracking). The Employee app hides the tiles and tabs of a module that is off (for example Attendance, Expenses and Leave when HR is off, which also stops route recording), and the server refuses those screens anyway. The customer app cannot be signed in to while Service is off, and the field-agent app while Field tracking is off.
- The token is kept in the phone's secure storage (Android Keystore / iOS Keychain). The app signs out by itself when the token expires (`ECO_JWT_EXPIRES_IN` on the backend, 8 hours by default) or when the server rejects it (401).
- While a page loads, grey shapes stand in the place of what comes, so nothing jumps. Lists load further rows by themselves while they are scrolled, show a "No internet connection" state with **Try again**, and refresh with pull-to-refresh. A failed refresh keeps what is on the screen, and after five minutes in the background the open page is loaded again quietly.
- When a submit fails because the phone is offline, the form keeps what was entered. Every save carries an `Idempotency-Key`, and pressing the button again after a lost answer sends the same one, so nothing is created or decided twice. Photos already uploaded are not uploaded again. Repeated steps such as a check-in, a visit or service report, or a resubmission are recognised and not reported as errors.

## Checks

```bash
cd mobile/app_kit      && flutter analyze && flutter test
cd ../eco_core         && flutter analyze && flutter test
cd ../eco_employee     && flutter analyze && flutter test
cd ../eco_customer     && flutter analyze && flutter test
```

## Screens

**Eco Sor Employee** (Android)

| Who | Bottom bar | Screens |
| --- | --- | --- |
| Every role | — | Splash · Sign in · Forgot password (WhatsApp code) · Home · Attendance (GPS check-in / check-out, work hours, route recording on duty, history) · Expenses and New expense claim (receipt photo) · Leave and Apply for leave · Notifications · Profile (change password, logout) |
| Field Sales, Tele-Sales | Home · Visits · Orders · Profile | My distributors (call, log call with outcome and next follow-up, order) · Field visits (Today / Upcoming / Done) · Visit detail (GPS check-in on the visit day; report with Hindi / English voice-to-text, photos, product requirements, next follow-up) · Follow-ups · My orders · New purchase request (distributor → products and quantity → payment amount, method, date, UTR and proof photo → submit) · Request submitted · Request detail (order timeline, items, payment) · Correct and resubmit |
| Field Support | Home · Tickets · Attendance · Profile | My tickets (All / New / In Progress / Today) · Ticket detail (customer, product, warranty, address with Google Maps, call / WhatsApp; GPS check-in; service update with diagnosis, action taken, voice notes, photos, outcome and further action; request customer OTP → enter OTP → complete) · Completed jobs |
| Sales Manager, Support Manager, HR | Home · Attendance · Alerts · Profile | The common screens; their management work is on the web dashboard |

**Eco Sor Pharma** (Android). Only staff of companies whose type is Pharmaceutical can sign in; marketing companies' staff are sent to Eco Sor Employee, and the other way round. Each tab and tile follows the modules the platform owner ticked for the company.

| Who | Bottom bar | Screens |
| --- | --- | --- |
| Every role | Home · (Visits · Doctors · DCR, when ticked) · Profile | Splash · Sign in · Forgot password · Home (company logo, today's calls, doctor coverage, tiles) · Attendance with route recording · Expenses · Leave · Notifications · Profile |
| MR (and managers for their own field work) | | Doctors / Chemists / Stockists (search, add, detail with call, directions and visit history) · Record visit (GPS taken on save; products detailed, samples, joint working, feedback, follow-up; safe to retry offline) · My visits by day · Daily Call Report (the day's calls from the visits, work type, area, remarks, submit; history) · Tour plan (this and next month, plan each day, save, submit, planned against actual) |
| ASM, RSM, ZSM, NSM | | Approvals: team DCRs (with that day's visits) and tour plans: approve or return with a note |

**Eco Sor** (customer app, Android and iOS)

Splash · Sign in · Create account (details → WhatsApp code → signed in) · Forgot password · Home (alerts bell, six tiles, recent request) · My products (All / Under warranty / Review pending / Not covered) · Register product (inverter or battery, model, serial number typed or scanned from the barcode / QR code, purchase date, dealer, warranty proof photo) · Scan serial number · Raise service request (product, issue type, description, photos, service address, contact; installation requests are not taken here) · Request submitted (complaint number) · My requests (All / Open / In Progress / Closed) · Request detail (timeline, engineer with call button, OTP step when the service is done, reopen) · Visit reviews (rate a field agent's visit and confirm it with a WhatsApp OTP; shown when the server has it) · Notifications · Support (call / WhatsApp) · Profile (change password, logout)

Not in these apps, as agreed in the SRS: quotations / GST, installation, spare-part requests and AMC. Route recording on duty was added later at the company's request (see above).
