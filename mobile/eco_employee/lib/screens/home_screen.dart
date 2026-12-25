import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../router.dart' show deskHidden;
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
    final hrBoss = user.role == 'hr' && hr;

    Future<Map<String, dynamic>> load() async {
      final out = <String, dynamic>{};
      Object? failed;
      // One part the server refuses (a module switched off a moment ago) must not hide the rest.
      Future<void> part(String key, Future<dynamic> Function() get) async {
        try {
          out[key] = await get();
        } catch (e) {
          if (e is ApiException && e.offline) rethrow;
          failed = e;
        }
      }

      Future<int> count(Map<String, dynamic> query) async => (await api.page('/v1/complaints', query: {'limit': 1, ...query})).total;
      await Future.wait([
        if (hr) part('today', () => api.get('/v1/attendance/today')),
        if (sales) part('dash', () => api.get('/v1/dashboard/tele-sales')),
        if (support)
          part('tickets', () async {
            final n = await Future.wait([count({}), count({'status': 'in_progress'}), count({'scheduledDate': todayIst()}), count({'status': 'closed'})]);
            return {'all': n[0], 'progress': n[1], 'today': n[2], 'done': n[3]};
          }),
        if (logistics) part('ship', () => api.get('/v1/logistics/summary')),
        if (salesBoss) part('boss', () => api.get('/v1/dashboard/sales-manager')),
        if (supportBoss) part('boss', () => api.get('/v1/dashboard/support-manager')),
        if (hrBoss) part('boss', () => api.get('/v1/dashboard/hr')),
        part('unread', () async => (await api.page('/v1/notifications', query: {'limit': 1})).extra['unread'] ?? 0),
      ]);
      if (out.isEmpty && failed != null) throw failed!;
      return out;
    }

    // Office roles start from their work; field staff from their own day.
    final desk = sales || support || logistics ? const <DeskPlace>[] : deskFor(user, except: deskHidden(user)).where((p) => p.key != 'payroll-rules').toList();

    return Scaffold(
      body: SafeArea(
        child: Loader<Map<String, dynamic>>(
          load: load,
          builder: (context, d, reload) {
            final today = d['today'] as Map?;
            final dash = (d['dash'] as Map?) ?? {};
            final t = (d['tickets'] as Map?) ?? {};
            final ship = (d['ship'] as Map?) ?? {};
            final boss = d['boss'] is Map ? Map<String, dynamic>.from(d['boss'] as Map) : null;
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
                    DeskStats([
                      StatTile(label: 'My distributors', value: '${dash['assignedDistributors'] ?? 0}', icon: Icons.groups_outlined, color: EcoColors.blue, onTap: () => context.push('/distributors')),
                      StatTile(label: "Today's visits", value: '${dash['visitsToday'] ?? 0}', icon: Icons.location_on_outlined, color: EcoColors.green, onTap: () => context.go('/visits')),
                      StatTile(label: 'Follow-ups due', value: '${dash['followupsDueToday'] ?? 0}', icon: Icons.event_note_outlined, color: EcoColors.violet, onTap: () => context.push('/followups')),
                      StatTile(label: 'Calls (7 days)', value: '${dash['callsLast7Days'] ?? 0}', icon: Icons.call_outlined, color: EcoColors.orange, onTap: () => context.push('/desk/calls')),
                    ]),
                  if (logistics)
                    DeskStats([
                      StatTile(label: 'To dispatch', value: '${ship['pending'] ?? 0}', icon: Icons.inventory_2_outlined, color: EcoColors.orange, onTap: () => context.go('/shipments')),
                      StatTile(label: 'On the way', value: '${ship['dispatched'] ?? 0}', icon: Icons.local_shipping_outlined, color: EcoColors.blue, onTap: () => context.go('/shipments')),
                      StatTile(label: 'Overdue', value: '${ship['overdue'] ?? 0}', icon: Icons.warning_amber_rounded, color: EcoColors.red, onTap: () => context.go('/shipments')),
                      StatTile(label: 'Delivered today', value: '${ship['deliveredToday'] ?? 0}', icon: Icons.verified_outlined, color: EcoColors.green, onTap: () => context.go('/shipments')),
                    ]),
                  if (desk.isNotEmpty) ...[
                    SectionTitle('Work', action: desk.length > 6 ? TextButton(onPressed: () => context.go('/work'), child: const Text('View all')) : null),
                    _Tiles([for (final p in desk.take(6)) IconTile(icon: p.icon, label: p.label, color: p.color, badge: _waiting(p.key, boss), onTap: () => context.push('/desk/${p.key}').then((_) => reload()))]),
                    const SizedBox(height: 12),
                  ],
                  if (salesBoss && boss != null) SalesManagerBoard(boss, orders: orders),
                  if (hrBoss && boss != null) HrBoard(boss),
                  if (supportBoss && boss != null)
                    SupportBoard(
                      boss,
                      onComplaints: () => context.go('/tickets'),
                      onComplaint: (id) => context.push('/tickets/$id'),
                      onEngineer: (id, name) => context.push('/engineer-jobs/$id?name=${Uri.encodeQueryComponent(name)}'),
                    ),
                  if (support)
                    DeskStats([
                      StatTile(label: 'Assigned', value: '${t['all'] ?? 0}', icon: Icons.assignment_outlined, color: EcoColors.blue, onTap: () => context.go('/tickets')),
                      StatTile(label: 'In progress', value: '${t['progress'] ?? 0}', icon: Icons.build_outlined, color: EcoColors.orange, onTap: () => context.go('/tickets')),
                      StatTile(label: 'Today', value: '${t['today'] ?? 0}', icon: Icons.today_outlined, color: EcoColors.violet, onTap: () => context.go('/tickets')),
                      StatTile(label: 'Completed', value: '${t['done'] ?? 0}', icon: Icons.check_circle_outline, color: EcoColors.green, onTap: () => context.push('/tickets-done')),
                    ]),
                  SectionTitle(desk.isEmpty ? 'Quick actions' : 'My own'),
                  _Tiles([
                      if (sales) ...[
                        IconTile(icon: Icons.groups_rounded, label: 'My Distributors', color: EcoColors.blue, onTap: () => context.push('/distributors')),
                        IconTile(icon: Icons.location_on_rounded, label: 'Field Visit', color: EcoColors.green, onTap: () => context.go('/visits')),
                        IconTile(icon: Icons.event_note_rounded, label: 'Follow-ups', color: EcoColors.violet, onTap: () => context.push('/followups')),
                        if (orders) ...[
                          IconTile(icon: Icons.shopping_cart_rounded, label: 'Order Request', color: EcoColors.blueBright, onTap: () => context.push('/requests/new')),
                          IconTile(icon: Icons.receipt_long_rounded, label: 'My Orders', color: EcoColors.teal, onTap: () => context.go('/requests')),
                        ],
                        if (user.can('leads.view')) IconTile(icon: Icons.trending_up_rounded, label: 'Leads', color: EcoColors.amber, onTap: () => context.push('/desk/leads')),
                        if (user.can('targets.view')) IconTile(icon: Icons.flag_rounded, label: 'My Targets', color: EcoColors.red, onTap: () => context.push('/desk/targets')),
                        if (user.can('calls.log')) IconTile(icon: Icons.phone_in_talk_rounded, label: 'Call Log', color: EcoColors.green, onTap: () => context.push('/desk/calls')),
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
                  ]),
                ]),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

/// How many are waiting, on the tile of the place where they are decided.
int? _waiting(String key, Map<String, dynamic>? boss) => switch (key) {
      'expenses' => (boss?['expensesAwaitingApproval'] as num?)?.toInt(),
      'leaves' => (boss?['pendingLeaves'] as num?)?.toInt(),
      _ => null,
    };

class _Tiles extends StatelessWidget {
  const _Tiles(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => GridView.count(
        crossAxisCount: MediaQuery.sizeOf(context).width > 620 ? 6 : 3,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.95,
        children: children,
      );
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
