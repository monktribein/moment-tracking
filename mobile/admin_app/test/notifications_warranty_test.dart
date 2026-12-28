import 'dart:async';
import 'dart:convert';

import 'package:admin_app/core/api.dart';
import 'package:admin_app/core/session.dart';
import 'package:admin_app/screens/business.dart';
import 'package:admin_app/screens/notifications.dart';
import 'package:admin_app/ui/form.dart';
import 'package:admin_app/ui/resource.dart';
import 'package:admin_app/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'app_test.dart' show MemoryVault;

http.Response _json(Object? body, [int code = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), code);

Future<List<http.Request>> _open(WidgetTester tester, Widget screen, FutureOr<http.Response> Function(http.Request req) answer) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final seen = <http.Request>[];
  final api = Api(
    baseUrl: 'https://api.test/api',
    client: MockClient((req) async {
      seen.add(req);
      return answer(req);
    }),
  )..token = 't1';
  final session = Session(api, vault: MemoryVault())
    ..profile = {'id': 'adm1', 'name': 'Priya Verma', 'role': 'super_admin', 'company': {'id': 'c1', 'name': 'Eco Sor', 'industry': 'marketing', 'modules': ['orders', 'service', 'field_tracking']}};
  await tester.pumpWidget(AppScope(session: session, child: MaterialApp(home: Scaffold(body: screen))));
  await tester.pumpAndSettle();
  return seen;
}

void main() {
  Map<String, dynamic> note(String id, {bool read = false, String entity = 'complaint'}) =>
      {'id': id, 'event': 'admin_alert', 'title': 'Note $id', 'body': 'Something happened', 'data': {'entity': entity, 'entityId': 'x1'}, 'isRead': read, 'createdAt': '2026-12-22T08:00:00.000Z'};

  http.Response notes(List<Map<String, dynamic>> rows, {int unread = 0}) => _json({'data': rows, 'meta': {'total': rows.length}, 'unread': unread});

  testWidgets('the bell shows the unread count and asks again when the list is closed', (tester) async {
    var unread = 3;
    await _open(tester, const NotificationBell(), (req) {
      if (req.url.path.endsWith('/read-all')) unread = 0;
      return notes([note('1')], unread: unread);
    });
    expect(find.text('3'), findsOneWidget);
    await tester.tap(find.byType(NotificationBell));
    await tester.pumpAndSettle();
    expect(find.text('Note 1'), findsOneWidget);
    await tester.tap(find.text('Mark all read'));
    await tester.pumpAndSettle();
    expect(find.text('Mark all read'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
  });

  testWidgets('the bell asks again every minute', (tester) async {
    final seen = await _open(tester, const NotificationBell(), (_) => notes(const [], unread: 1));
    expect(seen, hasLength(1));
    await tester.pump(const Duration(seconds: 61));
    expect(seen, hasLength(2));
  });

  testWidgets('tapping a notification marks it read and opens its complaint', (tester) async {
    final seen = await _open(tester, const NotificationsScreen(), (req) {
      if (req.url.path.endsWith('/complaints/x1')) return _json({'data': {'id': 'x1', 'complaintNo': 'C-0007', 'status': 'open', 'warrantyStatus': 'eligible', 'warrantyState': 'expired', 'warrantyDaysLeft': 0, 'warrantyEndDate': '2026-10-03'}});
      return notes([note('1'), note('2', read: true)]);
    });
    await tester.tap(find.text('Note 1'));
    await tester.pumpAndSettle();
    expect(seen.map((r) => '${r.method} ${r.url.path}'), contains('POST /api/v1/notifications/1/read'));
    expect(find.byType(RecordScreen), findsOneWidget);
    expect(find.text('C-0007'), findsWidgets);
    expect(find.text('Out of warranty · Ended on 03 Oct 2026'), findsOneWidget);
    expect(find.text('Eligible'), findsNothing);
  });

  testWidgets('a notification the server did not take as read is new again', (tester) async {
    await _open(tester, const NotificationsScreen(), (req) => req.method == 'POST' ? _json({'message': 'No'}, 400) : notes([note('1', entity: 'other')]));
    await tester.tap(find.text('Note 1'));
    await tester.pumpAndSettle();
    expect(find.text('Mark all read'), findsOneWidget);
  });

  testWidgets('warranty: bills to check has its own list, an expired product says so', (tester) async {
    final seen = await _open(tester, ResourceScreen(warrantyResource()), (_) => _json({'data': [
          {'id': 'p1', 'category': 'inverter', 'model': 'X1', 'warrantyStatus': 'eligible', 'warrantyState': 'expired', 'warrantyDaysLeft': 0, 'warrantyEndDate': '2026-10-03'},
          {'id': 'p2', 'category': 'battery', 'model': 'B1', 'warrantyStatus': 'eligible', 'warrantyState': 'active', 'warrantyDaysLeft': 12, 'warrantyEndDate': '2027-01-09'},
        ], 'meta': {'total': 2}}));
    expect(seen.last.url.queryParameters, containsPair('warrantyState', 'pending'));
    expect(find.text('Ended on 03 Oct 2026'), findsOneWidget);
    expect(find.text('12 days left · until 09 Jan 2027'), findsOneWidget);
    await tester.tap(find.text('Bills to check'));
    await tester.pumpAndSettle();
    expect(seen.last.url.queryParameters, containsPair('warrantyReason', 'bill_review'));
    expect(seen.last.url.queryParameters.keys, isNot(contains('warrantyState')));
    expect(seen.last.url.queryParameters.keys, isNot(contains('list')));
  });

  test('a review sends an end date only for a covered product', () async {
    final bodies = <Object?>[];
    final api = Api(client: MockClient((r) async {
      bodies.add(jsonDecode(r.body));
      return _json({'data': {}});
    }));
    final review = warrantyResource().actions.single;
    await review.run(api, {'id': 'p1'}, {'status': 'not_eligible', 'warrantyEndDate': '2027-01-01'});
    await review.run(api, {'id': 'p1'}, {'status': 'eligible', 'warrantyEndDate': '2027-01-01', 'purchaseDate': '2026-01-01'});
    expect(bodies, [
      {'status': 'not_eligible'},
      {'status': 'eligible', 'warrantyEndDate': '2027-01-01', 'purchaseDate': '2026-01-01'},
    ]);
  });

  testWidgets('product: warranty months can be set, and taken away by emptying the field', (tester) async {
    final edit = productsResource().actions.firstWhere((a) => a.label == 'Edit');
    const row = {'id': 'p1', 'name': 'Inverter', 'category': 'inverter', 'model': 'X1', 'sku': 'S1', 'warrantyMonths': 24};
    late BuildContext at;
    final seen = await _open(tester, Builder(builder: (c) {
      at = c;
      return FormScreen(title: 'Edit', fields: edit.fields!, row: row, submit: (v) => edit.run(c.api, row, v));
    }), (_) => _json({'data': {}}));
    expect(at.mounted, isTrue);
    await tester.enterText(find.widgetWithText(TextField, '24'), '36');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(jsonDecode(seen.last.body), containsPair('warrantyMonths', 36));
    await edit.run(at.mounted ? at.api : Api(), row, {'name': 'Inverter'});
    expect(jsonDecode(seen.last.body), {'name': 'Inverter', 'warrantyMonths': null});
  });
}
