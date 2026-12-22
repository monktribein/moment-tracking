import 'package:eco_core/eco_core.dart';
import 'package:eco_employee/screens/leave_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> leave(String id, String status, {String type = 'casual', String from = '2026-12-10', String to = '2026-12-10', String? created, String? note}) =>
    {'id': id, 'leaveType': type, 'fromDate': from, 'toDate': to, 'status': status, 'createdAt': created ?? '2026-12-04T05:00:00.000Z', 'decisionNote': note};

Map<String, dynamic> note(String id, String event, {String title = 'Leave approved', String body = 'casual 2026-12-10', bool read = false, String? created}) =>
    {'id': id, 'event': event, 'title': title, 'body': body, 'isRead': read, 'createdAt': created ?? '2026-12-04T06:00:00.000Z', 'data': {'entity': 'leave', 'entityId': 'l1'}};

/// A fake server: no network. Records every POST so a test can see what was called.
class FakeApi extends ApiClient {
  FakeApi({this.leaves = const [], this.notes = const [], this.notesFail = false}) : super(TokenStore());

  List<Map<String, dynamic>> leaves;
  List<Map<String, dynamic>> notes;
  bool notesFail;
  final posts = <String>[];
  final pages = <String>[];

  @override
  Future<Paged> page(String path, {Map<String, dynamic>? query}) async {
    pages.add(path);
    if (path == '/v1/notifications') {
      if (notesFail) throw ApiException('offline');
      return Paged(items: notes, page: 1, limit: 50, total: notes.length);
    }
    if (path == '/v1/leaves') return Paged(items: leaves, page: 1, limit: 50, total: leaves.length);
    return Paged(items: const [], page: 1, limit: 50, total: 0);
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => <dynamic>[];

  @override
  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, String>? headers, bool auth = true}) async {
    posts.add(path);
    final m = RegExp(r'^/v1/notifications/(.+)/read$').firstMatch(path);
    if (m != null) notes = [for (final n in notes) n['id'] == m.group(1) ? {...n, 'isRead': true} : n];
    return {};
  }
}

Future<void> pumpLeave(WidgetTester tester, FakeApi api) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(api)],
    child: const MaterialApp(home: LeaveScreen()),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('leaveUpdates', () {
    test('a pending application shows as "Leave application submitted" with type, dates and Pending', () {
      final u = leaveUpdates([leave('l1', 'pending', type: 'sick', from: '2026-12-10', to: '2026-12-12')], []);
      expect(u, hasLength(1));
      expect(u.single.title, 'Leave application submitted');
      expect(u.single.message, 'Sick leave · 10 Dec 2026 – 12 Dec 2026');
      expect(u.single.status, 'pending');
      expect(u.single.notificationId, isNull);
      expect(u.single.unread, isFalse);
    });

    test('a one-day leave shows a single date', () {
      expect(leaveUpdates([leave('l1', 'pending')], []).single.message, 'Casual leave · 10 Dec 2026');
    });

    test('approved and rejected applications are not shown as "submitted"', () {
      expect(leaveUpdates([leave('a', 'approved'), leave('b', 'rejected'), leave('c', 'cancelled')], []), isEmpty);
    });

    test('only leave notifications are used; other notifications are ignored', () {
      final u = leaveUpdates([], [
        note('n1', 'leave_approved'),
        note('n2', 'leave_rejected', title: 'Leave rejected'),
        note('n3', 'job_assigned', title: 'New job'),
        note('n4', 'admin_announcement', title: 'Holiday'),
        note('n5', 'attendance_reminder', title: 'Reminder'),
      ]);
      expect(u.map((e) => e.title), unorderedEquals(['Leave approved', 'Leave rejected']));
      expect(u.firstWhere((e) => e.notificationId == 'n1').status, 'approved');
      expect(u.firstWhere((e) => e.notificationId == 'n2').status, 'rejected');
    });

    test('carries the notification\'s message, time and read state', () {
      final u = leaveUpdates([], [note('n1', 'leave_approved', body: 'casual 2026-12-10 · Note: enjoy', read: true)]).single;
      expect(u.message, 'casual 2026-12-10 · Note: enjoy');
      expect(u.time, '2026-12-04T06:00:00.000Z');
      expect(u.unread, isFalse);
      expect(leaveUpdates([], [note('n2', 'leave_approved')]).single.unread, isTrue);
    });

    test('newest first, across applications and notifications', () {
      final u = leaveUpdates(
        [leave('l1', 'pending', created: '2026-12-04T09:00:00.000Z'), leave('l2', 'pending', created: '2026-12-01T09:00:00.000Z')],
        [note('n1', 'leave_approved', created: '2026-12-03T09:00:00.000Z')],
      );
      expect(u.map((e) => e.status), ['pending', 'approved', 'pending']);
      expect(u.first.time, '2026-12-04T09:00:00.000Z');
    });

    test('an entry without a readable time goes last, and the list is capped', () {
      final u = leaveUpdates([for (var i = 0; i < 12; i++) leave('l$i', 'pending', created: '2026-12-${(i + 1).toString().padLeft(2, '0')}T09:00:00.000Z')], [note('n1', 'leave_approved', created: 'garbage')]);
      expect(u, hasLength(10));
      expect(u.last.time, isNot('garbage'));
      final few = leaveUpdates([leave('l1', 'pending', created: '2026-12-04T09:00:00.000Z')], [note('n1', 'leave_approved', created: 'garbage')]);
      expect(few.last.notificationId, 'n1');
    });
  });

  group('Leave screen', () {
    testWidgets('shows Leave Updates: the submitted application and the approved/rejected notices', (tester) async {
      final api = FakeApi(
        leaves: [leave('l1', 'pending', type: 'sick'), leave('l2', 'approved')],
        notes: [note('n1', 'leave_approved', body: 'casual 2026-12-01'), note('n2', 'leave_rejected', title: 'Leave rejected', body: 'earned 2026-11-20 · Note: busy')],
      );
      await pumpLeave(tester, api);
      expect(find.text('Leave Updates'), findsOneWidget);
      expect(find.text('Leave application submitted'), findsOneWidget);
      expect(find.text('Sick leave · 10 Dec 2026'), findsOneWidget);
      expect(find.text('Leave approved'), findsOneWidget);
      expect(find.text('casual 2026-12-01'), findsOneWidget);
      expect(find.text('Leave rejected'), findsOneWidget);
      expect(find.text('earned 2026-11-20 · Note: busy'), findsOneWidget);
      expect(find.textContaining('Dec 2026,'), findsWidgets); // date and time of each update
    });

    testWidgets('other notifications are not shown in the Leave section', (tester) async {
      final api = FakeApi(leaves: [leave('l1', 'approved')], notes: [note('n1', 'job_assigned', title: 'New job: complaint C-1'), note('n2', 'admin_announcement', title: 'Office closed')]);
      await pumpLeave(tester, api);
      expect(find.text('Leave Updates'), findsNothing);
      expect(find.text('New job: complaint C-1'), findsNothing);
      expect(find.text('Office closed'), findsNothing);
    });

    testWidgets('keeps the existing screen: leave history, holidays area, Apply button', (tester) async {
      final api = FakeApi(leaves: [leave('l2', 'approved', note: 'Enjoy the break')]);
      await pumpLeave(tester, api);
      expect(find.text('My leave'), findsOneWidget); // app bar
      expect(find.text('Casual leave'), findsOneWidget);
      expect(find.text('Enjoy the break'), findsOneWidget);
      expect(find.text('Apply for leave'), findsOneWidget);
      expect(find.text('Leave Updates'), findsNothing); // nothing to show
    });

    testWidgets('the empty state still shows when no leave was ever applied', (tester) async {
      await pumpLeave(tester, FakeApi());
      expect(find.text('No leave applied yet'), findsOneWidget);
      expect(find.text('Leave Updates'), findsNothing);
    });

    testWidgets('an unread leave notice is highlighted and tapping it marks it read with the existing API', (tester) async {
      final api = FakeApi(notes: [note('n9', 'leave_approved'), note('n8', 'leave_rejected', title: 'Leave rejected', read: true)]);
      await pumpLeave(tester, api);
      expect(find.byKey(const ValueKey('leave-update-unread')), findsOneWidget);
      await tester.tap(find.text('Leave approved'));
      await tester.pumpAndSettle();
      expect(api.posts, ['/v1/notifications/n9/read']);
      expect(find.byKey(const ValueKey('leave-update-unread')), findsNothing);
      // The read one is not tappable: no extra call.
      await tester.tap(find.text('Leave rejected'));
      await tester.pumpAndSettle();
      expect(api.posts, ['/v1/notifications/n9/read']);
    });

    testWidgets('tapping a submitted application calls nothing (it is not a notification)', (tester) async {
      final api = FakeApi(leaves: [leave('l1', 'pending')]);
      await pumpLeave(tester, api);
      await tester.tap(find.text('Leave application submitted'));
      await tester.pumpAndSettle();
      expect(api.posts, isEmpty);
    });

    testWidgets('if notifications cannot be loaded the Leave screen still works', (tester) async {
      final api = FakeApi(leaves: [leave('l1', 'pending')], notesFail: true);
      await pumpLeave(tester, api);
      expect(find.text('Leave application submitted'), findsOneWidget); // from /v1/leaves
      expect(find.text('Apply for leave'), findsOneWidget);
      expect(find.byType(ErrorView), findsNothing);
    });

    testWidgets('the notifications are read from the same endpoint the Notifications screen uses', (tester) async {
      final api = FakeApi();
      await pumpLeave(tester, api);
      expect(api.pages, containsAll(['/v1/leaves', '/v1/notifications']));
    });
  });
}
