# ES Distributor App

Android app for a company's distributors: their orders, whether each payment is
paid, new (waiting to be checked) or due, and their business profile.

- Sign in with the mobile number or email and password of a distributor portal
  login (an admin turns on "portal access" for the distributor).
- **Forgot password** on the sign-in screen: a code goes to the account's WhatsApp number and sets a new
  password (demo mode: the code is `123456`).
- **New order:** choose products, then send the payment (amount, method, UTR, date and a photo of the
  receipt). Until the payment is sent the order is a draft and can be finished from My Orders. An order the
  company sends back can be paid again, changed or cancelled. The button shows only when the server gives the
  login `purchases.create`.
- An open order shows its delivery (transporter, vehicle, tracking number, who received it). The order list
  from the server carries no delivery, so the app reads the full record of each approved or sent order (the
  newest 40, a few at a time) to fill the Delivered tab. "Dispatch" is an order the server calls `processed`,
  or whose shipment is on the way.
- Orders carry no price, so "Due" is a number of orders, not an amount.

```
flutter run                                   # live server
flutter run --dart-define=API_URL=http://10.0.2.2:5000/api
flutter run --dart-define=DEMO=true            # sample records, nothing from the live server
flutter test
flutter build apk --release
```

- **Release signing:** copy `android/key.properties.example` to `android/key.properties` and follow the
  steps in it. Without that file a release build is signed with the debug key (fine for testing, refused
  by Google Play).
- **Push notifications (optional):** in the Firebase project the other apps use, add the Android app
  `com.movementtracking.vyapar_setu`, download `google-services.json` and put it in `android/app/`. The
  build uses it when it is there; without it the app works the same, only without push. What is pushed is
  what shows under the bell. See "Push notifications" in `mobile/README.md`.
