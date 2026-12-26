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
/// A manager's or office role's approvals and team screens are in Work.
List<EcoTab> navFor(EcoUser me) {
  final modules = me.modules;
  final field = modules.contains(PharmaModule.dcr) && me.can('dcr.submit');
  return [
    (path: '/', label: 'Home', icon: Icons.home_rounded),
    if (modules.contains(PharmaModule.visits) && me.can('pharma_visits.view')) (path: '/visits', label: 'Visits', icon: Icons.location_on_outlined),
    if (modules.contains(PharmaModule.doctors) && me.can('doctors.view') && deskFor(me).isEmpty) (path: '/doctors', label: 'Doctors', icon: Icons.medical_services_outlined),
    if (field) (path: '/dcr', label: 'DCR', icon: Icons.fact_check_outlined),
    if (deskFor(me).isNotEmpty) (path: '/work', label: 'Work', icon: Icons.work_outline_rounded),
    if (!field && modules.contains(PharmaModule.hr)) (path: '/attendance', label: 'Attendance', icon: Icons.event_available_outlined),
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
      ecoTabs(
        tabs: navFor,
        pages: {
          '/': (_) => const PharmaHomeScreen(),
          '/visits': (_) => const VisitsScreen(),
          '/doctors': (_) => const PartiesScreen(kind: PartyKind.doctor),
          '/dcr': (_) => const DcrDayScreen(),
          '/attendance': (_) => const AttendanceScreen(),
          '/work': (context) => DeskScreen(me: context.ecoUser, open: (key) => context.push('/desk/$key')),
          '/profile': (_) => const ProfileScreen(),
        },
      ),
      GoRoute(path: '/desk/:key', builder: (context, s) => deskScreen(s.pathParameters['key']!, context.ecoUser)),
      GoRoute(path: '/payslips', builder: (context, __) => PayslipsScreen(employeeId: context.ecoUser.employeeId)),
      GoRoute(path: '/doctors-page', builder: (_, __) => const PartiesScreen(kind: PartyKind.doctor)),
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
      GoRoute(path: '/expenses', builder: (context, __) => ExpensesScreen(employeeId: context.ecoUser.employeeId)),
      GoRoute(path: '/expenses/new', builder: (_, __) => const NewExpenseScreen()),
      GoRoute(path: '/leaves', builder: (context, __) => LeaveScreen(employeeId: context.ecoUser.employeeId)),
      GoRoute(path: '/leaves/new', builder: (_, __) => const NewLeaveScreen()),
      GoRoute(path: '/alerts', builder: (_, __) => const NotificationsScreen()),
    ],
  );
});
