import 'dart:async';
import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vyapar_setu/data.dart';
import 'package:vyapar_setu/demo/demo_server.dart';
import 'package:vyapar_setu/main.dart';
import 'package:vyapar_setu/screens/home.dart';
import 'package:vyapar_setu/screens/notifications.dart';
import 'package:vyapar_setu/screens/orders.dart';
import 'package:vyapar_setu/screens/payments.dart';
import 'package:vyapar_setu/screens/products.dart';
import 'package:vyapar_setu/ui.dart';

http.Response _json(Object? body, [int code = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), code);
http.Response _list(List<Object> rows) => _json({'data': rows, 'meta': {'total': rows.length}});

typedef _Answer = FutureOr<http.Response> Function(http.Request req);

Api _api(_Answer answer, {String? token = 't1'}) => Api(baseUrl: 'https://api.test/api', client: MockClient((req) async => answer(req)))..token = token;

String? _key(http.Request r) => r.headers['Idempotency-Key'];

/// An order as the list of a newer server gives it: with its payment and its delivery.
Json _order(int n, {String status = 'approved', String pay = 'verified', Json? payment, Json? shipment}) => {
      'id': 'o$n',
      'requestNo': 'PR-$n',
      'status': status,
      'paymentStatus': pay,
      'createdAt': '2026-12-01T10:00:00Z',
      'itemCount': 2,
      'totalQuantity': 5,
      'payment': payment,
      'shipment': shipment,
    };

Json _paid(String status) => {'status': status, 'amount': 1000, 'method': 'upi', 'utrRaw': 'UTR1', 'paymentDate': '2026-12-02'};

Future<void> _open(WidgetTester tester, Widget screen, {Size size = const Size(360, 720)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: appTheme(), home: screen));
  await tester.pump(const Duration(milliseconds: 50));
}

Widget _home(OrderStore store) => HomeScreen(store: store, name: 'Lake City Traders', role: 'Distributor', onOpenPayments: () {}, arrived: ChangeNotifier());

void main() {
  group('saves', () {
    test('carry a key of their own once someone is signed in, unless the caller has one', () async {
      final seen = <String?>[];
      final api = _api((req) {
        seen.add(_key(req));
        return _json({'data': {}});
      });
      await api.post('/a', {'n': 1});
      await api.patch('/a', {'n': 1});
      await api.upload('/a/photo', {'amount': '5'}, [1, 2, 3], 'receipt.jpg');
      expect(seen.toSet(), hasLength(3));
      expect(seen, everyElement(isNotNull));

      seen.clear();
      await api.post('/orders', {'n': 1}, {'Idempotency-Key': 'my-own-key-1'});
      expect(seen, ['my-own-key-1']);

      seen.clear();
      api.token = null;
      await api.post('/v1/auth/login', {'identifier': '9000000000'});
      expect(seen, [null]);
    });

    test('are sent again under the same key when their answer was lost, and done once when tapped twice', () async {
      final seen = <String?>[];
      var answer = Future<http.Response>.error(http.ClientException('Connection reset'))..ignore();
      final api = _api((req) {
        seen.add(_key(req));
        return answer;
      });
      await expectLater(api.post('/orders/1/cancel'), throwsA(isA<ApiException>().having((e) => e.status, 'status', 0)));
      expect(seen, hasLength(1), reason: 'a save is never repeated by itself');
      answer = Future.value(_json({'data': {'status': 'cancelled'}}));
      await Future.wait([api.post('/orders/1/cancel'), api.post('/orders/1/cancel')]);
      expect(seen, hasLength(2));
      expect(seen[1], seen[0]);
      await api.post('/orders/1/cancel');
      expect(seen[2], isNot(seen[0]));
    });
  });

  test('a read is tried a second time after a broken connection, not after a refusal', () async {
    var asked = 0;
    expect(await _api((_) => ++asked == 1 ? throw http.ClientException('Connection closed') : _json({'data': 1})).get('/a'), {'data': 1});
    expect(asked, 2);
    asked = 0;
    await expectLater(_api((_) => ++asked > 0 ? _json({'message': 'No', 'code': 'NOT_YOURS'}, 403) : _json({})).get('/a'), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'NOT_YOURS')));
    expect(asked, 1);
  });

  testWidgets('an answer that starts but never ends is given up', (tester) async {
    final api = Api(baseUrl: 'https://api.test/api', client: MockClient.streaming((_, _) async => http.StreamedResponse(StreamController<List<int>>().stream, 200)));
    Object? error;
    unawaited(api.get('/a').then<void>((_) {}, onError: (Object e) => error = e));
    await tester.pump(const Duration(seconds: 60));
    expect(error, isNull);
    await tester.pump(const Duration(seconds: 11));
    expect('$error', contains('taking too long'));
  });

  test('payments and deliveries come with the list: no order is read by itself, and all of them count', () async {
    final calls = <String>[];
    final store = OrderStore(_api((req) {
      calls.add(req.url.path);
      return _list([
        for (var i = 0; i < 60; i++) _order(i, payment: _paid('verified'), shipment: {'status': i < 50 ? 'delivered' : 'dispatched'}),
        _order(60, status: 'submitted', pay: 'pending', payment: _paid('pending')),
        _order(61, status: 'submitted', pay: 'pending'),
        _order(62, status: 'draft', pay: 'pending'),
      ]);
    }));
    await store.load();
    await store.loadBills();
    expect(calls, ['/api/v1/purchase-requests']);
    expect(store.orders.where(OrderTab.delivered.holds), hasLength(50));
    expect(store.orders.where(OrderTab.dispatch.holds), hasLength(10));
    int bills(PayState s) => store.bills.where((b) => b.state == s).length;
    expect([bills(PayState.paid), bills(PayState.fresh), bills(PayState.due)], [60, 1, 1]);
    expect([store.deliveriesLoaded, store.deliveriesPartial, store.billsPartial], [true, false, false]);
  });

  testWidgets('home: shapes first, then the orders, which stay when a refresh fails', (tester) async {
    var answer = Completer<http.Response>();
    final store = OrderStore(_api((req) => req.url.path.endsWith('/purchase-requests') ? answer.future : _json({'data': {}})))..load();
    await _open(tester, _home(store), size: const Size(400, 1400));
    expect(find.byType(CardsSkeleton), findsOneWidget);
    expect(find.text('You have no orders yet.'), findsNothing);
    final before = tester.getTopLeft(find.text('Products'));
    answer.complete(_list([_order(1, payment: _paid('verified'))]));
    await tester.pumpAndSettle();
    expect(find.text('PR-1'), findsOneWidget);
    expect(find.byType(CardsSkeleton), findsNothing);
    expect(tester.getTopLeft(find.text('Products')), before, reason: 'nothing above the orders may move');

    answer = Completer()..complete(_json({'message': 'The server is busy'}, 500));
    await store.load();
    await tester.pumpAndSettle();
    expect(find.text('PR-1'), findsOneWidget);
    expect(find.text('Not up to date. The server is busy'), findsOneWidget);
    answer = Completer()..complete(_list([_order(1), _order(2)]));
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('PR-2'), findsOneWidget);
    expect(find.byType(StaleNote), findsNothing);
    expect(tester.takeException(), isNull);
    store.dispose();
  });

  testWidgets('home: an empty list offers the first order, a search without a result offers all orders again', (tester) async {
    var rows = <Object>[];
    final store = OrderStore(_api((req) => req.url.path.endsWith('/purchase-requests') ? _list(rows) : _json({'data': {}})))
      ..mayOrder = true
      ..productsLoaded = true;
    await store.load();
    await _open(tester, _home(store), size: const Size(400, 1400));
    await tester.pumpAndSettle();
    expect(find.text('No orders placed yet'), findsOneWidget);
    expect(find.text('Place your first order'), findsOneWidget);

    rows = [_order(1), _order(2)];
    await store.load();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '77');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('PR-1'), findsOneWidget, reason: 'the list waits for the typing to stop');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('No order matches "77".'), findsOneWidget);
    await tester.tap(find.text('Show all orders'));
    await tester.pumpAndSettle();
    expect(find.text('PR-1'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    store.dispose();
  });

  testWidgets('an order shows at once what the list knows, and the products when they arrive', (tester) async {
    var answer = Completer<http.Response>();
    final store = OrderStore(_api((req) => req.url.path.endsWith('/history') ? _json({'data': {'statusLog': []}}) : answer.future))..mayOrder = true;
    final row = _order(7, status: 'submitted', pay: 'pending', payment: _paid('pending'));
    await _open(tester, OrderScreen(store: store, order: row), size: const Size(400, 1400));
    expect(find.text('₹1,000'), findsOneWidget);
    expect(find.text('Products (2)'), findsOneWidget);
    expect(find.byType(LinesSkeleton), findsOneWidget);
    // Its buttons are in their place already, but wait for the full record.
    final cancel = find.widgetWithText(TextButton, 'Cancel order');
    expect(tester.widget<TextButton>(cancel).onPressed, isNull);
    final place = tester.getTopLeft(find.text('Products (2)'));

    answer.complete(_json({'message': 'The server is busy'}, 500));
    await tester.pumpAndSettle();
    expect(find.text('₹1,000'), findsOneWidget);
    answer = Completer()
      ..complete(_json({
        'data': {
          ...row,
          'items': [
            for (final name in ['Inverter', 'Battery']) {'productSnapshot': {'name': name}, 'quantity': 2}
          ],
        },
      }));
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Battery'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Products (2)')), place);
    expect(tester.widget<TextButton>(cancel).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payments: no sums before they are known', (tester) async {
    final answer = Completer<http.Response>();
    final store = OrderStore(_api((_) => answer.future))..load();
    await _open(tester, PaymentsScreen(store: store));
    expect(find.text('–'), findsNWidgets(3));
    expect(find.textContaining('₹'), findsNothing);
    answer.complete(_list([_order(1, payment: _paid('verified')), _order(2, status: 'submitted', pay: 'pending')]));
    await tester.pumpAndSettle();
    expect(find.text('₹1,000'), findsWidgets);
    expect(find.text('–'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'New'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show all payments'));
    await tester.pumpAndSettle();
    expect(find.text('PR-2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('notifications: "Mark all read" shows at once and is taken back when the server refuses', (tester) async {
    final answer = Completer<http.Response>();
    final note = {'id': 'n1', 'title': 'Order approved', 'body': 'PR-1', 'isRead': false, 'createdAt': '2026-12-20T10:00:00Z'};
    await _open(tester, NotificationsScreen(api: _api((req) => req.method == 'GET' ? _list([note]) : answer.future)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark all read'));
    await tester.pump();
    expect(find.text('Mark all read'), findsNothing);
    answer.complete(_json({'message': 'The server is busy'}, 500));
    await tester.pumpAndSettle();
    expect(find.text('Mark all read'), findsOneWidget);
    expect(find.text('The server is busy'), findsOneWidget);
  });

  testWidgets('a page opens without a fault after every tab was visited, with large letters too', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = const Size(700, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = Session(Api(client: demoClient(), baseUrl: 'https://demo.local/api'), vault: DemoVault()..write('t'), numbers: DemoBook());
    await tester.pumpWidget(DistributorApp(session: session));
    await session.restore();
    await tester.pumpAndSettle();
    for (final label in ['Payments', 'Service', 'Connect', 'Profile', 'Home']) {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: label);
    }
    // "New order" and "Raise request" stand on two tabs; the way to the next page must tell them apart.
    await tester.tap(find.text('New order'));
    await tester.pumpAndSettle();
    expect(find.text('Continue to payment'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('products: more columns where there is room, and only cards near the screen are built', (tester) async {
    final store = OrderStore(_api((_) => _json({'data': {}})))
      ..products = [for (var i = 0; i < 200; i++) {'id': 'p$i', 'name': 'Product $i', 'imageUrl': 'https://img.test/$i.webp'}]
      ..productsLoaded = true;
    await _open(tester, ProductsScreen(store: store));
    double left(int i) => tester.getTopLeft(find.text('Product $i')).dx;
    expect(left(2), left(0));
    expect(find.byType(ProductCard).evaluate().length, lessThan(20));
    expect(find.byType(NetPhoto), findsWidgets);
    await _open(tester, ProductsScreen(store: store), size: const Size(840, 1000));
    expect(left(4), left(0));
    expect(left(3), greaterThan(left(2)));

    await tester.enterText(find.byType(TextField), 'nothing');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show all products'));
    await tester.pumpAndSettle();
    expect(find.text('200 products'), findsOneWidget);
  });
}
