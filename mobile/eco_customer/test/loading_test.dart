import 'dart:async';

import 'package:eco_core/eco_core.dart';
import 'package:eco_customer/main.dart';
import 'package:eco_customer/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../eco_core/test/fake_server.dart';

Map<String, dynamic> request(int i, String status) => {'id': 'c$i', 'complaintNo': 'C-$i', 'category': 'battery_low_backup', 'productCategory': 'battery', 'model': 'B150', 'serialNo': 'S$i', 'status': status, 'createdAt': '2026-12-20T05:00:00.000Z', 'timeline': const [], 'description': 'Dies early'};

Map<String, dynamic> product(int i, String warranty) => {'id': 'p$i', 'category': 'battery', 'model': 'Model $i', 'serialNo': 'S$i', 'warrantyStatus': warranty, 'warrantyState': warranty == 'eligible' ? 'active' : warranty};

class Shop {
  final requests = [request(1, 'open'), request(2, 'in_progress'), request(3, 'closed')];
  final products = [product(1, 'eligible'), product(2, 'pending')];

  late final server = FakeServer((r) => switch (r.path) {
        '/v1/complaints' => pageOf(requests, r),
        '/v1/customer-products' => pageOf([for (final p in products) if (r.queryParameters['warrantyStatus'] == null || p['warrantyStatus'] == r.queryParameters['warrantyStatus']) p], r),
        '/v1/notifications' => pageOf(const [], r, {'unread': 3}),
        '/v1/customers/me' => {'success': true, 'data': {'name': 'Asha Rao', 'mobile': '9000000010', 'products': 2, 'openComplaints': 1}},
        _ => {'success': true, 'data': requests.firstWhere((c) => r.path.endsWith('/${c['id']}'), orElse: () => const {})},
      });
}

Future<GoRouter> open(WidgetTester tester, FakeServer server) => openApp(tester, server, const EcoCustomerApp(), routerProvider, user: const {'id': 'u1', 'role': 'customer', 'name': 'Asha Rao'});

void main() {
  testWidgets('the home screen stands at once, and nothing moves when the figures arrive', (tester) async {
    final shop = Shop(), answer = shop.server.answer, gate = Completer<void>();
    shop.server.answer = (r) => gate.future.then((_) => answer(r));
    await open(tester, shop.server);
    expect(find.text('Asha Rao'), findsOneWidget);
    expect(find.text('Register Product'), findsOneWidget);
    // All asked for at the same time.
    expect({for (final c in shop.server.calls) c.path}, {'/v1/customers/me', '/v1/complaints', '/v1/notifications'});
    final tiles = tester.getRect(find.text('Register Product'));
    gate.complete();
    await settle(tester);
    expect(find.textContaining('2 products registered'), findsOneWidget);
    expect(find.text('C-1'), findsOneWidget);
    expect(tester.getRect(find.text('Register Product')), tiles);
  });

  testWidgets('one request for the products of all four tabs, each with its own words when it is empty', (tester) async {
    final shop = Shop();
    final router = await open(tester, shop.server);
    router.go('/products');
    await turn(tester);
    expect(find.text('Battery · Model 1'), findsOneWidget);
    expect(find.text('Battery · Model 2'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, 'Under warranty'));
    await turn(tester);
    expect(find.text('Battery · Model 1'), findsOneWidget);
    expect(find.text('Battery · Model 2'), findsNothing);
    await tester.ensureVisible(find.widgetWithText(Tab, 'Out of warranty'));
    await turn(tester);
    await tester.tap(find.widgetWithText(Tab, 'Out of warranty'));
    await turn(tester);
    expect(find.text('No product out of warranty'), findsOneWidget);
    expect(shop.server.to('/v1/customer-products'), hasLength(1));

    await tester.drag(find.text('No product out of warranty'), const Offset(0, 300));
    await turn(tester);
    expect(shop.server.to('/v1/customer-products'), hasLength(2));
  });

  testWidgets('a product that was just registered is on the list', (tester) async {
    final shop = Shop();
    final router = await open(tester, shop.server);
    router.go('/products');
    await turn(tester);
    await tester.tap(find.widgetWithText(FloatingActionButton, 'Register product'));
    await turn(tester);
    shop.products.add(product(9, 'pending'));
    router.pop();
    await turn(tester);
    await settle(tester);
    expect(find.text('Battery · Model 9'), findsOneWidget);
  });

  testWidgets('a request that was just raised is on the list', (tester) async {
    final shop = Shop();
    final router = await open(tester, shop.server);
    router.go('/requests');
    await turn(tester);
    await tester.tap(find.widgetWithText(FloatingActionButton, 'New request'));
    await turn(tester);
    // Sent: the form is replaced by the confirmation, and that by the request.
    shop.requests.insert(0, request(9, 'open'));
    router.pushReplacement('/complaints/c9/done');
    await turn(tester);
    expect(find.text('C-9'), findsOneWidget);
    await tester.tap(find.text('Track request'));
    await turn(tester);
    await tester.pageBack();
    await turn(tester);
    await settle(tester);
    expect(find.text('My requests'), findsOneWidget);
    expect(find.text('C-9'), findsOneWidget);
  });

  testWidgets('the form for a request can be left while it is loading, and asks for both things at once', (tester) async {
    final shop = Shop(), answer = shop.server.answer, gate = Completer<void>();
    final router = await open(tester, shop.server);
    shop.server.answer = (r) => gate.future.then((_) => answer(r));
    shop.server.calls.clear();
    router.push('/complaints/new');
    await turn(tester);
    expect(find.byType(BackButton), findsOneWidget);
    expect({for (final c in shop.server.calls) c.path}, containsAll(['/v1/customer-products', '/v1/customers/me']));
    gate.complete();
    await settle(tester);
    expect(find.text('Submit request'), findsWidgets);
  });

  testWidgets('a raised request is confirmed even when its number cannot be loaded', (tester) async {
    final shop = Shop();
    final router = await open(tester, shop.server);
    shop.server.answer = (r) => answerWith({'message': 'busy'}, 500);
    router.push('/complaints/c1/done');
    await turn(tester);
    expect(find.text('Your service request is registered'), findsOneWidget);
    expect(find.textContaining('You find it under My requests'), findsOneWidget);
    expect(find.byType(ErrorView), findsNothing);
  });
}
