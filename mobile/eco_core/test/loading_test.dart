import 'dart:async';

import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart' show settle;

typedef Row = Map<String, dynamic>;

Future<void> show(WidgetTester tester, Widget body, {Size size = const Size(390, 700)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: ecoTheme(), home: Scaffold(body: body)));
  await tester.pump();
}

/// A list on the server, handed out in pages.
class Rows {
  Rows(int n) : all = [for (var i = 1; i <= n; i++) {'id': i}];

  List<Row> all;
  final asked = <int>[];
  Object? fails;
  Completer<void>? wait;

  Future<Paged> page(int page, {int limit = 25}) async {
    asked.add(page);
    final rows = all.skip((page - 1) * limit).take(limit).toList(), total = all.length;
    await wait?.future;
    if (fails != null) throw fails!;
    return Paged(items: rows, page: page, limit: limit, total: total);
  }
}

Widget tile(BuildContext context, Row r, Future<void> Function() reload) => SizedBox(height: 80, child: Text('row ${r['id']}'));

void main() {
  group('Loader', () {
    testWidgets('shapes first, then the answer, which may be nothing at all', (tester) async {
      final answer = Completer<String?>();
      await show(tester, Loader<String?>(load: () => answer.future, builder: (_, d, _) => ListView(children: [Text(d ?? 'not yet checked in')])));
      expect(find.byType(SkeletonList), findsOneWidget);
      answer.complete(null);
      await settle(tester);
      expect(find.text('not yet checked in'), findsOneWidget);
      expect(find.byType(SkeletonList), findsNothing);
    });

    testWidgets('a first failure can be tried again; a later one keeps what is there', (tester) async {
      final key = GlobalKey<LoaderState<String>>();
      Object? fails = ApiException('No internet', offline: true);
      await show(tester, Loader<String>(key: key, load: () async => fails == null ? 'Asha' : throw fails, builder: (_, d, _) => ListView(children: [Text(d)])));
      await settle(tester);
      expect(find.text('No internet connection'), findsOneWidget);
      fails = null;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.text('Asha'), findsOneWidget);

      fails = ApiException('The server is busy');
      await tester.drag(find.text('Asha'), const Offset(0, 300));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(find.text('Asha'), findsOneWidget);
      expect(find.text('The server is busy'), findsOneWidget);
    });

    testWidgets('another subject starts afresh, and a late answer for the last one is dropped', (tester) async {
      final answers = <String, Completer<String>>{};
      Widget day(String d) => Loader<String>(subject: d, load: () => (answers[d] = Completer<String>()).future, builder: (_, text, _) => ListView(children: [Text(text)]));
      await show(tester, day('mon'));
      final monday = answers['mon']!;
      monday.complete('monday');
      await settle(tester);
      expect(find.text('monday'), findsOneWidget);

      await show(tester, day('tue'));
      expect(find.text('monday'), findsNothing);
      expect(find.byType(SkeletonList), findsOneWidget);
      await show(tester, day('wed'));
      answers['wed']!.complete('wednesday');
      await settle(tester);
      answers['tue']!.complete('tuesday');
      await settle(tester);
      expect(find.text('wednesday'), findsOneWidget);
    });

    testWidgets('a change shows at once and is taken back when it is refused', (tester) async {
      final key = GlobalKey<LoaderState<int>>();
      var server = 1, loads = 0;
      await show(tester, Loader<int>(key: key, load: () async {
        loads++;
        return server;
      }, builder: (_, n, _) => ListView(children: [Text('n $n')])));
      await settle(tester);

      final save = Completer<void>();
      final done = key.currentState!.optimistic((n) => n + 1, () => save.future.then((_) => server = 2));
      await tester.pump();
      expect(find.text('n 2'), findsOneWidget);
      save.complete();
      await settle(tester);
      expect(await done, isTrue);
      expect((find.text('n 2').evaluate().length, loads), (1, 1));

      final refused = key.currentState!.optimistic((n) => n + 1, () async => throw ApiException('Not allowed'));
      await settle(tester);
      expect(await refused, isFalse);
      expect(find.text('n 2'), findsOneWidget);
      expect(find.text('Not allowed'), findsOneWidget);
      expect(loads, 2);
    });

    testWidgets('coming back from another page loads it again, quietly and once', (tester) async {
      final key = GlobalKey<LoaderState<int>>();
      var loads = 0, fails = false;
      await show(tester, Loader<int>(key: key, load: () async => fails ? throw ApiException('busy') : ++loads, builder: (context, n, _) => ListView(children: [
        Text('n $n'),
        TextButton(onPressed: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => const Scaffold(body: BackButton()))), child: const Text('look')),
        TextButton(
          onPressed: () async {
            await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => const Scaffold(body: BackButton())));
            await key.currentState!.reload();
          },
          child: const Text('change'),
        ),
      ])));
      Future<void> visit(String button) async {
        await tester.tap(find.text(button));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await settle(tester);
      }

      await settle(tester);
      await visit('look');
      expect(find.text('n 2'), findsOneWidget);
      await visit('change');
      expect(find.text('n 3'), findsOneWidget);
      fails = true;
      await visit('look');
      expect(find.text('n 3'), findsOneWidget);
      expect(find.text('busy'), findsNothing);
    });

    testWidgets('after a while out of sight the page in front is loaded again, a covered one when it comes back', (tester) async {
      final fresh = LoaderState.staysFresh;
      addTearDown(() => LoaderState.staysFresh = fresh);
      Future<void> away() async {
        for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
          tester.binding.handleAppLifecycleStateChanged(s);
        }
        await settle(tester);
      }

      final loads = <String>[];
      Widget page(String name, {String? next}) => Scaffold(
            body: Loader<int>(load: () async => (loads..add(name)).length, builder: (context, n, _) => ListView(children: [
              Text(name),
              const BackButton(),
              if (next != null) TextButton(onPressed: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => page(next))), child: const Text('next')),
            ])),
          );
      await show(tester, page('one', next: 'two'));
      await settle(tester);
      await away();
      expect(loads, ['one'], reason: 'it was away for a moment only');
      LoaderState.staysFresh = Duration.zero;
      await away();
      expect(loads, ['one', 'one']);
      await tester.tap(find.text('next'));
      await tester.pumpAndSettle();
      await settle(tester);
      await away();
      expect(loads, ['one', 'one', 'two', 'two']);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await settle(tester);
      expect(loads, ['one', 'one', 'two', 'two', 'one']);
    });

    testWidgets('a dialog over the page does not load it again', (tester) async {
      var loads = 0;
      await show(tester, Loader<int>(load: () async => ++loads, builder: (context, n, _) => ListView(children: [
        TextButton(onPressed: () => showDialog<void>(context: context, builder: (_) => const Dialog(child: CloseButton())), child: const Text('ask')),
      ])));
      await settle(tester);
      await tester.tap(find.text('ask'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      await settle(tester);
      expect(loads, 1);
    });

    testWidgets('what is empty says so in the middle and can be pulled', (tester) async {
      var rows = <int>[], loads = 0;
      await show(tester, Loader<List<int>>(load: () async {
        loads++;
        return rows;
      }, isEmpty: (r) => r.isEmpty, empty: const EmptyView(text: 'Nothing today'), builder: (_, r, _) => ListView(children: [for (final n in r) Text('n $n')])));
      await settle(tester);
      expect(tester.getCenter(find.byType(EmptyView)).dy, moreOrLessEquals(350, epsilon: 1));
      rows = [1];
      await tester.drag(find.text('Nothing today'), const Offset(0, 300));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect((loads, find.text('n 1').evaluate().length), (2, 1));
    });
  });

  group('PagedList', () {
    testWidgets('loads the next page before the end is reached, and nothing after the last', (tester) async {
      final rows = Rows(60);
      await show(tester, PagedList(load: rows.page, row: tile, counted: true));
      await settle(tester);
      expect(rows.asked, [1]);
      await tester.scrollUntilVisible(find.text('row 60'), 300, scrollable: find.byType(Scrollable).first, maxScrolls: 100);
      await settle(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await settle(tester);
      expect(rows.asked, [1, 2, 3]);
      expect(find.text('60 in all'), findsOneWidget);
    });

    testWidgets('a refresh keeps the place in the list', (tester) async {
      final rows = Rows(80);
      final key = GlobalKey<PagedListState>();
      await show(tester, PagedList(key: key, load: rows.page, row: tile));
      await settle(tester);
      await tester.scrollUntilVisible(find.text('row 40'), 200, scrollable: find.byType(Scrollable).first, maxScrolls: 100);
      await settle(tester);
      final at = tester.getTopLeft(find.text('row 40'));
      rows.asked.clear();
      unawaited(key.currentState!.reload());
      await settle(tester);
      expect(rows.asked.toSet(), containsAll([1, 2]));
      expect(tester.getTopLeft(find.text('row 40')), at);
    });

    testWidgets('a row added at the top does not show another one twice', (tester) async {
      final rows = Rows(40);
      await show(tester, PagedList(load: rows.page, row: tile, counted: true));
      await settle(tester);
      rows.all.insert(0, {'id': 0});
      await tester.scrollUntilVisible(find.text('row 40'), 300, scrollable: find.byType(Scrollable).first, maxScrolls: 100);
      await settle(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await settle(tester);
      expect(find.text('40 in all'), findsOneWidget);
    });

    testWidgets('looks on when the first page has nothing to show, and only then says there is nothing', (tester) async {
      final rows = Rows(60);
      await show(tester, PagedList(load: rows.page, keep: (r) => r['id'] == 55, row: tile, empty: const EmptyView(text: 'None')));
      await settle(tester);
      expect(find.text('row 55'), findsOneWidget);
      expect(rows.asked, [1, 2, 3]);
      await show(tester, PagedList(load: rows.page, keep: (r) => false, row: tile, empty: const EmptyView(text: 'None')));
      await settle(tester);
      expect(find.text('None'), findsOneWidget);
    });

    testWidgets('after four pages without a row to show it looks on only when it is asked to', (tester) async {
      final rows = Rows(200);
      await show(tester, PagedList(load: rows.page, keep: (r) => r['id'] == 190, row: tile, empty: const EmptyView(text: 'None')));
      await settle(tester);
      expect(rows.asked, [1, 2, 3, 4]);
      expect(find.text('None'), findsOneWidget);
      await tester.tap(find.text('Look further back'));
      await settle(tester);
      expect(find.text('row 190'), findsOneWidget);
      expect(find.text('Look further back'), findsNothing);
      expect(rows.asked, [for (var p = 1; p <= rows.asked.length; p++) p]);
    });

    testWidgets('a tab beside this one keeps what was loaded', (tester) async {
      final first = Rows(5), second = Rows(5);
      await show(
        tester,
        DefaultTabController(
          length: 3,
          child: Column(children: [
            const TabBar(tabs: [Tab(text: 'A'), Tab(text: 'B'), Tab(text: 'C')]),
            Expanded(
              child: TabBarView(children: [
                PagedList(load: first.page, row: tile),
                PagedList(load: second.page, row: tile),
                const SizedBox(),
              ]),
            ),
          ]),
        ),
      );
      await settle(tester);
      for (final tab in ['C', 'A', 'B', 'C', 'A']) {
        await tester.tap(find.text(tab));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await settle(tester);
      }
      expect(find.text('row 1'), findsOneWidget);
      expect(first.asked, [1]);
      expect(second.asked, [1]);
    });

    testWidgets('a server that does not know pages is not asked for ever', (tester) async {
      var asked = 0;
      Future<Paged> load(int page) async {
        asked++;
        return Paged(items: [for (var i = 1; i <= 3; i++) {'id': i}], page: 1, limit: 3, total: 9);
      }

      await show(tester, PagedList(load: load, row: tile, counted: true));
      await settle(tester);
      expect(find.text('3 in all'), findsOneWidget);
      expect(asked, 2);
    });

    testWidgets('a page that did not come can be asked for again', (tester) async {
      final rows = Rows(60);
      await show(tester, PagedList(load: rows.page, row: tile));
      await settle(tester);
      rows.fails = ApiException('No internet', offline: true);
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await settle(tester);
      await tester.scrollUntilVisible(find.textContaining('Could not load more'), 200, scrollable: find.byType(Scrollable).first);
      await settle(tester);
      expect(rows.asked, [1, 2]);
      rows.fails = null;
      await tester.tap(find.textContaining('Could not load more'));
      await settle(tester);
      expect(rows.asked.take(3), [1, 2, 2]);
      expect(find.textContaining('Could not load more'), findsNothing);
      expect(find.text('row 26'), findsOneWidget);
    });

    testWidgets('a page of the old list does not get into the new one', (tester) async {
      final old = Rows(60), fresh = Rows(3);
      Widget list(String subject) => PagedList(subject: subject, load: subject == 'old' ? old.page : fresh.page, row: tile, counted: true);
      await show(tester, list('old'));
      await settle(tester);
      old.wait = Completer<void>();
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await settle(tester);
      expect(old.asked, [1, 2]);
      await show(tester, list('new'));
      await settle(tester);
      old.wait!.complete();
      await settle(tester);
      expect(find.text('3 in all'), findsOneWidget);
    });

    testWidgets('a refresh while the next page is on its way skips no page', (tester) async {
      final rows = Rows(100);
      final key = GlobalKey<PagedListState>();
      await show(tester, PagedList(key: key, load: rows.page, row: tile, counted: true));
      await settle(tester);
      final first = rows.wait = Completer<void>();
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await settle(tester);
      expect(rows.asked, [1, 2]);
      final second = rows.wait = Completer<void>();
      unawaited(key.currentState!.reload());
      await settle(tester);
      first.complete();
      await settle(tester);
      rows.wait = null;
      second.complete();
      await settle(tester);
      await tester.scrollUntilVisible(find.text('100 in all'), 400, scrollable: find.byType(Scrollable).first, maxScrolls: 100);
      expect(find.text('100 in all'), findsOneWidget);
    });
  });
}
