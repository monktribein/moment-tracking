import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/auth_service.dart';
import '../../services/notification_service.dart';
import '../../theme/app_theme.dart';
import '../supervisor/team_screen.dart';
import 'field_notifications_screen.dart';
import 'field_shift_screen.dart';
import 'field_leads_screen.dart';
import 'field_profile_screen.dart';

class FieldShell extends StatefulWidget {
  const FieldShell({super.key});

  @override
  State<FieldShell> createState() => _FieldShellState();
}

class _FieldShellState extends State<FieldShell> {
  /// Supervisors get their team as a fifth tab, shown first.
  late final bool _supervisor = context.read<AuthService?>()?.session?.isSupervisor ?? false;
  late int _currentIndex = _supervisor ? _teamTab : 0;
  static const _teamTab = 4;

  /// Bumped to rebuild a tab with fresh data (tabs stay alive in the stack).
  int _leadsVersion = 0;
  int _profileVersion = 0;
  int _notificationsVersion = 0;

  @override
  void initState() {
    super.initState();
    NotificationService.instance.shellTabRequest.addListener(_onTabRequest);
    NotificationService.instance.leadsChanged.addListener(_onLeadsChanged);
  }

  @override
  void dispose() {
    NotificationService.instance.shellTabRequest.removeListener(_onTabRequest);
    NotificationService.instance.leadsChanged.removeListener(_onLeadsChanged);
    super.dispose();
  }

  void _onLeadsChanged() => setState(() => _leadsVersion++);

  /// A notification asked to show a tab (e.g. the attendance reminder -> Shift).
  void _onTabRequest() {
    final tab = NotificationService.instance.shellTabRequest.value;
    if (tab == null) return;
    NotificationService.instance.shellTabRequest.value = null;
    if (tab >= 0 && tab < 4) _goToTab(tab);
  }

  void _goToTab(int index) {
    setState(() {
      // Profile shows today's check-in/out: fetch it again each time it opens.
      if (index == 2 && _currentIndex != 2) _profileVersion++;
      // The history is reloaded (and the unread count refreshed) when opened.
      if (index == 3 && _currentIndex != 3) _notificationsVersion++;
      _currentIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      FieldShiftScreen(
        onNavigateToLeads: () => _goToTab(1),
        onNavigateToProfile: () => _goToTab(2),
        // A lead captured from the Shift tab must show up in My Leads.
        onLeadCaptured: () => setState(() => _leadsVersion++),
      ),
      FieldLeadsScreen(key: ValueKey('leads-$_leadsVersion')),
      FieldProfileScreen(
        key: ValueKey('profile-$_profileVersion'),
        onNavigateToLeads: () => _goToTab(1),
        onLeadChanged: () => setState(() => _leadsVersion++),
      ),
      FieldNotificationsScreen(
        key: ValueKey('notifications-$_notificationsVersion'),
      ),
      if (_supervisor) TeamScreen(onOpenLeads: () => _goToTab(1)),
    ];
    // The bar shows the team first; the other tabs keep their numbers for notifications.
    final order = [if (_supervisor) _teamTab, 0, 1, 2, 3];

    return Scaffold(
      body: FadeTabs(index: _currentIndex, count: screens.length, builder: (i) => screens[i]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: order.indexOf(_currentIndex),
        onDestinationSelected: (i) => _goToTab(order[i]),
        backgroundColor: Colors.white,
        elevation: 4,
        indicatorColor: AppColors.primaryLight,
        destinations: [
          if (_supervisor)
            const NavigationDestination(
              icon: Icon(Icons.groups_outlined),
              selectedIcon: Icon(Icons.groups, color: AppColors.primary),
              label: 'Team',
            ),
          const NavigationDestination(
            icon: Icon(Icons.speed_outlined),
            selectedIcon: Icon(Icons.speed, color: AppColors.primary),
            label: 'Shift',
          ),
          NavigationDestination(
            icon: const Icon(Icons.assignment_outlined),
            selectedIcon: const Icon(Icons.assignment, color: AppColors.primary),
            label: _supervisor ? 'Leads' : 'My Leads',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person, color: AppColors.primary),
            label: 'Profile',
          ),
          const NavigationDestination(
            icon: _UnreadBadge(child: Icon(Icons.notifications_outlined)),
            selectedIcon: _UnreadBadge(
              child: Icon(Icons.notifications, color: AppColors.primary),
            ),
            label: 'Alerts',
          ),
        ],
      ),
    );
  }
}

/// The bell with the agent's unread count (hidden at zero, "99+" above 99).
class _UnreadBadge extends StatelessWidget {
  final Widget child;
  const _UnreadBadge({required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: NotificationService.instance.unread,
      builder: (context, unread, _) => Badge(
        isLabelVisible: unread > 0,
        label: Text(unread > 99 ? '99+' : '$unread'),
        child: child,
      ),
    );
  }
}
