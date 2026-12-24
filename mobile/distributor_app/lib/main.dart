import 'package:flutter/material.dart';

import 'data.dart';
import 'demo/demo_server.dart';
import 'screens/connect.dart';
import 'screens/login.dart';
import 'screens/home.dart';
import 'screens/payments.dart';
import 'screens/profile.dart';
import 'screens/service.dart';
import 'ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // DEMO=true: sample records from an in-memory server, nothing from the live API.
  final session = demoMode ? Session(Api(client: demoClient(), baseUrl: 'https://demo.local/api'), vault: DemoVault(), numbers: DemoBook()) : Session(Api());
  runApp(DistributorApp(session: session));
  session.restore();
}

class DistributorApp extends StatefulWidget {
  const DistributorApp({super.key, required this.session});

  final Session session;

  @override
  State<DistributorApp> createState() => _DistributorAppState();
}

class _DistributorAppState extends State<DistributorApp> {
  final _navigator = GlobalKey<NavigatorState>();
  bool _signedIn = false;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSession);
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSession);
    super.dispose();
  }

  void _onSession() {
    // Signing out closes every open screen, so nothing of the account stays visible.
    if (_signedIn && !widget.session.signedIn) _navigator.currentState?.popUntil((r) => r.isFirst);
    _signedIn = widget.session.signedIn;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return MaterialApp(
      title: 'ES Distributor App',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigator,
      theme: appTheme(),
      home: session.loading
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : session.restoreError != null
              ? Scaffold(body: Center(child: Message(session.restoreError!, icon: Icons.cloud_off, onRetry: session.restore)))
              : session.signedIn
                  ? Shell(key: ValueKey(session.user!['id']), session: session)
                  : LoginScreen(session: session),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key, required this.session});

  final Session session;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late final _store = OrderStore(widget.session.api)
    ..load()
    ..loadProducts();
  int _index = 0;
  final _visited = <int>{0};

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  void _go(int i) => setState(() {
        _index = i;
        _visited.add(i);
      });

  Widget _tab(int i) => switch (i) {
        0 => HomeScreen(store: _store, name: widget.session.name, role: widget.session.roleLabel, onOpenPayments: () => _go(1)),
        1 => PaymentsScreen(store: _store),
        2 => ServiceScreen(api: widget.session.api),
        3 => ConnectScreen(session: widget.session),
        _ => ProfileScreen(session: widget.session),
      };

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _index == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _go(0);
        },
        child: Scaffold(
          // A tab is built the first time it is opened.
          body: IndexedStack(index: _index, children: [for (var i = 0; i < 5; i++) _visited.contains(i) ? _tab(i) : const SizedBox.shrink()]),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: _go,
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
              NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), selectedIcon: Icon(Icons.account_balance_wallet), label: 'Payments'),
              NavigationDestination(icon: Icon(Icons.build_circle_outlined), selectedIcon: Icon(Icons.build_circle), label: 'Service'),
              NavigationDestination(icon: Icon(Icons.support_agent_outlined), selectedIcon: Icon(Icons.support_agent), label: 'Connect'),
              NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
            ],
          ),
        ),
      );
}
