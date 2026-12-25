# Moment Admin

Android app for the company Super Admin and the platform owner. Sign in with the same email
and password as the web admin console.

```bash
flutter pub get
flutter run                       # live server
flutter run --dart-define=API_URL=http://10.0.2.2:5100/api   # local backend from an emulator
flutter run --dart-define=DEMO=true   # sample records, nothing from the live server
flutter build apk --release
```

The **More** tab has every screen the company's modules allow. A Super Admin with more than one company
switches between them under **My account**. **Roles** adds, edits and deletes roles and sets their permissions.

**Orders summary** (under Orders & payments) shows the order pipeline, monthly orders, payments by method and top
distributors. **Field reports** (under Field tracking) lists leads and field agents with filters, and shares the list as
a CSV file.

Release signing: copy `android/key.properties.example` to `android/key.properties` and follow the steps in
it. Without that file a release build is signed with the debug key (fine for testing, refused by Google Play).
