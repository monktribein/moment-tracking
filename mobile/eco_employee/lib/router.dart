import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'screens/attendance_screen.dart';
import 'screens/expenses_screen.dart';
import 'screens/home_screen.dart';
import 'screens/leave_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/sales/distributors_screen.dart';
import 'screens/logistics/shipments_screen.dart';
import 'screens/sales/purchase_screens.dart';
import 'screens/sales/visits_screens.dart';
import 'screens/support/ticket_screens.dart';

/// Desk places a role already has its own screen for: field staff have My orders and Shipments.
Set<String> deskHidden(EcoUser me) => const {'field_sales', 'tele_sales'}.contains(me.role) ? const {'orders'} : const {};

/// Bottom navigation per role, like the design (Home · Visits · Orders · Profile for sales;
/// Home · Tickets · Attendance · Profile for engineers). A tab of a module the platform owner
/// switched off for the company is left out.
List<({String path, String label, IconData icon})> navFor(String role, List<String> modules) {
  const home = (path: '/', label: 'Home', icon: Icons.home_rounded);
  const profile = (path: '/profile', label: 'Profile', icon: Icons.person_outline);
  const attendance = (path: '/attendance', label: 'Attendance', icon: Icons.event_available_outlined);
  const work = (path: '/work', label: 'Work', icon: Icons.work_outline_rounded);
  final hr = modules.contains('hr');
  switch (role) {
    case 'field_sales':
    case 'tele_sales':
      return [
        home,
        if (modules.contains('sales')) (path: '/visits', label: 'Visits', icon: Icons.location_on_outlined),
        if (modules.contains('orders')) (path: '/requests', label: 'Orders', icon: Icons.shopping_cart_outlined),
        if (modules.contains('sales')) work,
        profile,
      ];
    case 'logistics':
      return [home, if (modules.contains('orders')) (path: '/shipments', label: 'Shipments', icon: Icons.local_shipping_outlined), if (hr) attendance, profile];
    case 'support_manager':
      return [home, if (modules.contains('service')) (path: '/tickets', label: 'Complaints', icon: Icons.confirmation_number_outlined), work, if (hr) attendance, profile];
    case 'field_support':
      return [home, if (modules.contains('service')) (path: '/tickets', label: 'Tickets', icon: Icons.confirmation_number_outlined), if (hr) attendance, profile];
    default:
      // Sales Manager, HR and the roles the Super Admin added.
      return [home, work, if (hr) attendance, profile];
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(authControllerProvider, (_, __) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final at = state.matchedLocation;
      final open = at == '/login' || at == '/forgot';
      if (auth is AuthLoading) return at == '/splash' ? null : '/splash';
      if (auth is SignedOut) return open ? null : '/login';
      if (at == '/splash' || open) return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, __) => const SplashScreen(tagline: 'Employee app')),
      GoRoute(
        path: '/login',
        builder: (context, __) {
          final auth = ref.read(authControllerProvider);
          return LoginScreen(title: 'Employee sign in', message: auth is SignedOut ? auth.message : null, onForgot: () => context.push('/forgot'));
        },
      ),
      GoRoute(path: '/forgot', builder: (_, __) => const ForgotPasswordScreen()),
      ShellRoute(
        // state.uri is the current location; a ShellRoute's own matchedLocation is not the tab's.
        builder: (context, state, child) => _Shell(location: state.uri.path, child: child),
        routes: [
          GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
          GoRoute(path: '/attendance', builder: (_, __) => const AttendanceScreen()),
          GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen()),
          GoRoute(path: '/visits', builder: (_, __) => const VisitsScreen()),
          GoRoute(path: '/requests', builder: (_, __) => const RequestsScreen()),
          GoRoute(path: '/tickets', builder: (context, __) {
            final me = ProviderScope.containerOf(context).read(authControllerProvider);
            return TicketsScreen(manager: me is SignedIn && me.user.role == 'support_manager');
          }),
          GoRoute(path: '/shipments', builder: (_, __) => const ShipmentsScreen()),
          GoRoute(path: '/notifications', builder: (_, __) => const NotificationsScreen()),
          GoRoute(path: '/work', builder: (context, __) => DeskScreen(me: context.ecoUser, open: (key) => context.push('/desk/$key'), except: deskHidden(context.ecoUser))),
        ],
      ),
      GoRoute(path: '/desk/:key', builder: (context, s) => deskScreen(s.pathParameters['key']!, context.ecoUser)),
      GoRoute(path: '/expenses', builder: (_, __) => const ExpensesScreen()),
      GoRoute(path: '/expenses/new', builder: (_, __) => const NewExpenseScreen()),
      GoRoute(path: '/payslips', builder: (_, __) => const PayslipsScreen()),
      GoRoute(path: '/leaves', builder: (_, __) => const LeaveScreen()),
      GoRoute(path: '/leaves/new', builder: (_, __) => const NewLeaveScreen()),
      GoRoute(path: '/alerts', builder: (_, __) => const NotificationsScreen()),
      GoRoute(path: '/distributors', builder: (_, __) => const DistributorsScreen()),
      GoRoute(path: '/visits/:id', builder: (_, s) => VisitDetailScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/followups', builder: (context, __) => deskScreen('followups', context.ecoUser)),
      GoRoute(path: '/requests/new', builder: (_, s) => NewRequestScreen(distributorId: s.uri.queryParameters['distributor'])),
      GoRoute(path: '/requests/:id', builder: (_, s) => RequestDetailScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/requests/:id/correct', builder: (_, s) => NewRequestScreen(correctId: s.pathParameters['id'])),
      GoRoute(path: '/requests/:id/done', builder: (_, s) => RequestDoneScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/engineer-jobs/:id', builder: (_, s) => EngineerJobsScreen(engineerId: s.pathParameters['id']!, name: s.uri.queryParameters['name'] ?? '')),
      GoRoute(path: '/tickets/:id', builder: (_, s) => TicketDetailScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/shipments/:id', builder: (_, s) => ShipmentDetailScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/tickets-done', builder: (_, __) => const TicketsScreen(completed: true)),
    ],
  );
});

class _Shell extends ConsumerWidget {
  const _Shell({required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final role = auth is SignedIn ? auth.user.role : '';
    final items = navFor(role, auth is SignedIn ? auth.user.modules : const []);
    var index = items.indexWhere((i) => i.path == location);
    if (index < 0) index = 0;
    return Scaffold(
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => context.go(items[i].path),
        destinations: [for (final i in items) NavigationDestination(icon: Icon(i.icon), label: i.label)],
      ),
    );
  }
}
