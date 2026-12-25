import 'package:flutter/material.dart';

import '../auth/session.dart';
import '../theme/eco_theme.dart';
import '../widgets/eco_widgets.dart';
import 'desk_kinds.dart';
import 'desk_maps.dart';
import 'desk_records.dart';
import 'desk_screens.dart';
import 'desk_widgets.dart';

/// One place of the work desk.
class DeskPlace {
  const DeskPlace(this.key, this.label, this.group, this.icon, this.color, this.build, this.allowed);

  /// Used in the path, after `/desk/`.
  final String key;
  final String label;
  final String group;
  final IconData icon;
  final Color color;
  final Widget Function() build;

  /// The same rule as the server's: the module is on and the person has the permission.
  final bool Function(EcoUser me) allowed;
}

final deskPlaces = <DeskPlace>[
  DeskPlace('expenses', 'Expense claims', 'Approvals', Icons.receipt_long_rounded, EcoColors.violet, () => DeskListScreen(expensesKind), (me) => me.hasModule('hr') && me.can('expenses.approve')),
  DeskPlace('leaves', 'Leave requests', 'Approvals', Icons.beach_access_rounded, EcoColors.orange, () => DeskListScreen(leavesKind), (me) => me.hasModule('hr') && me.can('leaves.approve')),
  DeskPlace('payments', 'Payments to verify', 'Approvals', Icons.verified_rounded, EcoColors.green, () => DeskListScreen(paymentsKind), (me) => me.hasModule('orders') && me.can('payments.verify')),
  DeskPlace('warranty', 'Warranty checks', 'Approvals', Icons.shield_rounded, EcoColors.teal, () => DeskListScreen(warrantyKind), (me) => me.hasModule('service') && me.can('customers.manage')),
  DeskPlace('leads', 'Leads', 'Sales', Icons.trending_up_rounded, EcoColors.violet, () => DeskListScreen(salesLeadsKind), (me) => me.hasModule('sales') && me.can('leads.view')),
  DeskPlace('targets', 'Targets', 'Sales', Icons.flag_rounded, EcoColors.red, () => const TargetsScreen(), (me) => me.hasModule('sales') && me.can('targets.view')),
  DeskPlace('visits', 'Team visits', 'Sales', Icons.place_rounded, EcoColors.blueBright, () => DeskListScreen(teamVisitsKind), (me) => me.hasModule('sales') && me.can('visits.assign')),
  DeskPlace('distributors', 'Distributors', 'Sales', Icons.storefront_rounded, EcoColors.orange, () => DeskListScreen(distributorsKind), (me) => (me.hasModule('sales') || me.hasModule('orders')) && me.can('distributors.manage')),
  DeskPlace('followups', 'Follow-ups', 'Sales', Icons.checklist_rounded, EcoColors.amber, () => DeskListScreen(teamFollowupsKind), (me) => me.hasModule('sales') && me.can('followups.manage')),
  DeskPlace('calls', 'Call log', 'Sales', Icons.phone_in_talk_rounded, EcoColors.green, () => DeskListScreen(callsKind), (me) => me.hasModule('sales') && me.can('calls.log')),
  DeskPlace('orders', 'Orders', 'Orders', Icons.shopping_bag_rounded, EcoColors.blueBright, () => DeskListScreen(ordersKind), (me) => me.hasModule('orders') && me.can('purchases.view')),
  DeskPlace('orders-summary', 'Orders summary', 'Orders', Icons.pie_chart_rounded, EcoColors.teal, () => const OrdersSummaryScreen(), (me) => me.hasModule('orders') && me.can('purchases.view') && (me.role == 'sales_manager' || me.isCustomRole)),
  DeskPlace('customers', 'Customers', 'Service', Icons.people_rounded, EcoColors.blue, () => DeskListScreen(customersKind), (me) => me.hasModule('service') && me.can('customers.manage')),
  DeskPlace('live', 'Live staff', 'People', Icons.my_location_rounded, EcoColors.green, () => const DeskLiveScreen(), (me) => me.hasModule('hr') && me.can('attendance.view')),
  DeskPlace('attendance', 'Staff attendance', 'People', Icons.event_available_rounded, EcoColors.blue, () => DeskListScreen(staffAttendanceKind), (me) => me.hasModule('hr') && me.can('attendance.view')),
  DeskPlace('employees', 'Employees', 'People', Icons.badge_rounded, EcoColors.violet, () => DeskListScreen(employeesKind), (me) => me.can('employees.manage')),
  DeskPlace('holidays', 'Holidays', 'People', Icons.celebration_rounded, EcoColors.orange, () => DeskListScreen(holidaysKind), (me) => me.hasModule('hr') && me.can('holidays.manage')),
  DeskPlace('payroll', 'Payroll', 'People', Icons.account_balance_rounded, EcoColors.teal, () => DeskListScreen(payrollKind), (me) => me.hasModule('hr') && me.can('payroll.manage')),
  DeskPlace('payroll-rules', 'Salary rules', 'People', Icons.rule_rounded, EcoColors.muted, () => const PayrollRulesScreen(), (me) => me.hasModule('hr') && me.can('payroll.manage')),
  DeskPlace('reports', 'Reports', 'Reports', Icons.bar_chart_rounded, EcoColors.blue, () => const ReportsScreen(), (me) => reportsFor(me).isNotEmpty),
];

List<DeskPlace> deskFor(EcoUser me, {Set<String> except = const {}}) => [for (final p in deskPlaces) if (!except.contains(p.key) && p.allowed(me)) p];

/// The screen of the place called [key], or a clear message when it is not for this person.
Widget deskScreen(String key, EcoUser me) {
  for (final p in deskPlaces) {
    if (p.key == key && p.allowed(me)) return p.build();
  }
  return Scaffold(appBar: AppBar(title: const Text('Not available')), body: const EmptyView(text: 'This page is not open for your role', hint: 'Ask your admin if you need it.', icon: Icons.lock_outline));
}

/// All places of the work desk this person may open, grouped, with what is waiting for them.
class DeskScreen extends StatelessWidget {
  const DeskScreen({super.key, required this.me, required this.open, this.except = const {}, this.title = 'Work'});

  final EcoUser me;
  final void Function(String key) open;
  final Set<String> except;
  final String title;

  @override
  Widget build(BuildContext context) {
    final places = deskFor(me, except: except);
    final groups = {for (final p in places) p.group};
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: places.isEmpty
          ? const EmptyView(text: 'Nothing here for your role yet', icon: Icons.work_outline)
          : ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 28), children: [
              for (final g in groups) ...[
                SectionTitle(g),
                Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    for (final (i, p) in places.where((p) => p.group == g).indexed) ...[
                      if (i > 0) const Divider(height: 1, indent: 66, color: EcoColors.border),
                      ListTile(
                        leading: DeskAvatar('', icon: p.icon, color: p.color, size: 40),
                        title: Text(p.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                        trailing: const Icon(Icons.chevron_right, color: EcoColors.muted),
                        onTap: () => open(p.key),
                      ),
                    ],
                  ]),
                ),
              ],
            ]),
    );
  }
}
