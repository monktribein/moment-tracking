import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../tracking/route_tracker.dart';

const roleNames = {
  'field_sales': 'Field Sales Executive',
  'tele_sales': 'Tele-Sales Executive',
  'sales_manager': 'Sales Manager',
  'field_support': 'Field Support Executive',
  'support_manager': 'Support Manager',
  'hr': 'HR',
  'logistics': 'Logistics Executive',
};

/// Home (design: 08 field sales app / 11 field support app): greeting, today's figures, icon tiles.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (auth is! SignedIn) return const SizedBox.shrink();
    final user = auth.user;
    final api = ref.read(apiClientProvider);
    // The platform owner switches modules on and off per company; the server refuses the rest.
    final hr = user.hasModule('hr');
    final orders = user.hasModule('orders');
    final sales = (user.role == 'field_sales' || user.role == 'tele_sales') && user.hasModule('sales');
    final support = user.role == 'field_support' && user.hasModule('service');
    final logistics = user.role == 'logistics' && orders;
    final salesBoss = user.role == 'sales_manager' && user.hasModule('sales');
    final supportBoss = user.role == 'support_manager' && user.hasModule('service');

    Future<Map<String, dynamic>> load() async {
      final out = <String, dynamic>{};
      if (hr) out['today'] = await api.get('/v1/attendance/today');
      if (sales) out['dash'] = await api.get('/v1/dashboard/tele-sales');
      if (support) {
        final all = await api.page('/v1/complaints', query: {'limit': 1});
        final progress = await api.page('/v1/complaints', query: {'limit': 1, 'status': 'in_progress'});
        final today = await api.page('/v1/complaints', query: {'limit': 1, 'scheduledDate': todayIst()});
        final done = await api.page('/v1/complaints', query: {'limit': 1, 'status': 'closed'});
        out['tickets'] = {'all': all.total, 'progress': progress.total, 'today': today.total, 'done': done.total};
      }
      if (logistics) out['ship'] = await api.get('/v1/logistics/summary');
      if (salesBoss) out['boss'] = await api.get('/v1/dashboard/sales-manager');
      if (supportBoss) out['boss'] = await api.get('/v1/dashboard/support-manager');
      final notes = await api.page('/v1/notifications', query: {'limit': 1});
      out['unread'] = notes.extra['unread'] ?? 0;
      return out;
    }

    return Scaffold(
      body: SafeArea(
        child: Loader<Map<String, dynamic>>(
          load: load,
          builder: (context, d, reload) {
            final today = d['today'] as Map?;
            final dash = (d['dash'] as Map?) ?? {};
            final t = (d['tickets'] as Map?) ?? {};
            final ship = (d['ship'] as Map?) ?? {};
            final boss = (d['boss'] as Map?) ?? {};
            return ListView(children: [
              GreetingHeader(
                name: user.name,
                subtitle: roleNames[user.role] ?? words(user.role),
                trailing: IconButton(
                  onPressed: () => context.push('/alerts'),
                  icon: Badge(isLabelVisible: (d['unread'] as num? ?? 0) > 0, label: Text('${d['unread']}'), child: const Icon(Icons.notifications_outlined, color: Colors.white, size: 28)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (hr) _TodayCard(today: today, tracker: ref.read(routeTrackerProvider), onTap: () => context.go('/attendance')),
                  if (sales)
                    GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), childAspectRatio: 1.8, mainAxisSpacing: 4, crossAxisSpacing: 8, children: [
                      StatTile(label: 'My distributors', value: '${dash['assignedDistributors'] ?? 0}', icon: Icons.groups_outlined, color: EcoColors.blue, onTap: () => context.push('/distributors')),
                      StatTile(label: "Today's visits", value: '${dash['visitsToday'] ?? 0}', icon: Icons.location_on_outlined, color: EcoColors.green, onTap: () => context.go('/visits')),
                      StatTile(label: 'Follow-ups due', value: '${dash['followupsDueToday'] ?? 0}', icon: Icons.event_note_outlined, color: EcoColors.violet, onTap: () => context.push('/followups')),
                      StatTile(label: 'Sales Dialer', value: '${dash['callsLast7Days'] ?? 0} calls', icon: Icons.phone_in_talk_outlined, color: EcoColors.orange, onTap: () => context.push('/dialer')),
                    ]),
                  if (logistics)
                    GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), childAspectRatio: 1.8, mainAxisSpacing: 4, crossAxisSpacing: 8, children: [
                      StatTile(label: 'To dispatch', value: '${ship['pending'] ?? 0}', icon: Icons.inventory_2_outlined, color: EcoColors.orange, onTap: () => context.go('/shipments')),
                      StatTile(label: 'On the way', value: '${ship['dispatched'] ?? 0}', icon: Icons.local_shipping_outlined, color: EcoColors.blue, onTap: () => context.go('/shipments')),
                      StatTile(label: 'Overdue', value: '${ship['overdue'] ?? 0}', icon: Icons.warning_amber_rounded, color: EcoColors.red, onTap: () => context.go('/shipments')),
                      StatTile(label: 'Delivered today', value: '${ship['deliveredToday'] ?? 0}', icon: Icons.verified_outlined, color: EcoColors.green, onTap: () => context.go('/shipments')),
                    ]),
                  if (salesBoss) ...[
                    GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), childAspectRatio: 1.8, mainAxisSpacing: 4, crossAxisSpacing: 8, children: [
                      StatTile(label: "Today's visits", value: '${boss['visitsToday'] ?? 0}', icon: Icons.location_on_outlined, color: EcoColors.green),
                      StatTile(label: 'Overdue follow-ups', value: '${boss['overdueFollowups'] ?? 0}', icon: Icons.warning_amber_rounded, color: EcoColors.red),
                      StatTile(label: 'Orders to review', value: '${boss['purchaseRequestsToReview'] ?? 0}', icon: Icons.receipt_long_outlined, color: EcoColors.orange),
                      StatTile(label: 'Calls (7 days)', value: '${boss['callsLast7Days'] ?? 0}', icon: Icons.call_outlined, color: EcoColors.blue),
                    ]),
                    _TeamBoard(title: 'My sales team', rows: [
                      for (final m in (boss['team'] as List? ?? const []).whereType<Map>())
                        (name: '${m['name'] ?? ''}', line: '${m['distributors'] ?? 0} distributors · ${m['visitsLast7Days'] ?? 0} visits this week', alert: (m['overdueFollowups'] as num? ?? 0) > 0 ? '${m['overdueFollowups']} overdue' : null, onTap: null),
                    ]),
                  ],
                  if (supportBoss) ...[
                    GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), childAspectRatio: 1.8, mainAxisSpacing: 4, crossAxisSpacing: 8, children: [
                      StatTile(label: 'Waiting for an engineer', value: '${boss['awaitingAssignment'] ?? 0}', icon: Icons.assignment_late_outlined, color: EcoColors.orange, onTap: () => context.go('/tickets')),
                      StatTile(label: 'Reopened', value: '${boss['reopenedEver'] ?? 0}', icon: Icons.replay, color: EcoColors.red),
                      StatTile(label: 'Closed (7 days)', value: '${boss['closedLast7Days'] ?? 0}', icon: Icons.check_circle_outline, color: EcoColors.green),
                    ]),
                    _TeamBoard(title: 'My engineers', rows: [
                      for (final m in (boss['engineers'] as List? ?? const []).whereType<Map>())
                        (name: '${m['name'] ?? ''}', line: '${m['activeJobs'] ?? 0} active jobs · ${m['reportsLast30Days'] ?? 0} reports in 30 days', alert: null, onTap: m['engineerId'] == null ? null : () => context.push('/engineer-jobs/${m['engineerId']}?name=${Uri.encodeQueryComponent('${m['name'] ?? ''}')}')),
                    ]),
                  ],
                  if (support)
                    GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), childAspectRatio: 1.8, mainAxisSpacing: 4, crossAxisSpacing: 8, children: [
                      StatTile(label: 'Assigned', value: '${t['all'] ?? 0}', icon: Icons.assignment_outlined, color: EcoColors.blue, onTap: () => context.go('/tickets')),
                      StatTile(label: 'In progress', value: '${t['progress'] ?? 0}', icon: Icons.build_outlined, color: EcoColors.orange, onTap: () => context.go('/tickets')),
                      StatTile(label: 'Today', value: '${t['today'] ?? 0}', icon: Icons.today_outlined, color: EcoColors.violet, onTap: () => context.go('/tickets')),
                      StatTile(label: 'Completed', value: '${t['done'] ?? 0}', icon: Icons.check_circle_outline, color: EcoColors.green, onTap: () => context.push('/tickets-done')),
                    ]),
                  const SizedBox(height: 6),
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.95,
                    children: [
                      if (sales) ...[
                        IconTile(icon: Icons.groups_rounded, label: 'My Distributors', color: EcoColors.blue, onTap: () => context.push('/distributors')),
                        IconTile(icon: Icons.location_on_rounded, label: 'Field Visit', color: EcoColors.green, onTap: () => context.go('/visits')),
                        IconTile(icon: Icons.event_note_rounded, label: 'Follow-ups', color: EcoColors.violet, onTap: () => context.push('/followups')),
                        if (orders) ...[
                          IconTile(icon: Icons.shopping_cart_rounded, label: 'Order Request', color: EcoColors.blueBright, onTap: () => context.push('/requests/new')),
                          IconTile(icon: Icons.receipt_long_rounded, label: 'My Orders', color: EcoColors.teal, onTap: () => context.go('/requests')),
                        ],
                      ],
                      if (logistics) IconTile(icon: Icons.local_shipping_rounded, label: 'Shipments', color: EcoColors.blue, onTap: () => context.go('/shipments')),
                      if (support) ...[
                        IconTile(icon: Icons.confirmation_number_rounded, label: 'My Tickets', color: EcoColors.blue, onTap: () => context.go('/tickets')),
                        IconTile(icon: Icons.build_rounded, label: 'Service Visit', color: EcoColors.orange, onTap: () => context.go('/tickets')),
                        IconTile(icon: Icons.task_alt_rounded, label: 'Completed', color: EcoColors.green, onTap: () => context.push('/tickets-done')),
                      ],
                      if (hr) ...[
                        IconTile(icon: Icons.event_available_rounded, label: 'Attendance', color: EcoColors.blue, onTap: () => context.go('/attendance')),
                        IconTile(icon: Icons.account_balance_wallet_rounded, label: 'Expenses', color: EcoColors.violet, onTap: () => context.push('/expenses')),
                        IconTile(icon: Icons.beach_access_rounded, label: 'Leave', color: EcoColors.orange, onTap: () => context.push('/leaves')),
                        IconTile(icon: Icons.receipt_long_rounded, label: 'Payslips', color: EcoColors.teal, onTap: () => context.push('/payslips')),
                      ],
                      IconTile(icon: Icons.notifications_rounded, label: 'Notifications', color: EcoColors.red, badge: (d['unread'] as num?)?.toInt(), onTap: () => context.push('/alerts')),
                    ],
                  ),
                ]),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

/// A manager's people with one line of figures each.
class _TeamBoard extends StatelessWidget {
  const _TeamBoard({required this.title, required this.rows});

  final String title;
  final List<({String name, String line, String? alert, VoidCallback? onTap})> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        for (final r in rows)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: CircleAvatar(child: Text(r.name.isEmpty ? '?' : r.name[0].toUpperCase())),
              title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(r.line),
              onTap: r.onTap,
              trailing: r.alert != null ? Text(r.alert!, style: const TextStyle(color: EcoColors.red, fontWeight: FontWeight.w700, fontSize: 12)) : (r.onTap != null ? const Icon(Icons.chevron_right) : null),
            ),
          ),
      ]),
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({required this.today, required this.tracker, required this.onTap});

  final Map? today;
  final RouteTracker tracker;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final checkIn = today?['checkInTime'];
    final checkOut = today?['checkOutTime'];
    final checkedIn = today?['checkedIn'] == true;
    final done = checkedIn && checkOut != null;
    return EcoCard(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.today_rounded, size: 18, color: EcoColors.muted),
          const SizedBox(width: 6),
          const Text("Today's attendance", style: TextStyle(fontWeight: FontWeight.w700, color: EcoColors.muted)),
          const Spacer(),
          StatusChip(done ? 'checked_out' : (checkedIn ? 'checked_in' : 'pending'), label: done ? 'Checked out' : (checkedIn ? 'Checked in' : 'Not checked in')),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: _PunchTime(label: 'Check-in', time: checkedIn ? inTime(checkIn) : '--:--', icon: Icons.login_rounded, color: EcoColors.green)),
          Container(width: 1, height: 40, color: EcoColors.border),
          Expanded(child: _PunchTime(label: 'Check-out', time: checkOut != null ? inTime(checkOut) : '--:--', icon: Icons.logout_rounded, color: EcoColors.orange)),
        ]),
        if (checkedIn && checkOut == null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: ListenableBuilder(
              listenable: tracker,
              builder: (context, _) {
                final ok = tracker.isRecording && tracker.problem == null;
                return Row(children: [
                  Icon(ok ? Icons.route : Icons.warning_amber_rounded, size: 16, color: ok ? EcoColors.green : EcoColors.amber),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      ok ? 'Route recording on' : 'Route recording paused: open Attendance',
                      style: TextStyle(color: ok ? EcoColors.green : EcoColors.amber, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ]);
              },
            ),
          ),
        if (!done) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 44,
            child: ElevatedButton.icon(
              onPressed: onTap,
              style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
              icon: Icon(checkedIn ? Icons.logout_rounded : Icons.login_rounded, size: 20),
              label: Text(checkedIn ? 'Go to check-out' : 'Go to check-in'),
            ),
          ),
        ],
      ]),
    );
  }
}

class _PunchTime extends StatelessWidget {
  const _PunchTime({required this.label, required this.time, required this.icon, required this.color});

  final String label;
  final String time;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
          Text(time, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        ]),
      ]);
}
