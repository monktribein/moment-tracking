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

/// What this person's home shows. The platform owner switches modules on and off per company; the server
/// refuses the rest.
typedef _Parts = ({bool hr, bool orders, bool sales, bool support, bool logistics, bool salesBoss, bool supportBoss, bool hrBoss});

_Parts _partsOf(EcoUser me) {
  final hr = me.hasModule('hr'), orders = me.hasModule('orders');
  return (
    hr: hr,
    orders: orders,
    sales: (me.role == 'field_sales' || me.role == 'tele_sales') && me.hasModule('sales'),
    support: me.role == 'field_support' && me.hasModule('service'),
    logistics: me.role == 'logistics' && orders,
    salesBoss: me.role == 'sales_manager' && me.hasModule('sales'),
    supportBoss: me.role == 'support_manager' && me.hasModule('service'),
    hrBoss: me.role == 'hr' && hr,
  );
}

/// Home (design: 08 field sales app / 11 field support app): greeting, today's figures, icon tiles.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  /// The figures by part. One the server refuses (a module switched off a moment ago) is left out and does
  /// not hide the rest.
  static Future<Map<String, dynamic>> _load(ApiClient api, _Parts has) async {
    final out = <String, dynamic>{};
    Object? failed;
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
      if (has.hr) part('today', () => api.get('/v1/attendance/today')),
      if (has.sales) part('dash', () => api.get('/v1/dashboard/tele-sales')),
      if (has.support)
        part('tickets', () async {
          final n = await Future.wait([count({}), count({'status': 'in_progress'}), count({'scheduledDate': todayIst()}), count({'status': 'closed'})]);
          return {'all': n[0], 'progress': n[1], 'today': n[2], 'done': n[3]};
        }),
      if (has.logistics) part('ship', () => api.get('/v1/logistics/summary')),
      if (has.salesBoss) part('boss', () => api.get('/v1/dashboard/sales-manager')),
      if (has.supportBoss) part('boss', () => api.get('/v1/dashboard/support-manager')),
      if (has.hrBoss) part('boss', () => api.get('/v1/dashboard/hr')),
      part('unread', () async => (await api.page('/v1/notifications', query: {'limit': 1})).extra['unread'] ?? 0),
    ]);
    if (out.isEmpty && failed != null) throw failed!;
    return out;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (auth is! SignedIn) return const SizedBox.shrink();
    final me = auth.user, has = _partsOf(me);
    return Scaffold(
      body: SafeArea(
        child: Loader<Map<String, dynamic>>(
          load: () => _load(ref.read(apiClientProvider), has),
          // Everything but the figures is known before they arrive.
          skeleton: _Home(me, has, null),
          builder: (_, d, __) => _Home(me, has, d),
        ),
      ),
    );
  }
}

class _Home extends ConsumerWidget {
  const _Home(this.me, this.has, this.figures);

  final EcoUser me;
  final _Parts has;

  /// Null while they are loading.
  final Map<String, dynamic>? figures;

  /// One figure: null while it loads, a dash when the server did not give this part.
  String? _figure(String part, String key) {
    final d = figures;
    if (d == null) return null;
    return d[part] is Map ? '${(d[part] as Map)[key] ?? 0}' : '—';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = figures;
    final boss = d?['boss'] is Map ? Map<String, dynamic>.from(d!['boss'] as Map) : null;
    final bossWaits = d == null && (has.salesBoss || has.supportBoss || has.hrBoss);
    final unread = (d?['unread'] as num?)?.toInt() ?? 0;
    // Office roles start from their work; field staff from their own day.
    final desk = has.sales || has.support || has.logistics ? const <DeskPlace>[] : deskFor(me, except: deskHidden(me)).where((p) => p.key != 'payroll-rules').toList();
    return ListView(children: [
      GreetingHeader(
        name: me.name,
        subtitle: roleNames[me.role] ?? words(me.role),
        trailing: IconButton(
          onPressed: () => context.push('/alerts'),
          icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_outlined, color: Colors.white, size: 28)),
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (has.hr && (d == null || d.containsKey('today')))
            _TodayCard(waiting: d == null, today: d?['today'] as Map?, tracker: ref.read(routeTrackerProvider), onTap: () => context.go('/attendance')),
          if (has.sales)
            DeskStats([
              StatTile(label: 'My distributors', value: _figure('dash', 'assignedDistributors'), icon: Icons.groups_outlined, color: EcoColors.blue, onTap: () => context.push('/distributors')),
              StatTile(label: "Today's visits", value: _figure('dash', 'visitsToday'), icon: Icons.location_on_outlined, color: EcoColors.green, onTap: () => context.go('/visits')),
              StatTile(label: 'Follow-ups due', value: _figure('dash', 'followupsDueToday'), icon: Icons.event_note_outlined, color: EcoColors.violet, onTap: () => context.push('/followups')),
              StatTile(label: 'Sales Dialer', value: figures?['dash'] is Map ? '${_figure('dash', 'callsLast7Days')} calls' : _figure('dash', 'callsLast7Days'), icon: Icons.phone_in_talk_outlined, color: EcoColors.orange, onTap: () => context.push('/dialer')),
            ]),
          if (has.logistics)
            DeskStats([
              StatTile(label: 'To dispatch', value: _figure('ship', 'pending'), icon: Icons.inventory_2_outlined, color: EcoColors.orange, onTap: () => context.go('/shipments')),
              StatTile(label: 'On the way', value: _figure('ship', 'dispatched'), icon: Icons.local_shipping_outlined, color: EcoColors.blue, onTap: () => context.go('/shipments')),
              StatTile(label: 'Overdue', value: _figure('ship', 'overdue'), icon: Icons.warning_amber_rounded, color: EcoColors.red, onTap: () => context.go('/shipments')),
              StatTile(label: 'Delivered today', value: _figure('ship', 'deliveredToday'), icon: Icons.verified_outlined, color: EcoColors.green, onTap: () => context.go('/shipments')),
            ]),
          if (desk.isNotEmpty) ...[
            SectionTitle('Work', action: desk.length > 6 ? TextButton(onPressed: () => context.go('/work'), child: const Text('View all')) : null),
            TileGrid([for (final p in desk.take(6)) IconTile(icon: p.icon, label: p.label, color: p.color, badge: _waiting(p.key, boss), onTap: () => context.push('/desk/${p.key}'))]),
            const SizedBox(height: 12),
          ],
          // About as high as the board that comes, so that what stands below it hardly moves.
          if (bossWaits) const EcoBoard(panels: 5, inList: true),
          if (has.salesBoss && boss != null) SalesManagerBoard(boss, orders: has.orders),
          if (has.hrBoss && boss != null) HrBoard(boss),
          if (has.supportBoss && boss != null)
            SupportBoard(
              boss,
              onComplaints: () => context.go('/tickets'),
              onComplaint: (id) => context.push('/tickets/$id'),
              onEngineer: (id, name) => context.push('/engineer-jobs/$id?name=${Uri.encodeQueryComponent(name)}'),
            ),
          if (has.support)
            DeskStats([
              StatTile(label: 'Assigned', value: _figure('tickets', 'all'), icon: Icons.assignment_outlined, color: EcoColors.blue, onTap: () => context.go('/tickets')),
              StatTile(label: 'In progress', value: _figure('tickets', 'progress'), icon: Icons.build_outlined, color: EcoColors.orange, onTap: () => context.go('/tickets')),
              StatTile(label: 'Today', value: _figure('tickets', 'today'), icon: Icons.today_outlined, color: EcoColors.violet, onTap: () => context.go('/tickets')),
              StatTile(label: 'Completed', value: _figure('tickets', 'done'), icon: Icons.check_circle_outline, color: EcoColors.green, onTap: () => context.push('/tickets-done')),
            ]),
          SectionTitle(desk.isEmpty ? 'Quick actions' : 'My own'),
          TileGrid([
            if (has.sales) ...[
              IconTile(icon: Icons.groups_rounded, label: 'My Distributors', color: EcoColors.blue, onTap: () => context.push('/distributors')),
              IconTile(icon: Icons.location_on_rounded, label: 'Field Visit', color: EcoColors.green, onTap: () => context.go('/visits')),
              IconTile(icon: Icons.event_note_rounded, label: 'Follow-ups', color: EcoColors.violet, onTap: () => context.push('/followups')),
              if (has.orders) ...[
                IconTile(icon: Icons.shopping_cart_rounded, label: 'Order Request', color: EcoColors.blueBright, onTap: () => context.push('/requests/new')),
                IconTile(icon: Icons.receipt_long_rounded, label: 'My Orders', color: EcoColors.teal, onTap: () => context.go('/requests')),
              ],
              if (me.can('leads.view')) IconTile(icon: Icons.trending_up_rounded, label: 'Leads', color: EcoColors.amber, onTap: () => context.push('/desk/leads')),
              if (me.can('targets.view')) IconTile(icon: Icons.flag_rounded, label: 'My Targets', color: EcoColors.red, onTap: () => context.push('/desk/targets')),
              if (me.can('calls.log')) IconTile(icon: Icons.phone_in_talk_rounded, label: 'Call Log', color: EcoColors.green, onTap: () => context.push('/desk/calls')),
            ],
            if (has.logistics) IconTile(icon: Icons.local_shipping_rounded, label: 'Shipments', color: EcoColors.blue, onTap: () => context.go('/shipments')),
            if (has.support) ...[
              IconTile(icon: Icons.confirmation_number_rounded, label: 'My Tickets', color: EcoColors.blue, onTap: () => context.go('/tickets')),
              IconTile(icon: Icons.build_rounded, label: 'Service Visit', color: EcoColors.orange, onTap: () => context.go('/tickets')),
              IconTile(icon: Icons.task_alt_rounded, label: 'Completed', color: EcoColors.green, onTap: () => context.push('/tickets-done')),
            ],
            if (has.hr) ...[
              IconTile(icon: Icons.event_available_rounded, label: 'Attendance', color: EcoColors.blue, onTap: () => context.go('/attendance')),
              IconTile(icon: Icons.account_balance_wallet_rounded, label: 'Expenses', color: EcoColors.violet, onTap: () => context.push('/expenses')),
              IconTile(icon: Icons.beach_access_rounded, label: 'Leave', color: EcoColors.orange, onTap: () => context.push('/leaves')),
              IconTile(icon: Icons.receipt_long_rounded, label: 'Payslips', color: EcoColors.teal, onTap: () => context.push('/payslips')),
            ],
            IconTile(icon: Icons.notifications_rounded, label: 'Notifications', color: EcoColors.red, badge: unread, onTap: () => context.push('/alerts')),
          ]),
        ]),
      ),
    ]);
  }
}

/// How many are waiting, on the tile of the place where they are decided.
int? _waiting(String key, Map<String, dynamic>? boss) => switch (key) {
      'expenses' => (boss?['expensesAwaitingApproval'] as num?)?.toInt(),
      'leaves' => (boss?['pendingLeaves'] as num?)?.toInt(),
      _ => null,
    };

class _TodayCard extends StatelessWidget {
  const _TodayCard({required this.waiting, required this.today, required this.tracker, required this.onTap});

  /// Not known yet: shapes stand for the state and the times.
  final bool waiting;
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
          // One line whatever the state beside it is called, so that nothing moves when that is known.
          const Expanded(child: OneLine("Today's attendance", style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: EcoColors.muted))),
          const SizedBox(width: 6),
          if (waiting)
            Skeleton(child: SkeletonBox(width: 104, height: 8 + lineHeight(context, 12), radius: 20))
          else
            StatusChip(done ? 'checked_out' : (checkedIn ? 'checked_in' : 'pending'), label: done ? 'Checked out' : (checkedIn ? 'Checked in' : 'Not checked in')),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: _PunchTime(label: 'Check-in', time: waiting ? null : (checkedIn ? inTime(checkIn) : '--:--'), icon: Icons.login_rounded, color: EcoColors.green)),
          Container(width: 1, height: 40, color: EcoColors.border),
          Expanded(child: _PunchTime(label: 'Check-out', time: waiting ? null : (checkOut != null ? inTime(checkOut) : '--:--'), icon: Icons.logout_rounded, color: EcoColors.orange)),
        ]),
        ListenableBuilder(
          listenable: tracker,
          builder: (context, _) {
            // The phone knows that it records before the server says that the person is checked in.
            if (!(waiting ? tracker.onDuty : checkedIn && checkOut == null)) return const SizedBox.shrink();
            final ok = tracker.isRecording && tracker.problem == null;
            return Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                Icon(ok ? Icons.route : Icons.warning_amber_rounded, size: 16, color: ok ? EcoColors.green : EcoColors.amber),
                const SizedBox(width: 6),
                Expanded(
                  child: OneLine(
                    ok ? 'Route recording on' : 'Route recording paused: open Attendance',
                    style: TextStyle(color: ok ? EcoColors.green : EcoColors.amber, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ]),
            );
          },
        ),
        if (waiting) const Padding(padding: EdgeInsets.only(top: 12), child: Skeleton(child: SkeletonBox(height: 44, radius: 12))),
        if (!done && !waiting) ...[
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

  /// Null while it is loading.
  final String? time;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
          if (time == null)
            const LinePlace(17, width: 66)
          else
            Text(time!, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        ]),
      ]);
}
