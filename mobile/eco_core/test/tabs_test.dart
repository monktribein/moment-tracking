import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'fake_server.dart';

/// The bottom bar of the Eco apps.
void main() {
  late FakeServer server;
  late GoRouter router;

  Widget list(String path) => Scaffold(
        body: Builder(
          builder: (context) => PagedList(
            load: (page) => context.ecoApi.page(path, query: {'page': page, 'limit': 25}),
            row: (_, r, _) => SizedBox(height: 60, child: Text('$path ${r['id']}')),
          ),
        ),
      );

  Future<void> open(WidgetTester tester, {List<String> bar = const ['/', '/b']}) async {
    server = FakeServer((r) => pageOf([for (var i = 1; i <= 40; i++) {'id': i}], r));
    router = GoRouter(routes: [
      ecoTabs(
        pages: {'/': (_) => list('/v1/a'), '/b': (_) => list('/v1/b'), '/c': (_) => list('/v1/c')},
        tabs: (me) => [for (final p in bar) (path: p, label: p == '/' ? 'Home' : 'Tab $p', icon: Icons.home)],
      ),
      GoRoute(path: '/detail', builder: (_, _) => const Scaffold(body: BackButton())),
      GoRoute(path: '/login', builder: (_, _) => const Scaffold(body: Text('sign in'))),
    ]);
    addTearDown(router.dispose);
    await showScreen(tester, server, MaterialApp.router(routerConfig: router), size: const Size(390, 700));
  }

  testWidgets('a tab is loaded when it is opened, keeps its place, and is refreshed when it is opened again', (tester) async {
    await open(tester);
    expect(server.to('/v1/a'), hasLength(1));
    expect(server.to('/v1/b'), isEmpty);

    await tester.scrollUntilVisible(find.text('/v1/a 15'), 200, scrollable: find.byType(Scrollable).first);
    await settle(tester);
    final at = tester.getTopLeft(find.text('/v1/a 15'));
    server.calls.clear();
    await tester.tap(find.text('Tab /b'));
    await settle(tester);
    await settle(tester);
    expect(find.text('/v1/b 1'), findsOneWidget);
    expect([for (final c in server.calls) c.path], ['/v1/b']);

    server.calls.clear();
    await tester.tap(find.text('Home'));
    await tester.pump();
    expect(tester.getTopLeft(find.text('/v1/a 15')), at);
    await settle(tester);
    await settle(tester);
    expect(server.to('/v1/b'), isEmpty);
    expect(server.to('/v1/a'), isNotEmpty);
    expect(tester.getTopLeft(find.text('/v1/a 15')), at);
  });

  testWidgets('a page that is not in the bar opens too, and a page over the tabs hides the bar', (tester) async {
    await open(tester);
    router.go('/c');
    await settle(tester);
    expect(find.text('/v1/c 1'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    router.go('/');
    await settle(tester);
    router.push('/detail');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('nothing of one person is left for the next', (tester) async {
    await open(tester);
    await tester.tap(find.text('Tab /b'));
    await settle(tester);
    router.go('/login');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    server.calls.clear();
    server.answer = (r) => pageOf([{'id': 'new person'}], r);
    router.go('/');
    await tester.pump();
    expect(find.textContaining('/v1/a 1'), findsNothing);
    await settle(tester);
    expect(find.text('/v1/a new person'), findsOneWidget);
    expect(server.to('/v1/b'), isEmpty);
  });
}
