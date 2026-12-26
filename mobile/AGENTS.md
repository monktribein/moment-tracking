# mobile/ — Flutter apps

Everything in this folder is **Flutter (Dart)**. There is no Expo or React Native code here, so
`npx expo`, EAS, Expo Router and `package.json` advice does not apply.

## What lives here

| Folder | App | Stack |
| --- | --- | --- |
| `./` (`lib/`, `test/`, `android/`, `ios/` at the root) | **Movement Tracking field-agent app**: phone sign-in, check-in / check-out, route recording on duty, leads with Hinglish voice notes | `provider`, `http`, `shared_preferences`, `geolocator` |
| `app_kit/` | Small parts **every** app here uses: grey shapes while loading, a search box that waits for a pause in the typing, photos that load when they are seen, one save per press, tabs and one-line texts that fit large letters. No colours of one app, no server addresses | Flutter only |
| `eco_core/` | Package shared by the Eco Sor apps: API client, sign-in and session, theme, widgets, push set-up | `dio`, `flutter_riverpod` |
| `eco_employee/` | **Eco Sor Employee** (Android): attendance, expenses, leave, field sales and field support work | `flutter_riverpod`, `go_router`, `eco_core` |
| `../pharma/app/` | **Eco Sor Pharma** (Android): pharma field force (doctors, chemists, stockists, GPS visits, DCR, tour plans, approvals) plus attendance, expenses, leave | `flutter_riverpod`, `go_router`, `eco_core` |
| `eco_customer/` | **Eco Sor** customer app (Android and iOS) | `flutter_riverpod`, `go_router`, `eco_core` |

The field-agent app calls `/api/lead-collection/*`; the Eco Sor apps call `/api/v1/*`. Both are
documented in `backend/README.md`. Setup, settings, builds and screens are in `README.md` here.

## Rules

- Keep the field-agent app's look and structure. Fix bugs in place. New Eco Sor work goes in
  `eco_employee/`, `eco_customer/` or, when both apps need it, `eco_core/`.
- Each of the four projects has its own `pubspec.yaml`. `mobile/analysis_options.yaml` excludes the
  three Eco Sor folders and `app_kit/`, so `flutter analyze` at the root checks only the field-agent app.
- While something loads, show its shapes (`Skeleton*` from `app_kit`; in the Eco Sor apps `Loader` and
  `PagedList` from `eco_core` do it) and give them the size of what comes, so that nothing jumps. A failed
  refresh keeps what is on the screen. Say "nothing here" only when the server has said so. Every save goes
  out with an `Idempotency-Key`, the same one when it is tried again (`SaveOnce`, `ApiClient`).
- A change in `app_kit/` or `eco_core/` reaches several apps: run the tests of all of them.
- Before using a package API, read its version in that project's `pubspec.yaml` / `pubspec.lock`
  and that version's docs on pub.dev. Do not rely on memory for plugin APIs.
- `android/` and `ios/` belong to each project and are committed. Edit them only when a plugin or
  permission needs it (`AndroidManifest.xml`, `Info.plist`, Gradle files), and keep the change small.
- Settings come from `--dart-define` (`API_URL`, `SUPPORT_PHONE`, `SUPPORT_WHATSAPP`, `COMPANY_ID`).
  Never hard-code secrets. Firebase config files (`google-services.json`,
  `GoogleService-Info.plist`), `key.properties` and keystores are git-ignored.
- Explain each permission (location, camera, microphone, notifications) in a dialog before the
  system asks for it.
- The platform owner switches paid modules on and off per company (`sales`, `orders`, `service`,
  `hr`, `field_tracking`; for pharma companies `pharma_doctors`, `pharma_trade`, `pharma_products`,
  `pharma_visits`, `pharma_dcr`, `pharma_tour_plans`, `hr`). In the Eco Sor apps, hide a screen whose module is off
  (`EcoUser.hasModule(...)`). The server refuses it anyway with 403 and `code: MODULE_DISABLED`
  (`ApiException.moduleDisabled`).
- Use fake names, phone numbers and coordinates in tests and examples.

## Commands

```bash
# Field-agent app (in mobile/)
flutter pub get
flutter analyze
flutter test
flutter run
flutter build apk --release

# Shared by every app
cd app_kit      && flutter pub get && flutter analyze && flutter test

# Eco Sor apps
cd ../eco_core  && flutter pub get && flutter analyze && flutter test
cd ../eco_employee && flutter pub get && flutter analyze
cd ../eco_customer && flutter pub get && flutter analyze
flutter run --dart-define=API_URL=https://<backend>/api
```

Run `flutter analyze`, and `flutter test` where there are tests, before calling a change done. If
Flutter is not installed on the machine, say so plainly and do not claim the code was compiled or
checked.
