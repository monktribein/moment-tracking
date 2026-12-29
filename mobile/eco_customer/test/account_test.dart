import 'package:eco_core/eco_core.dart';
import 'package:eco_customer/main.dart';
import 'package:eco_customer/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../eco_core/test/fake_server.dart';

/// The customer's own account and request, as the server keeps them.
class Shop {
  Map<String, dynamic> me = {'name': 'Asha Rao', 'mobile': '9000000010', 'email': 'asha@example.test', 'address': '1 Old Road', 'city': 'Agra', 'state': 'Uttar Pradesh', 'pin': '282001', 'products': 2, 'complaints': 1};
  Map<String, dynamic> request = {'id': 'c1', 'complaintNo': 'C-1', 'category': 'battery_low_backup', 'productCategory': 'battery', 'model': 'B150', 'serialNo': 'S1', 'status': 'open', 'createdAt': '2026-12-20T05:00:00.000Z', 'timeline': const [], 'description': 'Dies early'};
  final sent = <String, Object?>{};

  late final server = FakeServer((r) {
    if (r.method != 'GET') sent['${r.method} ${r.path}'] = r.data;
    if (r.method == 'PATCH') me = {...me, ...(r.data as Map).cast<String, dynamic>()};
    if (r.path.endsWith('/cancel')) request = {...request, 'status': 'cancelled'};
    return switch (r.path) {
      '/v1/complaints' => pageOf([request], r),
      '/v1/notifications' => pageOf(const [], r, {'unread': 0}),
      '/v1/customers/me' => {'success': true, 'data': me},
      '/v1/auth/me' => {'success': true, 'data': {'id': 'u1', 'role': 'customer', 'name': me['name']}},
      '/v1/customers/me/delete' => {'success': true, 'data': {'deleted': true}},
      _ => {'success': true, 'data': request},
    };
  });
}

Future<GoRouter> open(WidgetTester tester, FakeServer server) => openApp(tester, server, const EcoCustomerApp(), routerProvider, user: const {'id': 'u1', 'role': 'customer', 'name': 'Asha Rao'});

Future<void> press(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await turn(tester);
  await tester.tap(what);
  await turn(tester);
}

void main() {
  testWidgets('the customer changes their name and address, and the profile shows it', (tester) async {
    final shop = Shop();
    final router = await open(tester, shop.server);
    router.go('/profile');
    await turn(tester);
    await press(tester, find.text('Edit name and address'));
    await tester.enterText(find.widgetWithText(TextFormField, 'Full name *'), '');
    await press(tester, find.text('Save'));
    expect(find.text('Enter your name'), findsOneWidget);
    expect(shop.sent, isEmpty);

    await tester.enterText(find.widgetWithText(TextFormField, 'Full name *'), 'Asha Devi');
    await tester.enterText(find.widgetWithText(TextFormField, 'Address (used for service visits)'), '7 New Road');
    await press(tester, find.text('Save'));
    expect(shop.sent['PATCH /v1/customers/me'], {'name': 'Asha Devi', 'email': 'asha@example.test', 'pin': '282001', 'address': '7 New Road', 'city': 'Agra', 'state': 'Uttar Pradesh'});
    await settle(tester);
    expect(find.text('Asha Devi'), findsWidgets);
    expect(find.textContaining('7 New Road'), findsOneWidget);
  });

  testWidgets('an open request can be cancelled; afterwards it only says so', (tester) async {
    final shop = Shop();
    final router = await open(tester, shop.server);
    router.go('/complaints/c1');
    await turn(tester);
    await press(tester, find.text('Cancel request'));
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel request'));
    await settle(tester);
    expect(shop.sent['POST /v1/complaints/c1/cancel'], isEmpty);
    expect(find.textContaining('This request was cancelled'), findsOneWidget);
    expect(find.text('Cancel request'), findsNothing);
    expect(find.textContaining('reached the dealer'), findsNothing);
  });

  testWidgets('a request the field agent works on cannot be cancelled', (tester) async {
    final shop = Shop()..request['status'] = 'in_progress';
    final router = await open(tester, shop.server);
    router.go('/complaints/c1');
    await turn(tester);
    expect(find.text('C-1'), findsOneWidget);
    expect(find.text('Cancel request'), findsNothing);
  });

  testWidgets('deleting the account asks for the password, then signs out', (tester) async {
    final shop = Shop();
    final router = await open(tester, shop.server);
    router.go('/profile');
    await turn(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -1500)); // it is under everything else
    await turn(tester);
    await press(tester, find.text('Delete account'));
    await press(tester, find.text('Delete my account'));
    expect(find.text('Enter your password'), findsOneWidget);
    expect(shop.sent, isEmpty);

    await tester.enterText(find.byType(TextField), '1234');
    await press(tester, find.text('Delete my account'));
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await settle(tester);
    expect(shop.sent['POST /v1/customers/me/delete'], {'password': '1234'});
    expect(find.text('Your account was deleted.'), findsOneWidget);
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
