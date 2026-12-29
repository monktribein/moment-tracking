import 'dart:async';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import 'assign_flag.dart';
import 'data.dart';
import 'demo/demo_server.dart';
import 'push.dart';
import 'screens/connect.dart';
import 'screens/login.dart';
import 'screens/home.dart';
import 'screens/notifications.dart';
import 'screens/payments.dart';
import 'screens/place_order.dart';
import 'screens/profile.dart';
import 'screens/service.dart';
import 'ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // DEMO=true: sample records from an in-memory server, nothing from the live API.
  final session = demoMode ? Session(Api(client: demoClient(), baseUrl: 'https://demo.local/api'), vault: DemoVault(), numbers: DemoBook()) : Session(Api());
  runApp(DistributorApp(session: session, push: demoMode ? null : FirebasePush()));
  session.restore();
}

class DistributorApp extends StatefulWidget {
  const DistributorApp({super.key, required this.session, this.push});

  final Session session;

  /// Push messages; null in demo mode.
  final PushService? push;

  @override
  State<DistributorApp> createState() => _DistributorAppState();
}

class _DistributorAppState extends State<DistributorApp> {
  final _navigator = GlobalKey<NavigatorState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  bool _signedIn = false;

  PushLink? _push;

  /// The login this phone was last registered for push with.
  String? _pushLogin;

  /// Moves when a push message arrives, so the home page counts the bell again.
  final _arrived = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSession);
    final push = widget.push;
    if (push != null) _push = PushLink(push, widget.session.api, explain: _explainPush, onMessage: _showPush);
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSession);
    _push?.signedOut();
    _arrived.dispose();
    super.dispose();
  }

  /// Says why, before the phone asks to allow notifications.
  Future<bool> _explainPush() async {
    final context = _navigator.currentContext;
    if (context == null) return false;
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.notifications_active_outlined, color: Palette.brand),
        title: const Text('Updates on this phone'),
        content: const Text('The app can show a message when an order is sent or delivered, and when a customer\'s complaint needs you. Your phone will now ask to allow notifications.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Continue'))],
      ),
    );
    return go == true;
  }

  /// A message that arrives while the app is open.
  void _showPush(String title, String text) {
    _arrived.value++;
    final line = [title, text].where((s) => s.isNotEmpty).join('\n');
    if (line.isEmpty) return;
    _messenger.currentState?.showSnackBar(SnackBar(
      content: Text(line),
      duration: const Duration(seconds: 6),
      persist: false,
      action: SnackBarAction(
        label: 'Open',
        onPressed: () async {
          await _navigator.currentState?.push(MaterialPageRoute<void>(builder: (_) => NotificationsScreen(api: widget.session.api)));
          if (mounted) _arrived.value++;
        },
      ),
    ));
  }

  void _onSession() {
    // Signing out closes every open screen, so nothing of the account stays visible.
    if (_signedIn && !widget.session.signedIn) _navigator.currentState?.popUntil((r) => r.isFirst);
    _signedIn = widget.session.signedIn;
    final login = _signedIn ? widget.session.api.token : null;
    if (login != _pushLogin) {
      _pushLogin = login;
      if (login == null) {
        _push?.signedOut();
      } else {
        unawaited(_push?.signedIn());
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return MaterialApp(
      title: 'Eco Sor Distributor',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigator,
      scaffoldMessengerKey: _messenger,
      theme: appTheme(),
      // On a tablet the app stays a readable width, in the middle.
      builder: (_, child) => CentredApp(child: child!),
      home: session.loading
          ? const Splash()
          : session.restoreError != null
              ? Scaffold(body: Center(child: Message(session.restoreError!, icon: Icons.cloud_off, onRetry: session.restore)))
              : session.signedIn
                  ? Shell(key: ValueKey(session.user!['id']), session: session, arrived: _arrived)
                  : LoginScreen(session: session),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key, required this.session, required this.arrived});

  final Session session;

  /// Fires when a push message arrives.
  final Listenable arrived;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late final _store = OrderStore(widget.session.api)
    ..mayOrder = mayPlaceOrders(widget.session.user)
    ..load()
    ..loadProducts();
  int _index = 0;

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  void _go(int i) => setState(() => _index = i);

  Widget _tab(int i) => switch (i) {
        0 => HomeScreen(store: _store, name: widget.session.name, role: widget.session.roleLabel, onOpenPayments: () => _go(1), arrived: widget.arrived),
        1 => PaymentsScreen(store: _store),
        2 => ServiceScreen(api: widget.session.api, assign: mayAssignEngineer(widget.session.user)),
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
          body: FadeTabs(index: _index, count: 5, builder: _tab),
          bottomNavigationBar: TabNames(
            const ['Home', 'Payments', 'Service', 'Connect', 'Profile'],
            child: NavigationBar(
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
        ),
      );
}
