import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'roles.dart';
import 'screens/attendance_screen.dart';
import 'screens/expenses_screen.dart';
import 'screens/leave_screen.dart';
import 'screens/pharma/approvals_screens.dart';
import 'screens/pharma/dcr_screens.dart';
import 'screens/pharma/home_screen.dart';
import 'screens/pharma/party_screens.dart';
import 'screens/pharma/tour_plan_screens.dart';
import 'screens/pharma/visit_screens.dart';
import 'screens/profile_screen.dart';

/// Bottom navigation: Home, then the field-work tabs the company bought, then Profile.
List<({String path, String label, IconData icon})> navFor(List<String> modules) {
  return [
    (path: '/', label: 'Home', icon: Icons.home_rounded),
    if (modules.contains(PharmaModule.visits)) (path: '/visits', label: 'Visits', icon: Icons.location_on_outlined),
    if (modules.contains(PharmaModule.doctors)) (path: '/doctors', label: 'Doctors', icon: Icons.medical_services_outlined),
    if (modules.contains(PharmaModule.dcr)) (path: '/dcr', label: 'DCR', icon: Icons.fact_check_outlined),
    if (!modules.contains(PharmaModule.dcr) && modules.contains(PharmaModule.hr)) (path: '/attendance', label: 'Attendance', icon: Icons.event_available_outlined),
    (path: '/profile', label: 'Profile', icon: Icons.person_outline),
  ];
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
      GoRoute(path: '/splash', builder: (_, __) => const SplashScreen(tagline: 'Pharma field force')),
      GoRoute(
        path: '/login',
        builder: (context, __) {
          final auth = ref.read(authControllerProvider);
          return LoginScreen(title: 'Pharma sign in', message: auth is SignedOut ? auth.message : null, onForgot: () => context.push('/forgot'));
        },
      ),
      GoRoute(path: '/forgot', builder: (_, __) => const ForgotPasswordScreen()),
      ShellRoute(
        builder: (context, state, child) => _Shell(location: state.uri.path, child: child),
        routes: [
          GoRoute(path: '/', builder: (_, __) => const PharmaHomeScreen()),
          GoRoute(path: '/visits', builder: (_, __) => const VisitsScreen()),
          GoRoute(path: '/doctors', builder: (_, __) => const PartiesScreen(kind: PartyKind.doctor)),
          GoRoute(path: '/dcr', builder: (_, __) => const DcrDayScreen()),
          GoRoute(path: '/attendance', builder: (_, __) => const AttendanceScreen()),
          GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen()),
        ],
      ),
      GoRoute(path: '/attendance-page', builder: (_, __) => const AttendanceScreen()),
      GoRoute(path: '/chemists', builder: (_, __) => const PartiesScreen(kind: PartyKind.chemist)),
      GoRoute(path: '/stockists', builder: (_, __) => const PartiesScreen(kind: PartyKind.stockist)),
      GoRoute(path: '/party/:kind/new', builder: (_, s) => PartyFormScreen(kind: PartyKind.fromPath(s.pathParameters['kind']!))),
      GoRoute(path: '/party/:kind/:id', builder: (_, s) => PartyDetailScreen(kind: PartyKind.fromPath(s.pathParameters['kind']!), id: s.pathParameters['id']!)),
      GoRoute(path: '/party/:kind/:id/edit', builder: (_, s) => PartyFormScreen(kind: PartyKind.fromPath(s.pathParameters['kind']!), id: s.pathParameters['id'])),
      GoRoute(
        path: '/visits/new',
        builder: (_, s) => RecordVisitScreen(partyType: s.uri.queryParameters['type'], partyId: s.uri.queryParameters['party'], partyName: s.uri.queryParameters['name']),
      ),
      GoRoute(path: '/visits/:id', builder: (_, s) => VisitDetailScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/dcr-page', builder: (_, __) => const DcrDayScreen()),
      GoRoute(path: '/dcr/history', builder: (_, __) => const DcrHistoryScreen()),
      GoRoute(path: '/tour-plan', builder: (_, __) => const TourPlanScreen()),
      GoRoute(path: '/approvals', builder: (_, __) => const ApprovalsScreen()),
      GoRoute(path: '/approvals/dcr/:id', builder: (_, s) => DcrReviewScreen(dcr: s.extra is Map ? (s.extra as Map).cast<String, dynamic>() : null, id: s.pathParameters['id']!)),
      GoRoute(path: '/approvals/plan/:id', builder: (_, s) => TourPlanReviewScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/expenses', builder: (_, __) => const ExpensesScreen()),
      GoRoute(path: '/expenses/new', builder: (_, __) => const NewExpenseScreen()),
      GoRoute(path: '/leaves', builder: (_, __) => const LeaveScreen()),
      GoRoute(path: '/leaves/new', builder: (_, __) => const NewLeaveScreen()),
      GoRoute(path: '/alerts', builder: (_, __) => const NotificationsScreen()),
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
    final items = navFor(auth is SignedIn ? auth.user.modules : const []);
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
