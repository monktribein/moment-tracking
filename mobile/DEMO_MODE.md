# Demo mode: sample data in all five apps

Demo mode shows sample records in every screen without touching the backend or the database.
It is **off by default**. A normal build (`flutter build apk --release`) never contains it in use and talks to the live API as before.

## How it works

- Build or run with `--dart-define=DEMO=true`.
- The app then talks to an in-memory server inside the app instead of `https://moment-tracking.onrender.com/api`.
- Nothing is sent over the network. Writes (approve, create, check-in, ...) are accepted and then forgotten, so the sample data is the same every time the app opens.
- The sign-in token is kept in memory only. The app signs out when it is closed.
- Push notifications (Firebase) are not started in demo mode.

```
flutter run --dart-define=DEMO=true
flutter build apk --release --dart-define=DEMO=true
```

## Sign-in in demo mode

| App | What to enter |
|---|---|
| Field (Movement) | Any phone number and any password |
| Employee | Mobile number below, any password |
| Customer | `9000000010`, any password |
| Admin | Any email and any password |
| Distributor | Any email and any password |

Employee roles (mobile number picks the role; any other number signs in as field sales):

| Mobile | Role |
|---|---|
| 9000000001 | Field sales |
| 9000000002 | Tele sales |
| 9000000003 | Sales manager |
| 9000000004 | Field support |
| 9000000005 | Support manager |
| 9000000006 | HR |
| 9000000007 | Logistics |

## Sample data per app

All names, firms, phone numbers, amounts and serial numbers are invented. Cities are real place names near Mathura and Agra, used only as labels.

**Field (Movement)** `mobile/lib/demo/demo_server.dart`
- 1 agent: Ravi Kumar (EMP101), checked in today, 12.4 km.
- 8 leads (hotels and guest houses, e.g. Radhe Guest House, Hotel Brij Palace) in statuses pending, completed, converted, rejected.
- 4 notifications (3 unread).
- 1 route day: 12 map points, 2 visited shops, 4 legs (move/stop), 74 min moving, 126 min stopped.

**Employee** `mobile/eco_core/lib/src/demo/demo_server.dart` (shared with Customer)
- 8 distributors (Sharma Traders, Gupta Electricals, ...), 8 products (3 inverters, 4 batteries, 1 solar inverter).
- 8 orders in statuses submitted, approved, processed, under review, rejected, correction required.
- 6 shipments (pending, dispatched, delivered, rejected) with transporter, vehicle and driver details.
- 8 service requests (open to closed) with timeline, service report and customer rating.
- 6 visits, 5 follow-ups, 5 call logs, 12 attendance days, 4 leaves, 3 holidays, 4 payslips, 4 expenses, 4 notifications.
- Manager dashboards: sales manager (team of 5), support manager (4 engineers).

**Customer** (same file as Employee)
- Customer Mohan Lal (9000000010), 3 registered products (2 in warranty, 1 pending), 5 service requests, 4 notifications.

**Admin** `mobile/admin_app/lib/demo/demo_server.dart`
- Company "Eco Sor (demo)", 8 rows for every list (employees, distributors, orders, shipments, payments, complaints, leaves, expenses, payroll, visits, follow-ups, leads, customers, products, attendance, announcements, holidays).
- Dashboard: 24 employees, 18 present, 86 distributors, 412 customers, 6-month order trend, top 3 distributors.
- Team structure: 5 roles, 8 people. Weekly performance: 6 people. Awaiting shipments: 3. Logistics staff: 3.

**Distributor** `mobile/distributor_app/lib/demo/demo_server.dart`
- Distributor "Lake City Traders" (DST-1042), 8 orders (with items and payments, one rejected with a reason), 8 products, 6 service requests, 4 notifications, executive and manager numbers in Connect.

## Checks run

Each app has a `test/demo_test.dart` that signs in against the demo server and opens its screens (Employee: all 7 roles; Admin: every menu item; Distributor: all 5 tabs; Customer: all routes; Field: every API call and its parsing). Layout overflow is ignored in the Employee and Customer tests only, because the test font is wider than the real one.

## Limits

- Demo data is generic: in Admin, one record shape fills every list, so some lists show the same field values in a different order.
- No images: photos and product pictures are empty.
- Maps use the public OpenStreetMap tiles, so the Field route map and the Admin live map need internet to draw the background.
- Demo builds are for showing and testing. Do not hand them to staff as the real app.
