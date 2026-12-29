import 'dart:async';

import 'package:admin_app/core/push.dart';
import 'package:admin_app/core/session.dart';
import 'package:admin_app/main.dart';
import 'package:admin_app/screens/notifications.dart';
import 'package:admin_app/ui/resource.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_test.dart' show FakeServer, MemoryVault;

class FakePush implements PushService {
  FakePush({this.configured = true, this.newPhone = false, this.first});

  /// The app was built with a Firebase file.
  final bool configured;

  /// The phone has not asked about notifications yet.
  bool newPhone;
  final PushNote? first;
  int asked = 0, forgotten = 0;
  final fresh = StreamController<String>.broadcast();
  final arriving = StreamController<PushNote>.broadcast();
  final taps = StreamController<PushNote>.broadcast();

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
  Future<void> forget() async => forgotten++;
  @override
  Stream<String> get newTokens => fresh.stream;
  @override
  Stream<PushNote> get arrived => arriving.stream;
  @override
  Future<PushNote?> startedBy() async => first;
  @override
  Stream<PushNote> get tapped => taps.stream;
}

const _register = 'POST /v1/notifications/devices';
const _complaint = PushNote('New complaint: C-0001', 'Battery not charging', {'notificationId': 'n1', 'event': 'admin_alert', 'entity': 'complaint', 'entityId': 'a1'});

Future<(FakeServer, Session)> _open(WidgetTester tester, FakePush push, {String role = 'super_admin'}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final server = FakeServer(role: role);
  final session = Session(server.api(), vault: MemoryVault()..token = 't1');
  await tester.pumpWidget(AdminApp(session: session, push: push));
  await session.restore();
  await tester.pumpAndSettle();
  return (server, session);
}

void main() {
  int registered(FakeServer s) => s.calls.where((c) => c == _register).length;

  testWidgets('says why before the phone asks, then registers this phone', (tester) async {
    final push = FakePush(newPhone: true);
    final (server, session) = await _open(tester, push);
    expect(find.text('Updates on this phone'), findsOneWidget);
    expect(push.asked, 0);
    expect(registered(server), 0);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(push.asked, 1);
    expect(server.bodies[_register], {'token': 'address-1', 'platform': 'android', 'app': 'admin'});

    // Another company of the same admin: the phone is registered there, without asking again.
    await session.switchCompany('c2');
    await tester.pumpAndSettle();
    expect(registered(server), 2);
    expect(push.asked, 1);

    // Signed out: the phone gives its address up, and a new one is nobody's.
    await session.signOut();
    await tester.pumpAndSettle();
    expect(push.forgotten, 1);
    push.fresh.add('address-2');
    await tester.pumpAndSettle();
    expect(registered(server), 2);
  });

  testWidgets('a message while the app is open shows, and Open leads to its complaint', (tester) async {
    final push = FakePush();
    final (server, _) = await _open(tester, push);
    final counted = server.calls.where((c) => c == 'GET /v1/notifications').length;
    push.arriving.add(_complaint);
    await tester.pumpAndSettle();
    expect(find.textContaining('New complaint: C-0001'), findsOneWidget);
    expect(server.calls.where((c) => c == 'GET /v1/notifications').length, greaterThan(counted));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(RecordScreen), findsOneWidget);
    expect(server.calls, containsAll(['GET /v1/complaints/a1', 'POST /v1/notifications/n1/read']));
  });

  testWidgets('a tapped message starts the app on its complaint', (tester) async {
    await _open(tester, FakePush(first: _complaint));
    expect(find.byType(RecordScreen), findsOneWidget);
  });

  testWidgets('a tapped message without a screen of its own opens the list', (tester) async {
    final push = FakePush();
    await _open(tester, push);
    push.taps.add(const PushNote('Leave', 'Asked for leave', {'notificationId': 'n2', 'event': 'leave_requested', 'entity': 'leave', 'entityId': 'l1'}));
    await tester.pumpAndSettle();
    expect(find.byType(NotificationsScreen), findsOneWidget);
  });

  testWidgets('no Firebase file, or the platform owner: the app works and nothing is registered', (tester) async {
    final (server, _) = await _open(tester, FakePush(configured: false));
    expect(registered(server), 0);
    final (owner, _) = await _open(tester, FakePush(), role: 'platform_owner');
    expect(registered(owner), 0);
    expect(tester.takeException(), isNull);
  });
}
