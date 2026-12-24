import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:vyapar_setu/data.dart';
import 'package:vyapar_setu/demo/demo_server.dart';
import 'package:vyapar_setu/main.dart';
import 'package:vyapar_setu/push.dart';

class FakePush implements PushService {
  FakePush({this.configured = true, this.newPhone = false});

  /// The app was built with a Firebase file.
  final bool configured;

  /// The phone has not asked about notifications yet.
  bool newPhone;
  int asked = 0;
  final fresh = StreamController<String>.broadcast();
  final arriving = StreamController<(String, String)>.broadcast();

  @override
  Future<bool> start() async => configured;
  @override
  Future<bool> notAskedYet() async => newPhone;
  @override
  Future<void> ask() async {
    asked++;
    newPhone = false;
  }

  @override
  Future<String?> token() async => 'address-1';
  @override
  Stream<String> get newTokens => fresh.stream;
  @override
  Stream<(String, String)> get messages => arriving.stream;
}

/// The demo server, remembering the phones it was told about.
class Server extends http.BaseClient {
  final _demo = demoClient();
  final phones = <Map>[];
  int bellCounts = 0;

  /// An older server does not know this app.
  bool old = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    http.StreamedResponse reply(Object body, int code) => http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(body))), code, headers: {'content-type': 'application/json'});
    final path = request.url.path.replaceFirst('/api', '');
    if (path == '/v1/notifications/devices') {
      phones.add(jsonDecode((request as http.Request).body) as Map);
      return old ? reply({'message': ['app must be one of the following values: employee, customer, web']}, 400) : reply({'data': {'registered': true}}, 200);
    }
    if (path == '/v1/auth/change-password') return reply({'data': {'token': 'after-password-change'}}, 200);
    if (path == '/v1/notifications' && request.url.queryParameters['unread'] == 'true') bellCounts++;
    return _demo.send(request);
  }
}

Future<(Session, Server)> open(WidgetTester tester, FakePush push, {bool old = false}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final server = Server()..old = old;
  final session = Session(Api(client: server, baseUrl: 'https://api.test/api'), vault: DemoVault(), numbers: DemoBook());
  await tester.pumpWidget(DistributorApp(session: session, push: push));
  await session.restore();
  await tester.pumpAndSettle();
  // Signed out: nothing is asked or sent.
  expect(find.text('Updates on this phone'), findsNothing);
  expect(server.phones, isEmpty);
  await session.signIn('9000000000', 'any');
  await tester.pumpAndSettle();
  return (session, server);
}

void main() {
  testWidgets('push: says why before the phone asks, then registers this phone for the signed-in person', (tester) async {
    final push = FakePush(newPhone: true);
    final (session, server) = await open(tester, push);
    expect(find.text('Updates on this phone'), findsOneWidget);
    expect(push.asked, 0);
    expect(server.phones, isEmpty);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(push.asked, 1);
    expect(server.phones, [{'token': 'address-1', 'platform': 'android', 'app': 'distributor'}]);

    // Firebase gave the phone a new address.
    push.fresh.add('address-2');
    await tester.pumpAndSettle();
    expect(server.phones.last['token'], 'address-2');

    // The server forgets the phone after a password change: it registers again, without asking again.
    await session.changePassword('1111', '2222');
    await tester.pumpAndSettle();
    expect(server.phones, hasLength(3));
    expect(push.asked, 1);
    expect(find.text('Updates on this phone'), findsNothing);

    // Signed out: a new address is nobody's.
    await session.signOut();
    await tester.pumpAndSettle();
    push.fresh.add('address-3');
    await tester.pumpAndSettle();
    expect(server.phones, hasLength(3));
  });

  testWidgets('push: a message while the app is open shows, counts the bell again and opens the updates', (tester) async {
    final push = FakePush();
    final (_, server) = await open(tester, push);
    expect(find.text('Updates on this phone'), findsNothing);
    final before = server.bellCounts;
    push.arriving.add(('Order dispatched', 'SH-0042 left the warehouse.'));
    await tester.pumpAndSettle();
    expect(find.text('Order dispatched\nSH-0042 left the warehouse.'), findsOneWidget);
    expect(server.bellCounts, before + 1);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Mark all read'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(server.bellCounts, before + 2);

    // It goes away by itself.
    push.arriving.add(('Order delivered', ''));
    await tester.pumpAndSettle();
    expect(find.text('Order delivered'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Order delivered'), findsNothing);
  });

  testWidgets('push: without a Firebase file nothing is asked or sent, and an older server is no problem', (tester) async {
    final none = FakePush(configured: false, newPhone: true);
    final (_, server) = await open(tester, none);
    expect(find.text('Updates on this phone'), findsNothing);
    expect(none.asked, 0);
    expect(server.phones, isEmpty);

    await tester.pumpWidget(const SizedBox());
    final (session, older) = await open(tester, FakePush(), old: true);
    expect(older.phones, hasLength(1));
    expect(session.signedIn, isTrue);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
