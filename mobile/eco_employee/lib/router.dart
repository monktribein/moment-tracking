import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'screens/attendance_screen.dart';
import 'screens/expenses_screen.dart';
import 'screens/home_screen.dart';
import 'screens/leave_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/sales/dialer_screen.dart';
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
List<EcoTab> navFor(String role, List<String> modules) {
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
      ecoTabs(
        tabs: (me) => navFor(me.role, me.modules),
        pages: {
          '/': (_) => const HomeScreen(),
          '/attendance': (_) => const AttendanceScreen(),
          '/profile': (_) => const ProfileScreen(),
          '/visits': (_) => const VisitsScreen(),
          '/requests': (_) => const RequestsScreen(),
          '/tickets': (context) => TicketsScreen(manager: context.ecoUser.role == 'support_manager'),
          '/shipments': (_) => const ShipmentsScreen(),
          '/notifications': (_) => const NotificationsScreen(),
          '/work': (context) => DeskScreen(me: context.ecoUser, open: (key) => context.push('/desk/$key'), except: deskHidden(context.ecoUser)),
        },
      ),
      GoRoute(path: '/desk/:key', builder: (context, s) => deskScreen(s.pathParameters['key']!, context.ecoUser)),
      GoRoute(path: '/expenses', builder: (context, __) => ExpensesScreen(employeeId: context.ecoUser.employeeId)),
      GoRoute(path: '/expenses/new', builder: (_, __) => const NewExpenseScreen()),
      GoRoute(path: '/payslips', builder: (context, __) => PayslipsScreen(employeeId: context.ecoUser.employeeId)),
      GoRoute(path: '/leaves', builder: (context, __) => LeaveScreen(employeeId: context.ecoUser.employeeId)),
      GoRoute(path: '/leaves/new', builder: (_, __) => const NewLeaveScreen()),
      GoRoute(path: '/alerts', builder: (_, __) => const NotificationsScreen()),
      GoRoute(path: '/distributors', builder: (_, __) => const DistributorsScreen()),
      GoRoute(path: '/dialer', builder: (_, __) => const DialerScreen()),
      GoRoute(path: '/visits/:id', builder: (_, s) => VisitDetailScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/followups', builder: (context, __) => deskScreen('followups', context.ecoUser)),
      // The distributor, as far as the page before knows them.
      GoRoute(path: '/requests/new', builder: (_, s) => NewRequestScreen(distributor: s.extra as Map<String, dynamic>?)),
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
