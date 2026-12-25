import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vyapar_setu/data.dart';
import 'package:vyapar_setu/main.dart';
import 'package:vyapar_setu/screens/orders.dart';
import 'package:vyapar_setu/ui.dart';

class MemoryVault implements TokenVault {
  String? token;
  @override
  Future<String?> read() async => token;
  @override
  Future<void> write(String t) async => token = t;
  @override
  Future<void> clear() async => token = null;
}

/// id: (order status, payment status of the order, payment record status or null)
const orders = {
  'o1': ('submitted', 'pending', 'pending'),
  'o2': ('approved', 'verified', 'verified'),
  'o3': ('processed', 'verified', 'verified'),
  'o4': ('rejected', 'pending', null),
  'o5': ('submitted', 'pending', null),
  'o6': ('processed', 'verified', 'verified'),
  'o7': ('approved', 'verified', 'verified'),
};

/// The shipment in an order's full record. The list never has it.
const shipments = {'o3': 'dispatched', 'o6': 'delivered', 'o7': 'dispatched'};

Json summary(String id) => {'id': id, 'requestNo': 'PR-$id', 'status': orders[id]!.$1, 'paymentStatus': orders[id]!.$2, 'createdAt': '2026-12-01T10:00:00Z', 'itemCount': 1, 'totalQuantity': 4};

Json record(String id) => {
      ...summary(id),
      'shipment': shipments[id] == null ? null : {'status': shipments[id], 'shipmentNo': 'SH-$id'},
      'items': [
        {'productSnapshot': {'name': 'Inverter PS1100', 'model': 'PS1100'}, 'quantity': 4}
      ],
      'payment': orders[id]!.$3 == null ? null : {'status': orders[id]!.$3, 'amount': 1000, 'method': 'upi', 'utrRaw': 'UTR$id', 'paymentDate': '2026-12-02'},
    };

class MemoryBook implements NumberBook {
  final saved = <String, String>{};
  @override
  Future<String?> read(String key) async => saved[key];
  @override
  Future<void> write(String key, String? number) async => number == null ? saved.remove(key) : saved[key] = number;
}

http.Response reply(Object body, [int code = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), code, headers: {'content-type': 'application/json'});

final raised = <Map>[];

/// New passwords the server was asked to save.
final passwords = <String>[];

/// [partner] is what the server calls the account in `partnerType`; null is an older server, which does not say.
Future<(List<String>, Session)> start(WidgetTester tester, {String role = 'distributor', String? partner = 'distributor', List<String> permissions = const [], bool signedIn = true}) async {
  tester.view.physicalSize = const Size(360, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final calls = <String>[];
  final user = {'id': 'u1', 'name': 'Lake City Traders', 'role': role, 'partnerType': ?partner, 'permissions': permissions, 'distributorId': role == 'distributor' ? 'd1' : null, 'company': {'name': 'Acme'}};
  final api = Api(
    baseUrl: 'https://api.test/api',
    client: MockClient((req) async {
      final path = req.url.path.replaceFirst('/api', '');
      calls.add('${req.method} $path');
      if (path == '/v1/auth/login') {
        if ((jsonDecode(req.body) as Map)['password'] != 'right') return reply({'message': 'Invalid email, mobile number or password'}, 401);
        return reply({'data': {'token': 't1', 'user': user}});
      }
      if (path == '/v1/auth/me') return reply({'data': user});
      if (path == '/v1/auth/forgot-password') return reply({'data': {'message': 'sent'}});
      if (path == '/v1/auth/reset-password') {
        final body = jsonDecode(req.body) as Map;
        if (body['otp'] != '123456') return reply({'message': 'The code is incorrect.'}, 400);
        passwords.add('${body['identifier']}:${body['newPassword']}');
        return reply({'data': {'message': 'done'}});
      }
      if (path == '/v1/auth/change-password') {
        passwords.add('${(jsonDecode(req.body) as Map)['newPassword']}');
        return reply({'data': {'token': 't2', 'expiresIn': '8h'}});
      }
      if (path == '/v1/complaints/for-customer') {
        raised.add(jsonDecode(req.body) as Map);
        return reply({'data': {'id': 'c9', 'complaintNo': 'C-0009'}});
      }
      if (path == '/v1/complaints') return reply({'data': [{'id': 'c1', 'complaintNo': 'C-0001', 'status': 'assigned', 'category': 'battery_not_charging', 'customerName': 'Mohan', 'model': 'T-1500', 'createdAt': '2026-12-10T10:00:00Z', 'engineerName': 'Ravi'}, {'id': 'c2', 'complaintNo': 'C-0002', 'status': 'closed', 'category': 'inverter_not_working', 'customerName': 'Sita', 'createdAt': '2026-12-01T10:00:00Z'}], 'meta': {'total': 2}});
      if (path == '/v1/notifications') return reply({'data': [{'id': 'n1', 'event': 'purchase.approved', 'title': 'Order approved', 'body': 'PR-o1 is approved', 'isRead': false, 'createdAt': '2026-12-20T10:00:00Z'}, {'id': 'n2', 'event': 'x', 'title': 'Old note', 'body': '', 'isRead': true, 'createdAt': '2026-12-01T10:00:00Z'}], 'meta': {'total': 2}, 'unread': 1});
      if (path.startsWith('/v1/notifications/')) return reply({'data': {'read': true}});
      if (path == '/v1/products') return reply({'data': [{'id': 'p1', 'name': 'Solar Inverter X', 'model': 'X1', 'sku': 'SKU-1'}], 'meta': {'total': 1}});
      if (path == '/v1/purchase-requests') return reply({'data': [for (final id in orders.keys) summary(id)], 'meta': {'total': orders.length}});
      if (path.endsWith('/history')) return reply({'data': {'statusLog': [{'toStatus': 'submitted', 'at': '2026-12-01T10:00:00Z'}]}});
      if (path.startsWith('/v1/purchase-requests/')) return reply({'data': record(path.split('/').last)});
      if (path == '/v1/distributors/d1') return reply({'data': {'firmName': 'Lake City Traders', 'distributorCode': 'DST-1', 'executiveName': 'Neha Gupta', 'assignedExecutiveId': 'e1', 'mobile': '9000000000', 'gstin': '08ABCDE1234F1Z5'}});
      return reply({'data': {}});
    }),
  );
  final session = Session(api, vault: MemoryVault()..token = signedIn ? 't1' : null, numbers: MemoryBook());
  await tester.pumpWidget(DistributorApp(session: session));
  await session.restore();
  await tester.pumpAndSettle();
  return (calls, session);
}

Future<void> tab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
  await tester.pumpAndSettle();
}

void main() {
  homeTests();
  dealerTests();
  testWidgets('login: a wrong password is explained, the right one opens the orders', (tester) async {
    await start(tester, signedIn: false);
    await tester.enterText(find.byType(TextField).first, '9000000000');
    await tester.enterText(find.byType(TextField).last, 'wrong');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid email, mobile number or password'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'right');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    await toOrders(tester);
    expect(find.text('PR-o1'), findsOneWidget);
  });

  testWidgets('a staff account cannot use the app', (tester) async {
    final (_, session) = await start(tester, role: 'admin', signedIn: false);
    await tester.enterText(find.byType(TextField).first, 'a@b.test');
    await tester.enterText(find.byType(TextField).last, 'right');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('This app is only for distributor and dealer accounts.'), findsOneWidget);
    expect(session.signedIn, isFalse);
    expect(session.api.token, isNull);
  });

  testWidgets('forgot password: a code changes the password, then the new one signs in', (tester) async {
    passwords.clear();
    final (calls, _) = await start(tester, signedIn: false);
    await tester.enterText(find.byType(TextField).first, '9000000000');
    await tester.ensureVisible(find.text('Forgot password?'));
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    expect(find.text('9000000000'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Send code'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(calls, contains('POST /v1/auth/forgot-password'));
    expect(find.text('Enter the code'), findsOneWidget);
    Future<void> submit(String code, String password, String again) async {
      await tester.enterText(find.widgetWithText(TextFormField, '6-digit code'), code);
      await tester.enterText(find.widgetWithText(TextFormField, 'New password (4 to 6 characters)'), password);
      await tester.enterText(find.widgetWithText(TextFormField, 'New password again'), again);
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Change password'));
      await tester.tap(find.widgetWithText(FilledButton, 'Change password'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    await submit('12', 'abc', 'abd');
    expect(find.text('Enter the 6-digit code'), findsOneWidget);
    expect(find.text('Use 4 to 6 characters'), findsOneWidget);
    expect(find.text('The two passwords are not the same'), findsOneWidget);
    await submit('000000', 'abcd', 'abcd');
    expect(find.text('The code is incorrect.'), findsOneWidget);
    await submit('123456', 'abcd', 'abcd');
    await tester.pumpAndSettle();
    expect(passwords, ['9000000000:abcd']);
    expect(find.text('Password changed. Sign in with the new password.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('order tabs are in the asked order and each shows its orders', (tester) async {
    final (calls, _) = await start(tester);
    await toOrders(tester, 'My Orders');
    final chips = tester.widgetList<ChoiceChip>(find.byType(ChoiceChip)).map((c) => (c.label as Text).data).toList();
    expect(chips, ['All', 'Pending', 'Rejected', 'Delivered', 'Approved', 'Dispatch']);
    expect(OrderTab.values.map((t) => [for (final id in orders.keys) if (t.holds(record(id))) id]).toList(), [
      ['o1', 'o2', 'o3', 'o4', 'o5', 'o6', 'o7'],
      ['o1', 'o5'],
      ['o4'],
      ['o6'],
      ['o2'],
      ['o3', 'o7'],
    ]);
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Delivered'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Delivered'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderCard), findsOneWidget);
    expect(find.descendant(of: find.byType(OrderCard), matching: find.text('PR-o6')), findsOneWidget);
    expect(find.descendant(of: find.byType(OrderCard), matching: find.text('Delivered')), findsOneWidget);
    // Only orders that may have been sent are read in full, each once.
    expect(calls.where((c) => c.startsWith('GET /v1/purchase-requests/')).toSet(), {for (final id in ['o2', 'o3', 'o6', 'o7']) 'GET /v1/purchase-requests/$id'});
    expect(calls.where((c) => c.startsWith('GET /v1/purchase-requests/')).length, 4);
  });

  testWidgets('an order shows its products, payment and history', (tester) async {
    await start(tester);
    await toOrders(tester);
    await tester.tap(find.text('PR-o1'));
    await tester.pumpAndSettle();
    expect(find.text('₹1,000'), findsOneWidget);
    expect(find.text('UTRo1'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('History'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('Inverter PS1100'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payments are split into paid, new and due', (tester) async {
    await start(tester);
    expect(Bill.of(record('o1'))!.state, PayState.fresh);
    expect(Bill.of(record('o2'))!.state, PayState.paid);
    expect(Bill.of(record('o4')), isNull);
    expect(Bill.of(record('o5'))!.state, PayState.due);
    await tab(tester, 'Payments');
    expect(find.text('₹4,000'), findsOneWidget); // paid: o2 + o3 + o6 + o7
    expect(find.text('4 orders'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Due'));
    await tester.pumpAndSettle();
    expect(find.text('PR-o5'), findsOneWidget);
    expect(find.byType(Tile), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('connect: the executive comes from the server, a saved number can be called', (tester) async {
    final (_, session) = await start(tester);
    final labels = tester.widget<NavigationBar>(find.byType(NavigationBar)).destinations.map((d) => (d as NavigationDestination).label);
    expect(labels, ['Home', 'Payments', 'Service', 'Connect', 'Profile']);
    await tab(tester, 'Connect');
    expect(find.text('Neha Gupta'), findsOneWidget);
    expect(find.text('Call'), findsNothing);
    await tester.tap(find.text('Add number').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '123');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a phone number of 10 digits or more.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '98765 43210');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Call'), findsOneWidget);
    expect((session.numbers as MemoryBook).saved, {'d1.executive_e1': '9876543210'});
    await tester.scrollUntilVisible(find.text('MANAGER'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('HEAD OFFICE'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile shows the business and signs out', (tester) async {
    final (calls, session) = await start(tester);
    await tab(tester, 'Profile');
    expect(find.text('08ABCDE1234F1Z5'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Sign out'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sign out'));
    await tester.pumpAndSettle();
    expect(calls, contains('POST /v1/auth/logout'));
    expect(session.signedIn, isFalse);
    expect(find.text('Distributor sign in'), findsOneWidget);
  });

  testWidgets('the app only reads: nothing but sign-in calls are sent', (tester) async {
    final (calls, _) = await start(tester);
    await tab(tester, 'Payments');
    await tab(tester, 'Connect');
    await tab(tester, 'Profile');
    expect(calls.where((c) => !c.startsWith('GET ')), everyElement(startsWith('POST /v1/auth/')));
  });
}

void homeTests() {
  testWidgets('home shows payment, approved and delivered, the products and the orders', (tester) async {
    await start(tester);
    for (final label in ['Payment', 'Approved', 'Delivered']) {
      expect(find.text(label), findsWidgets);
    }
    expect(find.text('Products'), findsOneWidget);
    expect(find.text('Solar Inverter X'), findsOneWidget);
    expect(find.text('My Orders'), findsOneWidget);
    await toOrders(tester);
    expect(find.text('PR-o1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

/// The orders sit below the products on the home page.
Future<void> toOrders(WidgetTester tester, [String text = 'PR-o1']) async {
  await tester.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

void dealerTests() {
  testWidgets('a dealer signs in from the Dealer choice and sees the dealer label', (tester) async {
    final (_, session) = await start(tester, partner: 'dealer', signedIn: false);
    await tester.tap(find.text('Dealer'));
    await tester.pumpAndSettle();
    expect(find.text('Dealer sign in'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '9000000000');
    await tester.enterText(find.byType(TextField).last, 'right');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Dealer'), findsWidgets);
    expect(find.text('Products'), findsOneWidget);
    expect(session.isDealer, isTrue);
  });

  testWidgets('an older server does not say who is a dealer: the Dealer choice still signs in', (tester) async {
    final (_, session) = await start(tester, partner: null, signedIn: false);
    await tester.tap(find.text('Dealer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '9000000000');
    await tester.enterText(find.byType(TextField).last, 'right');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(session.signedIn, isTrue);
  });

  testWidgets('choosing the wrong kind of account is explained', (tester) async {
    final (_, session) = await start(tester, partner: 'dealer', signedIn: false);
    await tester.enterText(find.byType(TextField).first, '9000000000');
    await tester.enterText(find.byType(TextField).last, 'right');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in')); // Distributor is chosen
    await tester.pumpAndSettle();
    expect(find.textContaining('This is a dealer account. Choose Dealer'), findsOneWidget);
    expect(session.signedIn, isFalse);
  });

  testWidgets('a new password has 4 to 6 characters, as on the server', (tester) async {
    passwords.clear();
    final (_, session) = await start(tester);
    await tab(tester, 'Profile');
    await tester.scrollUntilVisible(find.text('Change password'), 200, scrollable: find.byType(Scrollable).hitTestable().first);
    await tester.tap(find.text('Change password'));
    await tester.pumpAndSettle();
    Future<void> save(String next) async {
      await tester.enterText(find.widgetWithText(TextField, 'Current password'), 'right');
      await tester.enterText(find.widgetWithText(TextField, 'New password (4 to 6 characters)'), next);
      await tester.enterText(find.widgetWithText(TextField, 'New password again'), next);
      await tester.tap(find.text('Save password'));
      await tester.pumpAndSettle();
    }

    for (final refused in ['123', '1234567']) {
      await save(refused);
      expect(find.text('The new password must be 4 to 6 characters.'), findsOneWidget);
    }
    expect(passwords, isEmpty);
    await save('4321');
    expect(passwords, ['4321']);
    expect(find.text('Save password'), findsNothing);
    expect(session.api.token, 't2'); // the old login ended on the server
  });

  testWidgets('the assign button follows the permission the server gives the login', (tester) async {
    Future<void> open(List<String> permissions) async {
      await tester.pumpWidget(const SizedBox());
      await start(tester, permissions: permissions);
      await tab(tester, 'Service');
      await tester.tap(find.text('C-0001'));
      await tester.pumpAndSettle();
    }

    await open(const []);
    expect(find.text('Field agent & visit'), findsOneWidget);
    expect(find.text('Change field agent'), findsNothing);
    await open(const ['complaints.view', 'complaints.assign']);
    expect(find.text('Change field agent'), findsOneWidget);
  });
}
