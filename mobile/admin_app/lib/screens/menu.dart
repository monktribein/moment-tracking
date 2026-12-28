import 'dart:math';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/resource.dart';
import '../ui/widgets.dart';
import 'business.dart';
import 'field.dart';
import 'field_reports.dart';
import 'hr.dart';
import 'maps.dart';
import 'notifications.dart';
import 'orders_summary.dart';
import 'performance.dart';
import 'pharma.dart';
import 'platform.dart';
import 'roles.dart';
import 'structure.dart';
import 'system.dart';

class MenuItem {
  const MenuItem(this.label, this.icon, this.color, this.build);

  final String label;
  final IconData icon;
  final Color color;
  final Widget Function() build;
}

class MenuGroup {
  const MenuGroup(this.title, this.items);

  final String title;
  final List<MenuItem> items;
}

MenuItem _res(Resource Function() resource, [String? label]) {
  final r = resource();
  return MenuItem(label ?? r.title, r.icon, r.color, () => ResourceScreen(resource()));
}

/// Every admin screen the company's modules allow.
List<MenuGroup> adminMenu(Session s) {
  final pharma = s.isPharma;
  final reportKinds = [
    if (s.has('sales')) 'sales',
    if (s.has('orders')) 'purchases',
    if (s.has('service')) 'service',
    if (s.has('hr')) 'hr',
  ];
  final announceRoles = [
    ...employeeRoles(pharma),
    if (s.has('field_tracking')) ...['field_agent', 'field_supervisor', 'lead_executive'],
  ];
  return [
    if (s.has('field_tracking'))
      MenuGroup('Field tracking', [
        _res(() => leadsResource(canAdd: true)),
        _res(fieldStaffResource),
        const MenuItem('Attendance', Icons.event_available_outlined, AppColors.green, FieldAttendanceScreen.new),
        const MenuItem('Live map', Icons.location_on_outlined, AppColors.red, fieldLiveScreen),
        const MenuItem('Field reports', Icons.insert_chart_outlined, AppColors.violet, FieldReportsScreen.new),
        const MenuItem('Regions', Icons.map_outlined, AppColors.blue, RegionsScreen.new),
      ]),
    if (pharma && (s.has('pharma_visits') || s.has('pharma_dcr') || s.has('pharma_tour_plans')))
      MenuGroup('Field work', [
        if (s.has('pharma_visits')) _res(pharmaVisitsResource),
        if (s.has('pharma_dcr')) _res(dcrResource, 'DCR'),
        if (s.has('pharma_tour_plans')) _res(tourPlansResource),
      ]),
    if (pharma && (s.has('pharma_doctors') || s.has('pharma_trade') || s.has('pharma_products')))
      MenuGroup('Doctors & trade', [
        if (s.has('pharma_doctors')) _res(doctorsResource),
        if (s.has('pharma_trade')) _res(chemistsResource),
        if (s.has('pharma_trade')) _res(stockistsResource),
        if (s.has('pharma_products')) _res(pharmaProductsResource, 'Products'),
      ]),
    if (s.has('sales'))
      MenuGroup('Sales', [
        _res(distributorsResource),
        _res(visitsResource, 'Visits'),
        _res(salesLeadsResource),
        _res(followupsResource),
        _res(callsResource),
        MenuItem('Targets', Icons.flag_outlined, AppColors.pink, () => const TargetsScreen()),
      ]),
    if (s.has('orders'))
      MenuGroup('Orders & payments', [
        const MenuItem('Orders summary', Icons.pie_chart_outline, AppColors.blue, OrdersSummaryScreen.new),
        _res(purchasesResource, 'Orders'),
        _res(shipmentsResource),
        _res(awaitingShipmentResource, 'Awaiting shipment'),
        _res(paymentsResource, 'Payments'),
        _res(productsResource),
        if (!s.has('sales')) _res(distributorsResource),
      ]),
    if (s.has('service'))
      MenuGroup('Service', [
        _res(complaintsResource),
        _res(customersResource),
        _res(warrantyResource),
      ]),
    MenuGroup('Team', [
      _res(() => employeesResource(pharma: pharma, canAdd: true)),
      if (s.has('hr')) ...[
        _res(hrAttendanceResource),
        const MenuItem('Live staff', Icons.my_location, AppColors.red, _hrLive),
        const MenuItem('Weekly performance', Icons.trending_up, AppColors.green, PerformanceScreen.new),
        _res(leavesResource),
        _res(holidaysResource),
        _res(expensesResource),
        _res(payrollResource),
        const MenuItem('Payroll rules', Icons.tune, AppColors.violet, PayrollSettingsScreen.new),
      ],
    ]),
    MenuGroup('Administration', [
      const MenuItem('Notifications', Icons.notifications_outlined, AppColors.primary, NotificationsScreen.new),
      MenuItem('Announcements', Icons.campaign_outlined, AppColors.pink, () => ResourceScreen(announcementsResource(announceRoles))),
      if (reportKinds.isNotEmpty) MenuItem('Reports', Icons.bar_chart, AppColors.blue, () => ReportsScreen(kinds: reportKinds)),
      const MenuItem('Roles', Icons.admin_panel_settings_outlined, AppColors.violet, RolesScreen.new),
      const MenuItem('Team structure', Icons.account_tree_outlined, AppColors.blue, StructureScreen.new),
      _res(auditResource),
      const MenuItem('My account', Icons.person_outline, AppColors.primary, AccountScreen.new),
    ]),
  ];
}

Widget _hrLive() => const LiveMapScreen(title: 'Staff on duty', path: '/v1/attendance/live');

List<MenuGroup> platformMenu() => [
      MenuGroup('Platform', [
        _res(companiesResource),
        const MenuItem('My account', Icons.person_outline, AppColors.primary, AccountScreen.new),
      ]),
    ];

/// The "More" tab: every screen as a grid of big, tappable tiles.
class MenuGrid extends StatefulWidget {
  const MenuGrid(this.groups, {super.key});

  final List<MenuGroup> groups;

  @override
  State<MenuGrid> createState() => _MenuGridState();
}

class _MenuGridState extends State<MenuGrid> {
  String _search = '';

  static const _letters = TextStyle(fontSize: 12, fontWeight: FontWeight.w700, height: 1.15);

  @override
  Widget build(BuildContext context) {
    final q = _search.toLowerCase();
    final width = MediaQuery.sizeOf(context).width, columns = width > 600 ? 6 : 3;
    final tile = (width - 32 - 10 * (columns - 1)) / columns;
    return Scaffold(
      appBar: AppBar(title: const Text('All features')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        SearchField(decoration: const InputDecoration(hintText: 'Find a feature', prefixIcon: Icon(Icons.search), isDense: true), onSearch: (text) => setState(() => _search = text)),
        if (!widget.groups.any((g) => g.items.any((i) => '${i.label} ${g.title}'.toLowerCase().contains(q)))) const EmptyState('No feature matches', icon: Icons.search_off),
        for (final g in widget.groups)
          if (g.items.any((i) => '${i.label} ${g.title}'.toLowerCase().contains(q))) ...[
            SectionHeader(g.title),
            GridView(
              // A little higher than wide; with large letters as high as the icon and two lines need.
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: columns, mainAxisExtent: max(tile / 0.98, 68 + 2 * MediaQuery.textScalerOf(context).scale(14)), mainAxisSpacing: 10, crossAxisSpacing: 10),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              children: [
                for (final item in g.items.where((i) => '${i.label} ${g.title}'.toLowerCase().contains(q)))
                  AppCard(
                    margin: EdgeInsets.zero,
                    padding: const EdgeInsets.all(8),
                    onTap: () => push(context, item.build()),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Avatar('', icon: item.icon, color: item.color, size: 42),
                      const SizedBox(height: 8),
                      Text(item.label, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, textScaler: fitWords(context, item.label.split(' '), style: _letters, room: tile - 17), style: _letters),
                    ]),
                  ),
              ],
            ),
          ],
      ]),
    );
  }
}

/// Monthly sales targets against actuals.
class TargetsScreen extends StatefulWidget {
  const TargetsScreen({super.key});

  @override
  State<TargetsScreen> createState() => _TargetsScreenState();
}

class _TargetsScreenState extends State<TargetsScreen> {
  DateTime _month = DateTime.now();
  final _loader = GlobalKey<LoaderState<Map<String, dynamic>>>();

  String get month => '${_month.year}-${_month.month.toString().padLeft(2, '0')}';

  void _shift(int by) => setState(() => _month = DateTime(_month.year, _month.month + by));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Targets')),
        floatingActionButton: FloatingActionButton.extended(
          heroTag: null,
          icon: const Icon(Icons.flag_outlined),
          label: const Text('Set target'),
          onPressed: () async {
            if (await runAction(context, targetAction(month), const {})) await _loader.currentState?.reload();
          },
        ),
        body: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
            Text(monthName(month), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            IconButton(onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right)),
          ]),
          Expanded(
            child: KeyedSubtree(
              key: ValueKey(month),
              child: Loader<Map<String, dynamic>>(
                key: _loader,
                load: () => context.api.getMap('/v1/sales/targets', query: {'month': month}),
                builder: (context, data, _) {
                  final rows = (data['rows'] as List? ?? const []).whereType<Map>().map(Map<String, dynamic>.from).toList();
                  return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 96), children: [
                    if (rows.isEmpty) const EmptyState('No targets for this month', icon: Icons.flag_outlined),
                    for (final r in rows) TargetCard(r),
                  ]);
                },
              ),
            ),
          ),
        ]),
      );
}

class TargetCard extends StatelessWidget {
  const TargetCard(this.row, {super.key});

  final Map<String, dynamic> row;

  Widget _bar(String label, Object? actual, Object? target) {
    final a = (actual as num?) ?? 0, t = (target as num?) ?? 0;
    final done = t > 0 ? (a / t).clamp(0, 1).toDouble() : 0.0;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted))), Text('$a / $t', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))]),
        const SizedBox(height: 4),
        ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: done, minHeight: 7, backgroundColor: AppColors.line, color: done >= 1 ? AppColors.green : AppColors.primary)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Avatar('${row['employeeName'] ?? ''}'),
            const SizedBox(width: 10),
            Expanded(child: Text('${row['employeeName'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800))),
          ]),
          _bar('Units', row['actualUnits'], row['targetUnits']),
          _bar('Amount (₹)', row['actualAmount'], row['targetAmount']),
          _bar('Visits', row['actualVisits'], row['targetVisits']),
          _bar('Leads', row['actualLeads'], row['targetLeads']),
        ]),
      );
}
