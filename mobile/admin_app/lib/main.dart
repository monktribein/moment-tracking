import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import 'core/api.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'demo/demo_server.dart';
import 'screens/approvals.dart';
import 'screens/business.dart';
import 'screens/field.dart';
import 'screens/home.dart';
import 'screens/login.dart';
import 'screens/menu.dart';
import 'screens/pharma.dart';
import 'screens/platform.dart';
import 'screens/system.dart';
import 'screens/team.dart';
import 'ui/resource.dart';
import 'ui/widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // DEMO=true: sample records from an in-memory server, nothing from the live API.
  final api = demoMode ? Api(client: demoClient(), baseUrl: 'https://demo.local/api') : Api();
  runApp(AdminApp(session: Session(api, vault: demoMode ? _DemoVault() : null)..restore()));
}

/// Demo mode keeps the sign-in in memory only.
class _DemoVault implements TokenVault {
  String? _token;
  @override
  Future<String?> read() async => _token;
  @override
  Future<void> write(String token) async => _token = token;
  @override
  Future<void> clear() async => _token = null;
}

class AdminApp extends StatefulWidget {
  const AdminApp({super.key, required this.session});

  final Session session;

  @override
  State<AdminApp> createState() => _AdminAppState();
}

class _AdminAppState extends State<AdminApp> {
  final _navigator = GlobalKey<NavigatorState>();
  bool _wasSignedIn = false;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_changed);
  }

  @override
  void dispose() {
    widget.session.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    // An expired login closes whatever was open.
    if (_wasSignedIn && !widget.session.signedIn) _navigator.currentState?.popUntil((r) => r.isFirst);
    _wasSignedIn = widget.session.signedIn;
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return AppScope(
      session: session,
      child: MaterialApp(
        navigatorKey: _navigator,
        title: 'Moment Admin',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        // On a tablet the app stays a readable width, in the middle.
        builder: (_, child) => CentredApp(child: child!),
        home: ListenableBuilder(
          listenable: session,
          builder: (context, _) {
            if (session.loading) return const SplashView();
            if (session.restoreError != null && !session.signedIn) {
              return Scaffold(body: Center(child: EmptyState(session.restoreError!, icon: Icons.cloud_off, action: 'Try again', onAction: session.restore)));
            }
            if (!session.signedIn) return const LoginScreen();
            return Shell(key: ValueKey('${session.profile?['id']} ${session.company?['id']}'));
          },
        ),
      ),
    );
  }
}

class _Tab {
  const _Tab(this.label, this.icon, this.selected, this.build);

  final String label;
  final IconData icon;
  final IconData selected;
  final Widget Function() build;
}

/// Bottom navigation, adapted to who signed in and which modules they have.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _index = 0;

  void _go(int i) => setState(() => _index = i);

  List<_Tab> _tabs(Session s) {
    if (s.isPlatformOwner) {
      return [
        _Tab('Companies', Icons.business_outlined, Icons.business, () => ResourceScreen(companiesResource())),
        _Tab('Account', Icons.person_outline, Icons.person, () => const AccountScreen()),
      ];
    }
    final work = s.has('field_tracking')
        ? _Tab('Leads', Icons.assignment_outlined, Icons.assignment, () => ResourceScreen(leadsResource()))
        : s.has('pharma_visits')
            ? _Tab('Visits', Icons.pin_drop_outlined, Icons.pin_drop, () => ResourceScreen(pharmaVisitsResource()))
            : s.has('orders')
                ? _Tab('Orders', Icons.shopping_bag_outlined, Icons.shopping_bag, () => ResourceScreen(purchasesResource()))
                : s.has('service')
                    ? _Tab('Service', Icons.build_circle_outlined, Icons.build_circle, () => ResourceScreen(complaintsResource()))
                    : _Tab('Visits', Icons.place_outlined, Icons.place, () => ResourceScreen(visitsResource()));
    return [
      _Tab('Home', Icons.dashboard_outlined, Icons.dashboard, () => HomeScreen(onApprovals: () => _go(2))),
      work,
      _Tab('Approvals', Icons.fact_check_outlined, Icons.fact_check, () => const ApprovalsScreen()),
      _Tab('Team', Icons.groups_outlined, Icons.groups, () => const TeamScreen()),
      _Tab('More', Icons.grid_view_outlined, Icons.grid_view_rounded, () => MenuGrid(adminMenu(s))),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs(context.session);
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(0);
      },
      child: Scaffold(
        body: FadeTabs(index: _index, count: tabs.length, builder: (i) => tabs[i].build()),
        bottomNavigationBar: TabNames(
          [for (final t in tabs) t.label],
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          child: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: _go,
            destinations: [for (final t in tabs) NavigationDestination(icon: Icon(t.icon), selectedIcon: Icon(t.selected), label: t.label)],
          ),
        ),
      ),
    );
  }
}
