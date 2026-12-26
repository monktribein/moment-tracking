import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';

final _things = [for (var i = 1; i <= 60; i++) {'id': 't$i', 'name': 'Thing $i', 'status': i.isEven ? 'open' : 'closed'}];

DeskKind _kind({bool paged = true}) => DeskKind(
      title: 'Things',
      path: '/v1/things',
      icon: Icons.category_outlined,
      name: (r) => '${r['name']}',
      paged: paged,
      searchHint: 'Search things',
      filters: const [DeskFilter('status', [DeskChoice('open'), DeskChoice('closed')])],
      sections: (r) => const [],
      detail: (api, r) async => Json.from(await api.get('/v1/things/${r['id']}') as Map),
      actions: [DeskAction('Close', Icons.done, (c) => c.post('/v1/things/${c.id}/close', {}), confirm: 'Close it?')],
    );

FakeServer _server() => FakeServer((r) {
      if (r.path == '/v1/things') {
        final q = r.queryParameters;
        return pageOf([for (final t in _things) if (q['status'] == null || t['status'] == q['status']) if ('${t['name']}'.toLowerCase().contains('${q['search'] ?? ''}'.toLowerCase())) t], r);
      }
      return {'success': true, 'data': {'id': r.path.split('/')[3]}};
    });

void main() {
  testWidgets('targets: another month is loaded and shown', (tester) async {
    final server = FakeServer((r) => {'success': true, 'data': {'rows': [{'employeeId': 'e1', 'employeeName': 'Asha ${r.queryParameters['month']}', 'role': 'field_sales'}]}});
    await showScreen(tester, server, const TargetsScreen());
    final now = '${server.calls.single.queryParameters['month']}';
    expect(find.text('Asha $now'), findsOneWidget);

    await tester.tap(find.byTooltip('Previous month'));
    await settle(tester);
    final before = '${server.calls.last.queryParameters['month']}';
    expect(before, isNot(now));
    expect(find.text('Asha $before'), findsOneWidget);
    expect(find.text('Asha $now'), findsNothing);
  });

  testWidgets('the lists under a record are asked for once, and again when it is pulled down', (tester) async {
    final server = FakeServer((r) => switch (r.path) {
          '/v1/complaints' => pageOf([{'id': 'k1', 'complaintNo': 'C-1', 'status': 'open', 'category': 'battery'}], r),
          _ => pageOf(const [], r),
        });
    await showScreen(tester, server, DeskRecordScreen(kind: customersKind, row: const {'id': 'c1', 'name': 'Asha'}));
    await tester.scrollUntilVisible(find.text('C-1'), 200);
    await settle(tester);
    expect(find.text('C-1'), findsOneWidget);
    expect(server.to('/v1/complaints'), hasLength(1));
    expect(server.to('/v1/customer-products'), hasLength(1));

    await tester.fling(find.byType(ListView), const Offset(0, 500), 1000);
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(server.to('/v1/complaints'), hasLength(2));
  });

  testWidgets('a list is searched once the typing stops, and a filter starts it anew', (tester) async {
    final server = _server();
    await showScreen(tester, server, DeskListScreen(_kind()), size: const Size(390, 700));
    expect(server.calls, hasLength(1));
    for (final text in ['t', 'th', 'thing 5', 'thing 59']) {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(server.calls, hasLength(1));
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    expect(server.calls, hasLength(2));
    expect(server.calls.last.queryParameters['search'], 'thing 59');
    expect(find.text('1 in all'), findsOneWidget);

    await tester.tap(find.text('Open'));
    await settle(tester);
    expect(server.calls.last.queryParameters, containsPair('status', 'open'));
    expect(find.text('Nothing matches "thing 59"'), findsOneWidget);
  });

  testWidgets('a list that comes whole is searched on the phone', (tester) async {
    final server = _server();
    await showScreen(tester, server, DeskListScreen(_kind(paged: false)), size: const Size(390, 700));
    server.calls.clear();
    await tester.enterText(find.byType(TextField), 'thing 7');
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester);
    expect(find.text('Thing 7'), findsOneWidget);
    expect(find.text('1 in all'), findsOneWidget);
    expect(server.calls, isEmpty);
  });

  testWidgets('coming back from a record keeps the place in the list', (tester) async {
    final server = _server();
    await showScreen(tester, server, DeskListScreen(_kind()), size: const Size(390, 700));
    await tester.scrollUntilVisible(find.text('Thing 40'), 300, scrollable: find.byType(Scrollable).last, maxScrolls: 100);
    await settle(tester);
    final at = tester.getTopLeft(find.text('Thing 40'));
    await tester.tap(find.text('Thing 40'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    expect(find.byType(DeskRecordScreen), findsOneWidget);
    server.calls.clear();
    await tester.pageBack();
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    expect({for (final c in server.calls) c.queryParameters['page']}, containsAll([1, 2]));
    expect(tester.getTopLeft(find.text('Thing 40')), at);
  });

  testWidgets('an action whose answer was lost is not done twice when it is pressed again', (tester) async {
    final server = _server();
    final answer = server.answer;
    var lost = true;
    server.answer = (r) => lost && r.path.endsWith('/close') ? throw DioException(requestOptions: r, type: DioExceptionType.connectionError, error: const SocketException('gone')) : answer(r);
    await showScreen(tester, server, DeskRecordScreen(kind: _kind(), row: _things.first), signedInWith: 'token');
    Future<void> close() async {
      await tester.tap(find.text('Close').first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester);
    }

    await close();
    expect(find.textContaining('Your entry is kept'), findsOneWidget);
    lost = false;
    await close();
    expect(find.text('Close: done'), findsOneWidget);
    final keys = [for (final c in server.to('/v1/things/t1/close')) c.headers['Idempotency-Key']];
    expect(keys, hasLength(2));
    expect(keys.first, isNotNull);
    expect(keys.toSet(), hasLength(1));
  });

  testWidgets('a record is chosen from a sheet that opens at once and searches when the typing stops', (tester) async {
    final server = _server(), answer = server.answer, gate = Completer<void>();
    server.answer = (r) => gate.future.then((_) => answer(r));
    Json? chosen;
    await showScreen(
      tester,
      server,
      Builder(builder: (context) => TextButton(onPressed: () async => chosen = await pickDeskRecord(context, DeskPick('/v1/things', label: (r) => '${r['name']}'), 'Thing'), child: const Text('open'))),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Choose thing'), findsOneWidget);
    expect(find.byType(SkeletonList), findsOneWidget);
    gate.complete();
    await settle(tester);
    expect(find.text('Thing 1'), findsOneWidget);
    server.calls.clear();
    await tester.enterText(find.byType(TextField), 'thi');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField), 'thing 33');
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    expect(server.calls.single.queryParameters['search'], 'thing 33');
    await tester.tap(find.text('Thing 33'));
    await settle(tester);
    expect(chosen?['id'], 't33');
  });

  testWidgets('several records are ticked, also far down and with a search between them', (tester) async {
    final server = _server();
    Map<String, String>? chosen;
    final source = DeskPick('/v1/things', label: (r) => '${r['name']}');
    await showScreen(
      tester,
      server,
      Builder(builder: (context) => TextButton(onPressed: () async => chosen = await pickDeskRecords(context, source, 'Things', chosen: const {'t40': 'Thing 40'}), child: const Text('open'))),
    );
    Finder row(String name) => find.widgetWithText(CheckboxListTile, name);
    await tester.tap(find.text('open'));
    await settle(tester);
    final before = tester.getTopLeft(row('Thing 1'));
    await tester.tap(find.byTooltip('Delete'));
    await tester.pump();
    await tester.tap(row('Thing 1'));
    await tester.pump();
    expect(find.text('Done (1)'), findsOneWidget);
    expect(tester.getTopLeft(row('Thing 1')), before, reason: 'nothing moves under the finger');

    await tester.scrollUntilVisible(row('Thing 60'), 300, scrollable: find.byType(Scrollable).last);
    await tester.tap(row('Thing 60'));
    await tester.enterText(find.byType(TextField), 'thing 33');
    await tester.pump(const Duration(milliseconds: 450));
    await settle(tester);
    await tester.tap(row('Thing 33'));
    await tester.pump();
    await tester.tap(find.text('Done (3)'));
    await settle(tester);
    expect(chosen, {'t1': 'Thing 1', 't60': 'Thing 60', 't33': 'Thing 33'});

    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tapAt(const Offset(400, 20));
    await settle(tester);
    expect(chosen, isNull, reason: 'closed without Done');
  });

  testWidgets('a list that comes whole is searched on the phone, without the records that may not be chosen', (tester) async {
    final server = FakeServer((r) => {'success': true, 'data': [{'id': 'a', 'name': 'Asha'}, {'id': 'b', 'name': 'Bina'}, {'id': 'c', 'name': 'Meera', 'role': 'asha'}]});
    await showScreen(
      tester,
      server,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => pickDeskRecord(context, DeskPick('/v1/people', paged: false, label: (r) => '${r['name']}', subtitle: (r) => '${r['role'] ?? ''}'), 'Manager', except: const {'b'}),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    expect([for (final n in ['Asha', 'Bina', 'Meera']) find.text(n).evaluate().length], [1, 0, 1]);
    await tester.enterText(find.byType(TextField), 'ash');
    await tester.pump(const Duration(milliseconds: 250));
    expect([for (final n in ['Asha', 'Bina', 'Meera']) find.text(n).evaluate().length], [1, 0, 1]);
    await tester.enterText(find.byType(TextField), 'bin');
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Nothing matches "bin"'), findsOneWidget);
    expect(server.calls.single.queryParameters, isEmpty);
  });

  group('notifications', () {
    FakeServer inbox({bool refuse = false, Completer<void>? wait}) {
      final notes = [for (var i = 1; i <= 30; i++) {'id': 'n$i', 'title': 'Note $i', 'body': '', 'isRead': i > 2, 'createdAt': '2026-12-20T05:00:00.000Z'}];
      return FakeServer((r) async {
        if (r.method == 'GET') return pageOf(notes, r, {'unread': notes.where((n) => n['isRead'] != true).length});
        await wait?.future;
        if (refuse) return answerWith({'success': false, 'message': 'Not now'}, 400);
        for (final n in notes) {
          if (r.path.endsWith('read-all') || r.path.contains('/${n['id']}/')) n['isRead'] = true;
        }
        return {'success': true, 'data': {}};
      });
    }

    Color? icon(WidgetTester tester, String title) => tester.widget<Icon>(find.descendant(of: find.widgetWithText(EcoCard, title), matching: find.byIcon(Icons.notifications))).color;

    testWidgets('one is read at the moment it is opened', (tester) async {
      final wait = Completer<void>(), server = inbox(wait: wait);
      await showScreen(tester, server, const NotificationsScreen());
      expect(icon(tester, 'Note 1'), EcoColors.orange);
      await tester.tap(find.text('Note 1'));
      await tester.pump();
      expect(icon(tester, 'Note 1'), EcoColors.muted);
      expect(icon(tester, 'Note 2'), EcoColors.orange);
      wait.complete();
      await settle(tester);
      expect(server.to('/v1/notifications/n1/read'), hasLength(1));
      expect(server.to('/v1/notifications'), hasLength(1));
    });

    testWidgets('a refused "Read all" is taken back, and it is offered only while something is unread', (tester) async {
      final server = inbox(refuse: true);
      await showScreen(tester, server, const NotificationsScreen());
      await tester.tap(find.text('Read all'));
      await settle(tester);
      expect(find.text('Not now'), findsOneWidget);
      expect(icon(tester, 'Note 1'), EcoColors.orange);
      expect(find.text('Read all'), findsOneWidget);

      server.answer = inbox().answer;
      await tester.tap(find.text('Read all'));
      await settle(tester);
      expect(icon(tester, 'Note 1'), EcoColors.muted);
      expect(find.text('Read all'), findsNothing);
    });
  });
}
