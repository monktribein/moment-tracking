import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/resource.dart';
import '../ui/widgets.dart';
import 'business.dart';
import 'field.dart';
import 'hr.dart';
import 'menu.dart';
import 'notifications.dart';
import 'pharma.dart';
import 'system.dart';
import 'team.dart';

/// The numbers of the day. Each block loads on its own, so one failing
/// module never empties the whole screen.
class HomeData {
  Json? leads;
  Json? business;
  Json? pharma;
  final errors = <String>[];

  static Future<HomeData> load(Api api, Session s) async {
    final data = HomeData();
    Future<Json?> safe(String what, Future<Json> Function() f) async {
      try {
        return await f();
      } catch (e) {
        data.errors.add('$what: $e');
        return null;
      }
    }

    await Future.wait([
      if (s.has('field_tracking')) safe('Leads', () => api.getMap('/lead-collection/admin/leads/stats')).then((v) => data.leads = v),
      if (!s.isPharma) safe('Business', () => api.getMap('/v1/dashboard/admin')).then((v) => data.business = v),
      if (s.isPharma) safe('Pharma', () => api.getMap('/v1/pharma/dashboard')).then((v) => data.pharma = v),
    ]);
    return data;
  }
}

int _sum(Object? map) => map is Map ? map.values.fold(0, (a, b) => a + ((b as num?)?.toInt() ?? 0)) : 0;
int _of(Object? map, String key) => map is Map ? ((map[key] as num?)?.toInt() ?? 0) : 0;

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.onApprovals});

  final VoidCallback onApprovals;

  /// What waits for a decision, as one tappable card that opens Approvals.
  List<Widget> _needsAction(Session session, Json? leads, Json? b) {
    final items = <(IconData, String, int, Color)>[
      if (session.has('hr')) (Icons.beach_access_outlined, 'leave', _of(b, 'pendingLeaves'), AppColors.accent),
      if (session.has('orders')) (Icons.account_balance_wallet_outlined, 'payment to verify', _of(b, 'paymentsAwaitingVerification'), AppColors.amber),
      if (session.has('field_tracking')) (Icons.assignment_outlined, 'lead to review', _of(leads, 'pending'), AppColors.primary),
    ].where((i) => i.$3 > 0).toList();
    if (items.isEmpty) return const [];
    final total = items.fold<int>(0, (a, i) => a + i.$3);
    return [
      const SizedBox(height: 14),
      AppCard(
        onTap: onApprovals,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.pending_actions, color: AppColors.amber),
            const SizedBox(width: 8),
            Expanded(child: Text('$total waiting for you', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
            const Text('Review', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700)),
            const Icon(Icons.chevron_right, color: AppColors.primary),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final i in items)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: i.$4.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(i.$1, size: 15, color: i.$4),
                  const SizedBox(width: 5),
                  Text('${i.$3} ${i.$3 == 1 ? i.$2 : i.$2.replaceFirstMapped(RegExp(r'^\w+'), (m) => '${m[0]}s')}', style: TextStyle(color: i.$4, fontWeight: FontWeight.w700, fontSize: 12.5)),
                ]),
              ),
          ]),
        ]),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final session = context.session;
    return Scaffold(
      body: Loader<HomeData>(
        load: () => HomeData.load(context.api, session),
        skeleton: Builder(builder: (context) => ListView(physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.zero, children: [_head(context, session), _shapes()])),
        builder: (context, d, _) => ListView(padding: EdgeInsets.zero, children: [_head(context, session), _numbers(context, session, d)]),
      ),
    );
  }

  Widget _shapes() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 60, 16, 0),
        child: Column(children: [StatGrid.skeleton(4), const SizedBox(height: 46), StatGrid.skeleton(4)]),
      );

  /// Greeting and shortcuts: known from the sign-in, so they never wait.
  Widget _head(BuildContext context, Session session) {
    final hour = DateTime.now().hour;
    final greeting = hour < 12 ? 'Good morning' : (hour < 17 ? 'Good afternoon' : 'Good evening');
    void open(Widget screen) => push(context, screen);
    return Container(
      padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 18, 20, 22),
      decoration: const BoxDecoration(gradient: AppColors.gradient, borderRadius: BorderRadius.vertical(bottom: Radius.circular(28))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(greeting, style: const TextStyle(color: Colors.white70, fontSize: 13)),
              Text(session.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w800)),
            ]),
          ),
          // The key keeps the bell and its count when the numbers replace the grey shapes.
          NotificationBell(key: GlobalObjectKey(session)),
          IconButton(
            onPressed: () => open(const AccountScreen()),
            icon: CircleAvatar(radius: 23, backgroundColor: Colors.white24, child: Text(initials(session.name), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
          ),
        ]),
        const SizedBox(height: 18),
        _QuickActions([
          (Icons.fact_check_outlined, 'Approvals', onApprovals),
          (Icons.campaign_outlined, 'Announce', () => open(ResourceScreen(announcementsResource(employeeRoles(session.isPharma))))),
          if (session.has('field_tracking')) (Icons.location_on_outlined, 'Live map', () => open(fieldLiveScreen())),
          (Icons.badge_outlined, 'Team', () => open(const TeamScreen())),
        ]),
      ]),
    );
  }

  Widget _numbers(BuildContext context, Session session, HomeData d) {
    final leads = d.leads;
    final b = d.business;
    void open(Widget screen) => push(context, screen);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final e in d.errors) AppCard(margin: const EdgeInsets.only(top: 12), child: Text(e, style: const TextStyle(color: AppColors.red, fontSize: 13))),
        ..._needsAction(session, leads, b),
        if (leads != null) ...[
          SectionHeader('Field leads', action: 'View all', onAction: () => open(ResourceScreen(leadsResource()))),
          StatGrid([
            StatCard(label: 'Total leads', value: number(leads['total'] ?? 0), icon: Icons.assignment_outlined, color: AppColors.primary, onTap: () => open(ResourceScreen(leadsResource()))),
            StatCard(label: 'Pending review', value: number(leads['pending'] ?? 0), icon: Icons.hourglass_top, color: AppColors.amber, onTap: () => open(ResourceScreen(leadsResource(status: 'pending')))),
            StatCard(label: 'Dispatched', value: number(leads['converted'] ?? 0), icon: Icons.celebration_outlined, color: AppColors.green, onTap: () => open(ResourceScreen(leadsResource(status: 'converted')))),
            StatCard(label: 'New this week', value: number(leads['capturedLast7Days'] ?? 0), icon: Icons.trending_up, color: AppColors.accent),
          ]),
        ],
        if (b != null) ...[
          const SectionHeader('Today'),
          StatGrid([
            if (session.has('hr')) StatCard(label: 'Present today', value: '${b['presentToday'] ?? 0}/${b['employees'] ?? 0}', icon: Icons.how_to_reg, color: AppColors.green, onTap: () => open(ResourceScreen(hrAttendanceResource()))),
            if (session.has('sales')) StatCard(label: 'Visits today', value: '${b['visitsToday'] ?? 0}', icon: Icons.place_outlined, color: AppColors.blue, onTap: () => open(ResourceScreen(visitsResource()))),
            if (session.has('orders')) StatCard(label: 'Payments to verify', value: '${b['paymentsAwaitingVerification'] ?? 0}', icon: Icons.account_balance_wallet_outlined, color: AppColors.amber, onTap: () => open(ResourceScreen(paymentsResource()))),
            if (session.has('service')) StatCard(label: 'Open complaints', value: '${_sum(b['complaints']) - _of(b['complaints'], 'closed') - _of(b['complaints'], 'cancelled')}', icon: Icons.build_circle_outlined, color: AppColors.red, onTap: () => open(ResourceScreen(complaintsResource()))),
            if (session.has('hr')) StatCard(label: 'Pending leaves', value: '${b['pendingLeaves'] ?? 0}', icon: Icons.beach_access_outlined, color: AppColors.accent, onTap: () => open(ResourceScreen(leavesResource()))),
            if (session.has('sales')) StatCard(label: 'Overdue follow-ups', value: '${b['overdueFollowups'] ?? 0}', icon: Icons.alarm, color: AppColors.pink, onTap: () => open(ResourceScreen(followupsResource()))),
            if (session.has('sales') || session.has('orders')) StatCard(label: 'Distributors', value: '${b['distributors'] ?? 0}', icon: Icons.storefront_outlined, color: AppColors.violet, onTap: () => open(ResourceScreen(distributorsResource()))),
            if (session.has('service')) StatCard(label: 'Customers', value: '${b['customers'] ?? 0}', icon: Icons.people_outline, color: AppColors.primary, onTap: () => open(ResourceScreen(customersResource()))),
          ]),
          if (session.has('orders') && b['purchaseRequests'] is Map && (b['purchaseRequests'] as Map).isNotEmpty) ...[
            const SectionHeader('Orders by status'),
            BarsCard({for (final e in (b['purchaseRequests'] as Map).entries) words(e.key): (e.value as num).toInt()}),
          ],
          if (session.has('orders') && b['trend'] is List && (b['trend'] as List).isNotEmpty) ...[
            const SectionHeader('Orders, month by month'),
            BarsCard({for (final t in (b['trend'] as List).whereType<Map>()) '${t['month']}': (t['requests'] as num?)?.toInt() ?? 0}),
          ],
          if (session.has('sales') && b['topDistributors'] is List && (b['topDistributors'] as List).isNotEmpty) ...[
            const SectionHeader('Top distributors (units)'),
            BarsCard({for (final t in (b['topDistributors'] as List).whereType<Map>()) '${t['firmName']}': (t['units'] as num?)?.toInt() ?? 0}),
          ],
        ],
        if (d.pharma != null) ...[
          SectionHeader('Pharma today', action: session.has('pharma_dcr') ? 'DCRs' : null, onAction: () => open(ResourceScreen(dcrResource()))),
          ...detailSections(context, d.pharma!, title: 'Overview'),
        ],
        const SectionHeader('Shortcuts'),
        for (final g in adminMenu(session).take(2))
          for (final item in g.items.take(3))
            AppCard(
              onTap: () => open(item.build()),
              child: Row(children: [
                Avatar('', icon: item.icon, color: item.color, size: 38),
                const SizedBox(width: 12),
                Expanded(child: Text(item.label, style: const TextStyle(fontWeight: FontWeight.w700))),
                const Icon(Icons.chevron_right, color: AppColors.muted),
              ]),
            ),
      ]),
    );
  }
}

/// The shortcuts in the head, side by side. Large letters grow only as far as the names keep a gap between them.
class _QuickActions extends StatelessWidget {
  const _QuickActions(this.actions);

  final List<(IconData, String, VoidCallback)> actions;

  static const _letters = TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final scaler = fitWords(context, [for (final a in actions) a.$2], style: _letters, room: box.maxWidth / actions.length - 10);
        return Row(children: [
          for (final (icon, label, onTap) in actions)
            Expanded(
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(16),
                child: Column(children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(18)),
                    child: Icon(icon, color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  Text(label, textScaler: scaler, style: _letters),
                ]),
              ),
            ),
        ]);
      });
}

/// Simple horizontal bars: readable on a narrow screen, unlike a web chart.
class BarsCard extends StatelessWidget {
  const BarsCard(this.values, {super.key});

  final Map<String, int> values;

  @override
  Widget build(BuildContext context) {
    final max = values.values.fold(1, (a, b) => b > a ? b : a);
    return AppCard(
      child: Column(children: [
        for (final e in values.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              SizedBox(width: 104, child: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.muted))),
              Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: e.value / max, minHeight: 10, backgroundColor: AppColors.bg))),
              SizedBox(width: 40, child: Text('${e.value}', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5))),
            ]),
          ),
      ]),
    );
  }
}
