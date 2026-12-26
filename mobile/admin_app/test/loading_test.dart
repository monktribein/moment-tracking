import 'dart:async';
import 'dart:convert';

import 'package:admin_app/core/api.dart';
import 'package:admin_app/core/session.dart';
import 'package:admin_app/main.dart';
import 'package:admin_app/screens/approvals.dart';
import 'package:admin_app/screens/field.dart';
import 'package:admin_app/ui/resource.dart';
import 'package:admin_app/ui/widgets.dart';
import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'app_test.dart' show MemoryVault;

http.Response _json(Object? body, [int code = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), code);
http.Response _list(List<Object> rows) => _json({'data': rows, 'meta': {'total': rows.length}});

Api _api(FutureOr<http.Response> Function(http.Request req) answer, {String? token = 't1'}) =>
    Api(baseUrl: 'https://api.test/api', client: MockClient((req) async => answer(req)))..token = token;

String? _key(http.Request r) => r.headers['Idempotency-Key'];

const _shops = Resource(title: 'Shops', path: '/shops', icon: Icons.store, name: _name);
String _name(Json row) => '${row['name']}';

/// Opens [screen] for a company admin whose server is [answer].
Future<void> _open(WidgetTester tester, Widget screen, FutureOr<http.Response> Function(http.Request req) answer) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final session = Session(_api(answer), vault: MemoryVault())
    ..profile = {'id': 'adm1', 'name': 'Priya Verma', 'role': 'super_admin', 'company': {'id': 'c1', 'name': 'Eco Sor', 'industry': 'marketing', 'modules': ['orders', 'field_tracking']}};
  await tester.pumpWidget(AppScope(session: session, child: MaterialApp(home: screen)));
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  group('saves', () {
    test('carry a key of their own once someone is signed in', () async {
      final seen = <http.Request>[];
      final api = _api((req) {
        seen.add(req);
        return _json({'data': {}});
      });
      await api.post('/a', body: {'n': 1});
      await api.put('/a', {'n': 1});
      await api.patch('/a', {'n': 1});
      await api.delete('/a');
      await api.upload('/a/photo', bytes: [1, 2, 3], filename: 'a.jpg');
      expect(seen.map(_key).toSet(), hasLength(5));
      expect(seen.map(_key), everyElement(isNotNull));

      seen.clear();
      api.token = null;
      await api.post('/auth/login', body: {'email': 'a@example.test'});
      expect(_key(seen.single), isNull);
    });

    test('are sent again under the same key when their answer was lost', () async {
      final seen = <http.Request>[];
      var broken = true;
      final api = _api((req) {
        seen.add(req);
        return broken ? throw http.ClientException('Connection reset') : _json({'data': {'id': 'o1'}});
      });
      await expectLater(api.post('/orders', body: {'units': 4}), throwsA(isA<ApiException>().having((e) => e.status, 'status', 0)));
      broken = false;
      expect(await api.post('/orders', body: {'units': 4}), {'id': 'o1'});
      await api.post('/orders', body: {'units': 4});
      expect(seen, hasLength(3), reason: 'a save is never repeated by itself');
      expect(_key(seen[1]), _key(seen[0]));
      expect(_key(seen[2]), isNot(_key(seen[1])));
    });

    test('tapped twice are done once', () async {
      final answer = Completer<http.Response>();
      var sent = 0;
      final api = _api((_) {
        sent++;
        return answer.future;
      });
      final both = Future.wait([api.post('/orders/1/approve'), api.post('/orders/1/approve')]);
      answer.complete(_json({'data': {'status': 'approved'}}));
      expect(await both, [
        {'status': 'approved'},
        {'status': 'approved'},
      ]);
      expect(sent, 1);
    });
  });

  test('a read is tried a second time after a broken connection, not after a refusal', () async {
    var asked = 0;
    final api = _api((_) => ++asked == 1 ? throw http.ClientException('Connection closed') : _list([{'name': 'A'}]));
    expect((await api.list('/shops')).items, hasLength(1));
    expect(asked, 2);

    asked = 0;
    await expectLater(_api((_) => ++asked > 0 ? _json({'message': 'No'}, 403) : _json({})).get('/shops'), throwsA(isA<ApiException>()));
    expect(asked, 1);
  });

  testWidgets('a list shows grey shapes first and keeps its rows through a refresh, even a failed one', (tester) async {
    var answer = Completer<http.Response>();
    await _open(tester, const ResourceScreen(_shops), (_) => answer.future);
    expect(find.byType(SkeletonList), findsOneWidget);
    answer.complete(_list([{'name': 'Sharma Traders'}]));
    await tester.pumpAndSettle();
    expect(find.byType(SkeletonList), findsNothing);
    expect(find.text('Sharma Traders'), findsOneWidget);

    answer = Completer();
    await tester.fling(find.text('Sharma Traders'), const Offset(0, 400), 1000);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Sharma Traders'), findsOneWidget);
    answer.complete(_json({'message': 'The server is busy'}, 500));
    await tester.pumpAndSettle();
    expect(find.text('Sharma Traders'), findsOneWidget);
    expect(find.text('The server is busy'), findsOneWidget);
  });

  testWidgets('a search asks once the typing stops, and one without a match can be taken back', (tester) async {
    final asked = <String>[];
    await _open(tester, const ResourceScreen(_shops), (req) {
      final search = req.url.queryParameters['search'] ?? '';
      asked.add(search);
      return _list([if (search.isEmpty) {'name': 'Sharma Traders'}]);
    });
    await tester.pumpAndSettle();
    for (final text in ['g', 'gu', 'gup']) {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(asked, ['', 'gup']);
    expect(find.text('No shops match'), findsOneWidget);

    await tester.tap(find.text('Show all'));
    await tester.pumpAndSettle();
    expect(find.text('Sharma Traders'), findsOneWidget);
    expect(find.text('gup'), findsNothing);
  });

  group('Approvals', () {
    const lead = {'_id': 'l1', 'name': 'Radhe Guest House', 'status': 'pending', 'location': {'city': 'Mathura'}, 'contact': {'ownerName': 'Shyam'}};
    const order = {'id': 'o1', 'requestNo': 'PR-0001', 'distributorName': 'Sharma Traders', 'status': 'under_review', 'paymentStatus': 'verified'};

    /// Answers a decision with [decision] and the lists after it with [later].
    FutureOr<http.Response> Function(http.Request) server(Future<http.Response> decision, {Future<http.Response>? later}) {
      var decided = false;
      return (req) {
        if (req.method == 'POST') {
          decided = true;
          return decision;
        }
        if (decided && later != null) return later;
        return switch (req.url.path) {
          '/api/v1/purchase-requests' => _list([order]),
          '/api/lead-collection/admin/leads' => _json({'data': {'items': [lead], 'total': 1}}),
          _ => _list([]),
        };
      };
    }

    testWidgets('a decided lead leaves the list before the new list is there', (tester) async {
      final later = Completer<http.Response>();
      await _open(tester, const ApprovalsScreen(), server(Future.value(_json({'data': {}})), later: later.future));
      await tester.pumpAndSettle();
      expect(find.text('Leads to review (1)'), findsOneWidget);
      final card = find.ancestor(of: find.text('Radhe Guest House'), matching: find.byType(AppCard)).first;
      await tester.ensureVisible(card);
      await tester.tap(find.descendant(of: card, matching: find.text('Approve')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Approve').last);
      await tester.pumpAndSettle();
      expect(find.text('Radhe Guest House'), findsNothing);
      expect(find.text('PR-0001'), findsWidgets, reason: 'the rest of the list stays');
      later.complete(_list([]));
      await tester.pumpAndSettle();
    });

    testWidgets('an order waits with grey buttons and can be decided again when the server refuses', (tester) async {
      final decision = Completer<http.Response>();
      await _open(tester, const ApprovalsScreen(), server(decision.future));
      await tester.pumpAndSettle();
      FilledButton approve() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Approve').first);
      expect(approve().onPressed, isNotNull);
      await tester.tap(find.widgetWithText(FilledButton, 'Approve').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Approve').last);
      await tester.pump(const Duration(milliseconds: 400));
      expect(approve().onPressed, isNull);

      decision.complete(_json({'message': 'The credit limit is used up'}, 409));
      await tester.pumpAndSettle();
      expect(find.text('The credit limit is used up'), findsOneWidget);
      expect(approve().onPressed, isNotNull);
    });
  });

  testWidgets('a removed region is gone at once and comes back when the server refuses', (tester) async {
    final removal = Completer<http.Response>();
    await _open(tester, const RegionsScreen(), (req) => req.method == 'DELETE' ? removal.future : _list([{'state': 'Uttar Pradesh', 'district': 'Mathura'}, {'state': 'Uttar Pradesh', 'district': 'Agra'}]));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.widgetWithText(InputChip, 'Agra'), matching: find.byIcon(Icons.clear)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Agra'), findsNothing);
    expect(find.text('Mathura'), findsOneWidget);
    removal.complete(_json({'message': 'Two people work there'}, 409));
    await tester.pumpAndSettle();
    expect(find.text('Agra'), findsOneWidget);
    expect(find.text('Two people work there'), findsOneWidget);
  });

  testWidgets('on a tablet the app keeps a readable width in the middle', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = Session(_api((_) => _json({'data': {}})), vault: MemoryVault());
    await tester.pumpWidget(AdminApp(session: session));
    await session.restore();
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(Scaffold).first).width, lessThan(900));
    expect(tester.getCenter(find.byType(Scaffold).first).dx, 640);
  });
}
