import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:eco_core/eco_core.dart';
import 'package:eco_employee/main.dart';
import 'package:eco_employee/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../eco_core/test/fake_server.dart';

Map<String, dynamic> order(int i) => {
      'id': 'o$i', 'requestNo': 'PR-$i', 'distributorId': 'd1', 'distributorName': 'Sharma Traders', 'status': 'submitted', 'paymentStatus': 'pending', 'createdAt': '2026-12-20T05:00:00.000Z', 'totalQuantity': 3, //
      'items': [{'productId': 'p1', 'quantity': 3, 'productSnapshot': {'name': 'Inverter 1', 'model': 'M1', 'sku': 'S1'}}],
    };

Map<String, dynamic> product(int i) => {'id': 'p$i', 'name': 'Inverter $i', 'model': 'M$i', 'sku': 'S$i', 'category': 'inverter', 'isActive': true};

Map<String, dynamic> job(int i, String status) => {'id': 'c$i', 'complaintNo': 'C-$i', 'category': 'battery_low_backup', 'productCategory': 'battery', 'customerName': 'Customer $i', 'city': 'Mathura', 'status': status};

Map<String, dynamic> firm(int i) => {'id': 'd$i', 'firmName': 'Firm $i', 'contactPerson': 'Person $i', 'city': 'Mathura', 'mobile': '900000010$i'};

/// The company's server, as far as these screens ask it.
class Office {
  var orders = [for (var i = 1; i <= 3; i++) order(i)];
  var expenses = <Map<String, dynamic>>[];
  var jobs = <Map<String, dynamic>>[];
  var notes = <Map<String, dynamic>>[];

  late final server = FakeServer((r) => switch (r.path) {
        '/v1/purchase-requests' when r.method == 'POST' => {'success': true, 'data': {'request': order(9), 'replayed': false}},
        '/v1/purchase-requests' => pageOf(orders, r),
        '/v1/products' => pageOf([for (var i = 1; i <= 3; i++) product(i)], r),
        '/v1/distributors' => pageOf([for (var i = 1; i <= 3; i++) firm(i)], r),
        '/v1/distributors/d1' => {'success': true, 'data': firm(1)},
        '/v1/expenses' => pageOf(expenses, r),
        '/v1/notifications' => pageOf(notes, r, {'unread': 2}),
        '/v1/complaints' => pageOf([for (final c in jobs) if (r.queryParameters['status'] == null || r.queryParameters['status'] == c['status']) c], r),
        '/v1/leaves' || '/v1/sales/visits' => pageOf(const [], r),
        '/v1/holidays' => {'success': true, 'data': const []},
        '/v1/attendance/today' => {'success': true, 'data': {'checkedIn': false}},
        '/v1/attendance/history' => pageOf([for (var i = 0; i < 70; i++) {'id': 'a$i', 'date': apiDay(DateTime(2026, 12, 24).subtract(Duration(days: i))), 'status': 'present', 'checkInTime': '2026-12-20T04:00:00.000Z'}], r),
        '/v1/dashboard/tele-sales' => {'success': true, 'data': {'assignedDistributors': 12}},
        _ when r.path.endsWith('/history') => {'success': true, 'data': {'statusLog': const []}},
        _ when r.path.startsWith('/v1/purchase-requests/') => {'success': true, 'data': orders.firstWhere((o) => r.path.contains('/${o['id']}'), orElse: () => order(9))},
        _ => {'success': true, 'data': const {}},
      });
}

const seller = {'id': 'u1', 'role': 'field_sales', 'name': 'Rakesh Meena', 'employeeId': 'e1', 'permissions': ['leads.view']};
const engineer = {'id': 'u4', 'role': 'field_support', 'name': 'Imran Khan', 'employeeId': 'e4', 'permissions': <String>[]};
const hr = {'id': 'u6', 'role': 'hr', 'name': 'Anita Rao', 'employeeId': 'e6', 'permissions': ['expenses.approve', 'payroll.manage']};

Future<GoRouter> open(WidgetTester tester, FakeServer server, [Map<String, dynamic> user = seller]) {
  SharedPreferences.setMockInitialValues({});
  return openApp(tester, server, const EcoEmployeeApp(), routerProvider, user: user);
}

void main() {
  testWidgets('the home screen stands at once, and nothing moves when the figures arrive', (tester) async {
    final office = Office(), answer = office.server.answer, gate = Completer<void>();
    office.server.answer = (r) => gate.future.then((_) => answer(r));
    await open(tester, office.server);
    expect(find.text('Rakesh Meena'), findsOneWidget);
    expect(find.text('Not checked in'), findsNothing);
    final tile = tester.getRect(find.text('My Orders'));
    // The person has scrolled down in the meantime.
    await tester.drag(find.byType(ListView).first, const Offset(0, -120));
    await settle(tester);
    final scrolled = tester.getRect(find.text('My Orders'));
    expect(scrolled.top, lessThan(tile.top));
    gate.complete();
    await settle(tester);
    expect(find.text('12'), findsOneWidget);
    expect(tester.getRect(find.text('My Orders')).top, moreOrLessEquals(scrolled.top, epsilon: .6));
  });

  testWidgets('a figure the server did not give is a dash, not a nought', (tester) async {
    final office = Office(), answer = office.server.answer;
    office.server.answer = (r) => r.path == '/v1/dashboard/tele-sales' || r.path == '/v1/attendance/today' ? answerWith({'message': 'busy'}, 500) : answer(r);
    await open(tester, office.server);
    expect(find.text('—'), findsNWidgets(4));
    expect(find.text('Not checked in'), findsNothing);
  });

  testWidgets('an order that was just sent is on the list', (tester) async {
    final office = Office();
    final router = await open(tester, office.server);
    router.go('/requests');
    await turn(tester);
    await tester.tap(find.widgetWithText(FloatingActionButton, 'New order'));
    await turn(tester);
    // Sent: the confirmation takes the place of the form, and the order that of the confirmation.
    office.orders.insert(0, order(9));
    router.pushReplacement('/requests/o9/done');
    await turn(tester);
    await tester.tap(find.text('View request'));
    await turn(tester);
    await tester.pageBack();
    await turn(tester);
    await settle(tester);
    expect(find.text('My orders'), findsOneWidget);
    expect(find.text('PR-9'), findsOneWidget);
  });

  testWidgets('an order changed after a failed send arrives as it is on the screen', (tester) async {
    final office = Office(), answer = office.server.answer;
    final photo = File('${Directory.systemTemp.path}/eco_test_proof.png')..writeAsBytesSync(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='));
    addTearDown(() {
      try {
        photo.deleteSync();
      } catch (_) {} // Windows: still on the screen
    });
    final router = await open(tester, office.server);
    router.push('/requests/new');
    await turn(tester);

    Future<void> press(Finder button) async {
      await tester.ensureVisible(button);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(button);
      await turn(tester);
    }

    /// Presses the button and waits until [last] is asked for: reading the photo takes real time.
    Future<void> send({required String last}) async {
      await press(find.widgetWithText(ElevatedButton, 'Submit request'));
      for (var i = 0; i < 100 && office.server.to(last).isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await turn(tester);
    }

    await press(find.widgetWithText(OutlinedButton, 'Choose distributor'));
    await press(find.text('Firm 1'));
    await press(find.widgetWithText(ElevatedButton, 'Next').first);
    await press(find.text('Add product'));
    await press(find.text('Inverter 1'));
    await press(find.widgetWithText(ElevatedButton, 'Next').last);
    await tester.enterText(find.widgetWithText(TextField, 'Amount paid (₹)'), '5000');
    await tester.enterText(find.widgetWithText(TextField, 'Transaction ID / UTR'), 'UTR123456');
    tester.widget<PhotoStrip>(find.byType(PhotoStrip)).onChanged([photo]);
    await tester.pump();

    // The order is made, but the photo of the payment does not get through.
    office.server.answer = (r) => r.path.endsWith('/payment-proof') ? answerWith({'message': 'busy'}, 503) : answer(r);
    await send(last: '/v1/purchase-requests/o9/payment-proof');
    expect(office.server.to('/v1/purchase-requests'), hasLength(1));
    expect(office.server.to('/v1/purchase-requests/o9/payment-proof'), isNotEmpty);
    expect(office.server.to('/v1/purchase-requests/o9/submit'), isEmpty);

    // They go back, take one more, and send again.
    await tester.binding.handlePopRoute();
    await turn(tester);
    await press(find.byIcon(Icons.add_circle).last);
    await press(find.widgetWithText(ElevatedButton, 'Next').last);
    office.server.answer = answer;
    office.server.calls.clear();
    await send(last: '/v1/purchase-requests/o9/submit');
    expect(office.server.to('/v1/purchase-requests/o9/submit'), hasLength(1));
    final draft = office.server.to('/v1/purchase-requests/o9/draft').single;
    expect((draft.data as Map)['items'], [{'productId': 'p1', 'quantity': 2}]);
  });

  testWidgets('an order for a distributor starts at once, and the products are searched for', (tester) async {
    final office = Office();
    final router = await open(tester, office.server);
    router.push('/distributors');
    await turn(tester);
    office.server.calls.clear();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Order').first);
    await turn(tester);
    expect(find.text('Order request'), findsOneWidget);
    expect(find.text('Firm 1'), findsWidgets);
    expect(office.server.calls, isEmpty);

    await tester.ensureVisible(find.text('Add product'));
    await tester.tap(find.text('Add product'));
    await turn(tester);
    await tester.enterText(find.byType(TextField).last, 'inv');
    await tester.pump(const Duration(milliseconds: 450));
    await settle(tester);
    final asked = office.server.to('/v1/products');
    expect(asked, hasLength(2));
    expect(asked.last.queryParameters, containsPair('search', 'inv'));
    expect(asked.last.queryParameters, containsPair('active', 'true'));
  });

  testWidgets('a correction shows the order that was sent back, without the list of all products', (tester) async {
    final office = Office();
    final router = await open(tester, office.server);
    office.server.calls.clear();
    router.push('/requests/o1/correct');
    await turn(tester);
    expect(find.text('Inverter 1'), findsOneWidget);
    expect(find.text('M1 · S1'), findsOneWidget);
    expect(office.server.to('/v1/products'), isEmpty);
  });

  testWidgets('a long list arrives page by page', (tester) async {
    final office = Office()..orders = [for (var i = 1; i <= 70; i++) order(i)];
    final router = await open(tester, office.server);
    router.go('/requests');
    await turn(tester);
    expect(office.server.to('/v1/purchase-requests'), hasLength(1));
    await tester.scrollUntilVisible(find.text('PR-70'), 900, scrollable: find.byType(Scrollable).last, maxScrolls: 60);
    expect([for (final c in office.server.to('/v1/purchase-requests')) c.queryParameters['page']], [1, 2]);
  });

  testWidgets('attendance: today stands above all earlier days', (tester) async {
    final office = Office();
    final router = await open(tester, office.server);
    router.go('/attendance');
    await turn(tester);
    expect(find.text('Check-in (GPS)'), findsOneWidget);
    expect(find.text('24 Dec 2026'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('16 Oct 2026'), 900, scrollable: find.byType(Scrollable).last, maxScrolls: 60);
    expect([for (final c in office.server.to('/v1/attendance/history')) c.queryParameters['page']], [1, 2, 3]);
  });

  testWidgets('an engineer sees the open jobs, wherever they stand among the closed ones', (tester) async {
    final office = Office()..jobs = [for (var i = 1; i <= 120; i++) job(i, i == 110 ? 'pending' : 'closed')];
    final router = await open(tester, office.server, engineer);
    router.go('/tickets');
    await turn(tester);
    expect(find.text('Customer 110'), findsOneWidget);
    expect(find.text('Customer 1'), findsNothing);
    await tester.tap(find.widgetWithText(Tab, 'New'));
    await turn(tester);
    expect(find.text('No new tickets'), findsOneWidget);
  });

  testWidgets('a leave notice is read at the moment it is opened, and unread again when that is refused', (tester) async {
    final office = Office()..notes = [{'id': 'n1', 'event': 'leave_approved', 'title': 'Leave approved', 'body': 'casual', 'isRead': false, 'createdAt': '2026-12-20T05:00:00.000Z'}];
    final router = await open(tester, office.server), answer = office.server.answer;
    router.push('/leaves');
    await turn(tester);
    const dot = ValueKey('leave-update-unread');
    expect(find.byKey(dot), findsOneWidget);
    final gate = Completer<Object?>();
    office.server.answer = (r) => r.method == 'POST' ? gate.future : answer(r);
    await tester.tap(find.text('Leave approved'));
    await tester.pump();
    expect(find.byKey(dot), findsNothing);
    gate.complete(answerWith({'message': 'Not now'}, 409));
    await settle(tester);
    expect(find.byKey(dot), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
  });

  testWidgets('"Expenses" are the person\'s own, and what waits for a decision is counted', (tester) async {
    final office = Office()..expenses = [{'id': 'x1', 'category': 'Fuel', 'amount': 120, 'claimedAmount': 120, 'expenseDate': '2026-12-20', 'status': 'submitted'}];
    final router = await open(tester, office.server, hr);
    router.push('/expenses');
    await turn(tester);
    expect(find.descendant(of: find.byType(SummaryStrip), matching: find.text('₹120')), findsOneWidget);
    expect(office.server.to('/v1/expenses').last.queryParameters['employeeId'], 'e6');
    for (final page in ['/leaves', '/payslips']) {
      router.push(page);
      await turn(tester);
      expect(office.server.to(page == '/leaves' ? '/v1/leaves' : '/v1/payroll').last.queryParameters['employeeId'], 'e6', reason: page);
    }
  });

  testWidgets('the totals of the claims are those of the server, not of the first page', (tester) async {
    final office = Office(), answer = office.server.answer;
    office.server.answer = (r) => r.path == '/v1/expenses' ? pageOf([{'id': 'x1', 'category': 'Fuel', 'amount': 120, 'expenseDate': '2026-12-20', 'status': 'submitted'}], r, {'summary': {'pending': 4500, 'approved': 9000, 'rejected': 0}}) : answer(r);
    final router = await open(tester, office.server);
    router.push('/expenses');
    await turn(tester);
    expect(find.text('₹4,500'), findsOneWidget);
    expect(find.text('₹9,000'), findsOneWidget);
  });
}
