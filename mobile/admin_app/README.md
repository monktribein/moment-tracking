# Moment Admin

Android app for the company Super Admin and the platform owner. Sign in with the same email
and password as the web admin console.

```bash
flutter pub get
flutter run                       # live server
flutter run --dart-define=API_URL=http://10.0.2.2:5100/api   # local backend from an emulator
flutter build apk --release
```

Release signing: copy `android/key.properties.example` to `android/key.properties` and follow the steps in
it. Without that file a release build is signed with the debug key (fine for testing, refused by Google Play).
