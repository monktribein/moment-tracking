import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../auth/session.dart';

/// One place in the bottom bar.
typedef EcoTab = ({String path, String label, IconData icon});

/// The [pages] with a bottom bar, by path. [tabs] says which of them this person has in the bar; one that is
/// not in it can be opened too. A page is loaded when it is first opened and keeps its place afterwards.
RouteBase ecoTabs({required Map<String, WidgetBuilder> pages, required List<EcoTab> Function(EcoUser me) tabs}) => StatefulShellRoute(
      branches: [
        for (final p in pages.entries) StatefulShellBranch(routes: [GoRoute(path: p.key, builder: (context, _) => p.value(context))]),
      ],
      navigatorContainerBuilder: (_, shell, children) => FadeTabs(index: shell.currentIndex, count: children.length, builder: (i) => children[i]),
      // state.uri is the open page; the matchedLocation of a shell is not.
      builder: (_, state, shell) => _Shell(tabs: tabs, location: state.uri.path, child: shell),
    );

class _Shell extends ConsumerWidget {
  const _Shell({required this.tabs, required this.location, required this.child});

  final List<EcoTab> Function(EcoUser me) tabs;
  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (auth is! SignedIn) return Scaffold(body: child);
    final items = tabs(auth.user);
    final index = items.indexWhere((t) => t.path == location);
    return Scaffold(
      body: child,
      bottomNavigationBar: TabNames(
        [for (final t in items) t.label],
        child: NavigationBar(
          selectedIndex: index < 0 ? 0 : index,
          onDestinationSelected: (i) => context.go(items[i].path),
          destinations: [for (final t in items) NavigationDestination(icon: Icon(t.icon), label: t.label)],
        ),
      ),
    );
  }
}
