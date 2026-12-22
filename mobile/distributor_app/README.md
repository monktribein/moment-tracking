# ES Distributor App

Android app for a company's distributors: their orders, whether each payment is
paid, new (waiting to be checked) or due, and their business profile.

- Sign in with the mobile number or email and password of a distributor portal
  login (an admin turns on "portal access" for the distributor).
- Read-only: orders are not placed or changed from this app.
- The server records no delivery, so the Delivered tab stays empty. "Dispatch"
  is the server's `processed` status.
- Orders carry no price, so "Due" is a number of orders, not an amount.

```
flutter run                                   # live server
flutter run --dart-define=API_URL=http://10.0.2.2:5000/api
flutter test
flutter build apk --release                   # signed with the debug key
```
