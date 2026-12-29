import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:movement_tracking/api/api_client.dart';
import 'package:movement_tracking/api/api_service.dart';
import 'package:movement_tracking/models/app_notification.dart';
import 'package:movement_tracking/models/lead.dart';
import 'package:movement_tracking/screens/field/field_notifications_screen.dart';
import 'package:movement_tracking/services/notification_service.dart';
import 'package:movement_tracking/services/voice_note_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _row(
  String id, {
  String event = 'lead_assigned',
  String title = 'New lead assigned',
  String body = 'Radhe Guest House · Mathura',
  Map<String, dynamic>? data,
  bool isRead = false,
}) => {
  'id': id,
  'event': event,
  'title': title,
  'body': body,
  'data': data ?? {'entity': 'lead', 'entityId': 'lead-1'},
  'isRead': isRead,
  'createdAt': DateTime.now()
      .toUtc()
      .subtract(const Duration(minutes: 5))
      .toIso8601String(),
};

AppNotification _n(
  String id, {
  bool isRead = false,
  String event = 'lead_assigned',
  String title = 'New lead assigned',
  Map<String, dynamic>? data,
}) => AppNotification.fromJson(
  _row(id, isRead: isRead, event: event, title: title, data: data),
);

class _FakeApi extends ApiService {
  _FakeApi() : super(ApiClient());

  List<AppNotification> all = [];
  Object? listError;
  Object? leadError;
  bool markFails = false;
  final List<bool> listCalls = []; // the unreadOnly flag of each list request
  final List<String> marked = [];
  final List<String> leadRequests = [];
  int markAllCalls = 0;

  @override
  Future<NotificationPage> fieldGetNotifications({
    int page = 1,
    int limit = 20,
    bool unreadOnly = false,
  }) async {
    listCalls.add(unreadOnly);
    if (listError != null) throw listError!;
    final source = unreadOnly ? all.where((n) => !n.isRead).toList() : all;
    final start = (page - 1) * limit;
    final items = start >= source.length
        ? <AppNotification>[]
        : source.sublist(start, (start + limit).clamp(0, source.length));
    return NotificationPage(
      items: items,
      total: source.length,
      unread: all.where((n) => !n.isRead).length,
      page: page,
    );
  }

  @override
  Future<void> fieldMarkNotificationRead(String id) async {
    if (markFails) throw ApiException('offline');
    marked.add(id);
    all = [for (final n in all) n.id == id ? n.copyWith(isRead: true) : n];
  }

  @override
  Future<void> fieldMarkAllNotificationsRead() async {
    markAllCalls++;
    all = [for (final n in all) n.copyWith(isRead: true)];
  }

  @override
  Future<Lead> fieldGetLead(String id) async {
    leadRequests.add(id);
    if (leadError != null) throw leadError!;
    return Lead.fromJson({
      '_id': id,
      'name': 'Radhe Guest House',
      'contact': {'ownerName': 'Shyam', 'phone': '9876500000'},
      'location': {'city': 'Mathura'},
      'status': 'pending',
      'capturedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }
}

Future<void> _pump(WidgetTester tester, _FakeApi api, {Widget? home}) async {
  await tester.pumpWidget(
    Provider<ApiService>.value(
      value: api,
      child: MaterialApp(home: home ?? const FieldNotificationsScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    VoiceNoteStore.instance.resetForTest();
    NotificationService.instance.setUnread(0);
    NotificationService.instance.shellTabRequest.value = null;
  });

  group('model', () {
    test('reads a history row from the server (camelCase, UTC -> local)', () {
      final n = AppNotification.fromJson(_row('n1'));
      expect(n.id, 'n1');
      expect(n.event, 'lead_assigned');
      expect(n.isRead, isFalse);
      expect(n.data['entityId'], 'lead-1');
      expect(n.createdAt!.isUtc, isFalse);
      expect(
        DateTime.now().difference(n.createdAt!).inMinutes,
        inInclusiveRange(4, 6),
      );
    });

    test('a row missing fields never crashes', () {
      final n = AppNotification.fromJson({'id': 'x'});
      expect(n.title, '');
      expect(n.isRead, isFalse);
      expect(n.createdAt, isNull);
      expect(n.target.destination, NotificationDestination.none);
    });

    test('lead events open that lead; a missing id is reported as null', () {
      for (final event in ['lead_assigned', 'lead_reassigned', 'lead_approved', 'lead_rejected', 'lead_reopened']) {
        final t = NotificationTarget.from(
          event: event,
          data: {'entity': 'lead', 'entityId': 'L9'},
        );
        expect(t.destination, NotificationDestination.lead);
        expect(t.leadId, 'L9');
      }
      final noId = NotificationTarget.from(event: 'lead_assigned', data: {'entity': 'lead', 'entityId': ''});
      expect(noId.destination, NotificationDestination.lead);
      expect(noId.leadId, isNull);
      expect(NotificationTarget.from(event: 'lead_assigned').leadId, isNull);
    });

    test('only destinations that exist are used', () {
      expect(NotificationTarget.from(event: 'attendance_reminder').destination, NotificationDestination.shift);
      for (final event in ['admin_announcement', 'leave_approved', 'leave_rejected', 'something_new']) {
        expect(NotificationTarget.from(event: event, data: {'entity': 'announcement', 'entityId': 'a1'}).destination, NotificationDestination.none);
      }
    });

    test('a page keeps the total and the unread count', () {
      final page = NotificationPage.fromEnvelope({
        'data': [_row('a'), _row('b', isRead: true)],
        'pagination': {'page': 2, 'limit': 20, 'total': 42},
        'unread': 7,
      });
      expect(page.items.map((n) => n.id), ['a', 'b']);
      expect(page.total, 42);
      expect(page.page, 2);
      expect(page.unread, 7);
    });
  });

  group('API', () {
    test('the list call asks the right URL and keeps the unread count that sits next to data', () async {
      Uri? seen;
      String? auth;
      final client = ApiClient(baseUrl: 'https://api.test/api', token: 'tok');
      final api = ApiService(client);
      final page = await http.runWithClient(
        () => api.fieldGetNotifications(page: 2, limit: 5, unreadOnly: true),
        () => MockClient((req) async {
          seen = req.url;
          auth = req.headers['Authorization'];
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [_row('a')],
              'pagination': {'page': 2, 'limit': 5, 'total': 6},
              'unread': 6,
            }),
            200,
          );
        }),
      );
      expect(seen!.path, '/api/lead-collection/agent/notifications');
      expect(seen!.queryParameters, {'page': '2', 'limit': '5', 'unread': 'true'});
      expect(auth, 'Bearer tok');
      expect(page.unread, 6);
      expect(page.total, 6);
    });

    test('marking read posts to the notification\'s own id', () async {
      final calls = <String>[];
      final api = ApiService(ApiClient(baseUrl: 'https://api.test/api', token: 't'));
      await http.runWithClient(() async {
        await api.fieldMarkNotificationRead('abc123');
        await api.fieldMarkAllNotificationsRead();
      }, () => MockClient((req) async {
        calls.add('${req.method} ${req.url.path}');
        return http.Response(jsonEncode({'success': true, 'data': {}}), 200);
      }));
      expect(calls, [
        'POST /api/lead-collection/agent/notifications/abc123/read',
        'POST /api/lead-collection/agent/notifications/read-all',
      ]);
    });
  });

  group('screen', () {
    testWidgets('lists the agent\'s notifications: title, message, time, unread marker', (tester) async {
      final api = _FakeApi()
        ..all = [
          _n('n1'),
          _n('n2', isRead: true, event: 'admin_announcement', data: {'entity': 'announcement', 'entityId': 'a1'}),
        ];
      await _pump(tester, api);
      expect(find.text('New lead assigned'), findsNWidgets(2));
      expect(find.text('Radhe Guest House · Mathura'), findsNWidgets(2));
      expect(find.textContaining('Today at'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('unread-dot')), findsOneWidget); // only n1
      expect(NotificationService.instance.unread.value, 1);
      expect(find.text('Unread (1)'), findsOneWidget);
    });

    testWidgets('shows the empty state', (tester) async {
      await _pump(tester, _FakeApi());
      expect(find.textContaining('No notifications yet'), findsOneWidget);
    });

    testWidgets('shows an error with a retry that works', (tester) async {
      final api = _FakeApi()..listError = ApiException('Cannot reach server.');
      await _pump(tester, api);
      expect(find.text('Cannot reach server.'), findsOneWidget);
      api
        ..listError = null
        ..all = [_n('n1')];
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('New lead assigned'), findsOneWidget);
    });

    testWidgets('pull to refresh reloads the list', (tester) async {
      final api = _FakeApi();
      await _pump(tester, api);
      api.all = [_n('n1')];
      await tester.fling(find.byType(Scrollable).first, const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(find.text('New lead assigned'), findsOneWidget);
    });

    testWidgets('the Unread tab asks the server for unread only; the Read tab shows read ones', (tester) async {
      final api = _FakeApi()
        ..all = [
          _n('n1', event: 'attendance_reminder', title: 'Attendance reminder', data: {}),
          _n('n2', isRead: true),
        ];
      await _pump(tester, api);
      await tester.tap(find.textContaining('Unread'));
      await tester.pumpAndSettle();
      expect(api.listCalls.last, isTrue);
      expect(find.text('Attendance reminder'), findsOneWidget);
      expect(find.text('New lead assigned'), findsNothing); // n2 is read
      await tester.tap(find.text('Read'));
      await tester.pumpAndSettle();
      expect(api.listCalls.last, isFalse);
      expect(find.text('New lead assigned'), findsOneWidget); // only the read one
      expect(find.text('Attendance reminder'), findsNothing);
      expect(find.byKey(const ValueKey('unread-dot')), findsNothing);
    });

    testWidgets('tapping a lead notification marks it read and opens exactly that lead', (tester) async {
      final api = _FakeApi()..all = [_n('n1', data: {'entity': 'lead', 'entityId': 'lead-77'})];
      await _pump(tester, api);
      await tester.tap(find.text('New lead assigned'));
      await tester.pumpAndSettle();
      expect(api.marked, ['n1']);
      expect(api.leadRequests, ['lead-77']);
      expect(find.text('Radhe Guest House'), findsWidgets);
      expect(find.text('Shyam'), findsOneWidget); // the existing details sheet
      Navigator.of(tester.element(find.text('Shyam'))).pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('unread-dot')), findsNothing);
    });

    testWidgets('a failed mark-read keeps it unread (no local-only read state)', (tester) async {
      final api = _FakeApi()
        ..markFails = true
        ..all = [_n('n1', event: 'admin_announcement', data: {})];
      await _pump(tester, api);
      await tester.tap(find.text('New lead assigned'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('unread-dot')), findsOneWidget);
    });

    testWidgets('a lead notification without a lead id opens nothing and says so', (tester) async {
      final api = _FakeApi()..all = [_n('n1', data: {'entity': 'lead'})];
      await _pump(tester, api);
      await tester.tap(find.text('New lead assigned'));
      await tester.pumpAndSettle();
      expect(api.leadRequests, isEmpty);
      expect(find.textContaining('does not say which lead'), findsOneWidget);
    });

    testWidgets('a lead that is gone says so instead of opening anything', (tester) async {
      final api = _FakeApi()
        ..leadError = ApiException('Lead not found', statusCode: 404)
        ..all = [_n('n1')];
      await _pump(tester, api);
      await tester.tap(find.text('New lead assigned'));
      await tester.pumpAndSettle();
      expect(find.text('This lead is no longer available.'), findsOneWidget);
      expect(find.text('Shyam'), findsNothing);
    });

    testWidgets('an attendance reminder asks the shell for the Shift tab', (tester) async {
      final api = _FakeApi()..all = [_n('n1', event: 'attendance_reminder', data: {'entity': 'attendance'})];
      await _pump(tester, api);
      await tester.tap(find.text('New lead assigned'));
      await tester.pumpAndSettle();
      expect(NotificationService.instance.shellTabRequest.value, 0);
      expect(api.leadRequests, isEmpty);
    });

    testWidgets('mark all as read goes through the server', (tester) async {
      final api = _FakeApi()..all = [_n('n1'), _n('n2')];
      await _pump(tester, api);
      await tester.tap(find.byTooltip('Mark all as read'));
      await tester.pumpAndSettle();
      expect(api.markAllCalls, 1);
      expect(find.byKey(const ValueKey('unread-dot')), findsNothing);
      expect(NotificationService.instance.unread.value, 0);
    });

    testWidgets('loads more pages as the list is scrolled', (tester) async {
      final api = _FakeApi()..all = [for (var i = 0; i < 45; i++) _n('n$i')];
      await _pump(tester, api);
      expect(api.listCalls.length, 1);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -6000));
      await tester.pumpAndSettle();
      expect(api.listCalls.length, greaterThan(1));
    });
  });

  group('push tap', () {
    testWidgets('marks the notification read by its id and opens the lead from the payload', (tester) async {
      final api = _FakeApi();
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(home: Builder(builder: (c) {
          ctx = c;
          return const Scaffold();
        })),
      );
      await openPushTap(ctx, api, {
        'notificationId': 'n5',
        'event': 'lead_reassigned',
        'entity': 'lead',
        'entityId': 'lead-5',
      });
      await tester.pumpAndSettle();
      expect(api.marked, ['n5']);
      expect(api.leadRequests, ['lead-5']);
      expect(find.text('Shyam'), findsOneWidget);
    });

    testWidgets('a payload with no lead id never opens a lead', (tester) async {
      final api = _FakeApi();
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: Builder(builder: (c) {
          ctx = c;
          return const SizedBox();
        }))),
      );
      await openPushTap(ctx, api, {'event': 'lead_assigned', 'entity': 'lead'});
      await tester.pumpAndSettle();
      expect(api.leadRequests, isEmpty);
      expect(find.textContaining('does not say which lead'), findsOneWidget);
    });
  });

  group('unread count', () {
    test('is read from the server after sign-in and cleared at sign-out', () async {
      final api = _FakeApi()..all = [_n('a'), _n('b'), _n('c', isRead: true)];
      await NotificationService.instance.attachUser(api);
      expect(NotificationService.instance.unread.value, 2);
      await NotificationService.instance.detachUser(callBackend: false);
      expect(NotificationService.instance.unread.value, 0);
    });

    test('never goes negative', () {
      NotificationService.instance.setUnread(-3);
      expect(NotificationService.instance.unread.value, 0);
    });

    test('a push that arrives bumps the history version so open screens reload', () async {
      final api = _FakeApi()..all = [_n('a')];
      await NotificationService.instance.attachUser(api);
      final before = NotificationService.instance.inboxVersion.value;
      NotificationService.instance.notifyInboxChanged();
      expect(NotificationService.instance.inboxVersion.value, before + 1);
      await NotificationService.instance.detachUser(callBackend: false);
    });
  });
}
