import 'dart:convert';
import 'dart:typed_data';

import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../roles.dart';
import '../../tracking/route_tracker.dart';
import 'common.dart';

/// The company logo the platform owner uploaded (a data: URL), or nothing.
class CompanyLogo extends StatelessWidget {
  const CompanyLogo({super.key, required this.dataUrl, this.height = 34});

  final String dataUrl;
  final double height;

  static Uint8List? _bytes(String dataUrl) {
    final comma = dataUrl.indexOf(',');
    if (!dataUrl.startsWith('data:image/') || comma < 0) return null;
    try {
      return base64Decode(dataUrl.substring(comma + 1));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes(dataUrl);
    if (bytes == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
      child: Image.memory(bytes, height: height, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
    );
  }
}

/// Home: greeting with the company logo, today's attendance and calls, and a tile per module.
class PharmaHomeScreen extends ConsumerWidget {
  const PharmaHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (auth is! SignedIn) return const SizedBox.shrink();
    final user = auth.user;
    final api = ref.read(apiClientProvider);
    final pharma = PharmaApi(api);
    // The platform owner sells each module separately; the server refuses the rest anyway.
    bool on(String module) => user.hasModule(module);
    final hr = on(PharmaModule.hr);
    final desk = deskFor(user).where((p) => p.key != 'payroll-rules').toList();
    final doctors = on(PharmaModule.doctors) && user.can('doctors.view');
    final anyPharma = [PharmaModule.doctors, PharmaModule.trade, PharmaModule.products, PharmaModule.visits, PharmaModule.dcr, PharmaModule.tourPlans].any(on);
    final canRecord = on(PharmaModule.visits) && user.can('pharma_visits.record') && user.employeeId != null;
    final approver = (on(PharmaModule.dcr) && user.can('dcr.approve')) || (on(PharmaModule.tourPlans) && user.can('tour_plans.approve'));

    Future<Map<String, dynamic>> load() async {
      final out = <String, dynamic>{};
      Object? failed;
      // One part the server refuses must not hide the rest.
      Future<void> part(String key, Future<dynamic> Function() get) async {
        try {
          out[key] = await get();
        } catch (e) {
          if (e is ApiException && e.offline) rethrow;
          failed = e;
        }
      }

      await Future.wait([
        if (hr) part('today', () => api.get('/v1/attendance/today')),
        if (anyPharma) part('dash', pharma.dashboard),
        if (hr && user.role == 'hr') part('hr', () => api.get('/v1/dashboard/hr')),
        part('unread', () async => (await api.page('/v1/notifications', query: {'limit': 1})).extra['unread'] ?? 0),
      ]);
      if (out.isEmpty && failed != null) throw failed!;
      return out;
    }

    return Scaffold(
      body: SafeArea(
        child: Loader<Map<String, dynamic>>(
          load: load,
          builder: (context, d, reload) {
            final today = d['today'] as Map?;
            final dash = (d['dash'] as Map?)?.cast<String, dynamic>() ?? {};
            final visits = (dash['today'] as Map?)?['visits'] as Map? ?? {};
            final approvals = (dash['approvals'] as Map?) ?? {};
            final pending = ((approvals['dcrs'] as num?) ?? 0) + ((approvals['tourPlans'] as num?) ?? 0);
            final coverage = (dash['doctorCoverage'] as Map?) ?? {};
            final unread = (d['unread'] as num?)?.toInt() ?? 0;
            return ListView(children: [
              GreetingHeader(
                name: user.name,
                subtitle: [roleNames[user.role] ?? words(user.role), if (user.companyName.isNotEmpty) user.companyName].join(' · '),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (user.companyLogo.isNotEmpty) CompanyLogo(dataUrl: user.companyLogo),
                  IconButton(
                    onPressed: () => context.push('/alerts'),
                    icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_outlined, color: Colors.white, size: 28)),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (hr) _TodayCard(today: today, tracker: ref.read(routeTrackerProvider), onTap: () => context.push('/attendance-page')),
                  if (on(PharmaModule.visits) && user.can('pharma_visits.view'))
                    DeskStats([
                      StatTile(label: 'Doctor calls today', value: '${visits['doctor'] ?? 0}', icon: Icons.medical_services_outlined, color: EcoColors.blue, onTap: () => context.go('/visits')),
                      StatTile(label: 'Chemist calls today', value: '${visits['chemist'] ?? 0}', icon: Icons.local_pharmacy_outlined, color: EcoColors.green, onTap: () => context.go('/visits')),
                      if (doctors) StatTile(label: 'Doctor coverage', value: coverage['percent'] != null ? '${coverage['percent']}%' : '—', icon: Icons.pie_chart_outline, color: EcoColors.violet),
                      if (approver) StatTile(label: 'To approve', value: '$pending', icon: Icons.task_alt, color: EcoColors.orange, onTap: () => context.push('/approvals')),
                    ]),
                  if (desk.isNotEmpty) ...[
                    SectionTitle('Work', action: desk.length > 6 ? TextButton(onPressed: () => context.go('/work'), child: const Text('View all')) : null),
                    GridView.count(
                      crossAxisCount: 3,
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.95,
                      children: [for (final p in desk.take(6)) IconTile(icon: p.icon, label: p.label, color: p.color, onTap: () => context.push('/desk/${p.key}').then((_) => reload()))],
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (dash['trend'] is List && user.can('pharma_visits.view'))
                    DeskPanel(
                      title: approver ? 'Team visits, last 14 days' : 'My visits, last 14 days',
                      child: DeskBars(rows: [for (final r in dash['trend'] as List) r as Map], series: const [(key: 'visits', label: 'Visits', color: EcoColors.blueBright)]),
                    ),
                  if (d['hr'] is Map) HrBoard(Map<String, dynamic>.from(d['hr'] as Map)),
                  SectionTitle(desk.isEmpty ? 'Quick actions' : 'My own'),
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.95,
                    children: [
                      if (canRecord)
                        IconTile(
                          icon: Icons.add_location_alt_rounded,
                          label: 'Record Visit',
                          color: EcoColors.green,
                          onTap: () async {
                            await context.push('/visits/new');
                            reload();
                          },
                        ),
                      if (doctors) IconTile(icon: Icons.medical_services_rounded, label: 'Doctors', color: EcoColors.blue, onTap: () => context.push('/doctors-page')),
                      if (on(PharmaModule.trade)) ...[
                        if (user.can('chemists.view')) IconTile(icon: Icons.local_pharmacy_rounded, label: 'Chemists', color: EcoColors.teal, onTap: () => context.push('/chemists')),
                        if (user.can('stockists.view')) IconTile(icon: Icons.warehouse_rounded, label: 'Stockists', color: EcoColors.violet, onTap: () => context.push('/stockists')),
                      ],
                      if (on(PharmaModule.visits) && user.can('pharma_visits.view')) IconTile(icon: Icons.location_on_rounded, label: 'My Visits', color: EcoColors.blueBright, onTap: () => context.go('/visits')),
                      if (on(PharmaModule.dcr) && user.can('dcr.submit') && user.employeeId != null) IconTile(icon: Icons.fact_check_rounded, label: 'Daily Report', color: EcoColors.orange, onTap: () => context.go('/dcr')),
                      if (on(PharmaModule.tourPlans) && user.can('tour_plans.submit') && user.employeeId != null)
                        IconTile(icon: Icons.calendar_month_rounded, label: 'Tour Plan', color: EcoColors.violet, onTap: () => context.push('/tour-plan')),
                      if (approver) IconTile(icon: Icons.task_alt_rounded, label: 'Approvals', color: EcoColors.red, badge: pending.toInt(), onTap: () => context.push('/approvals')),
                      if (hr) ...[
                        IconTile(icon: Icons.event_available_rounded, label: 'Attendance', color: EcoColors.blue, onTap: () => context.push('/attendance-page')),
                        IconTile(icon: Icons.account_balance_wallet_rounded, label: 'Expenses', color: EcoColors.violet, onTap: () => context.push('/expenses')),
                        IconTile(icon: Icons.beach_access_rounded, label: 'Leave', color: EcoColors.orange, onTap: () => context.push('/leaves')),
                        IconTile(icon: Icons.receipt_long_rounded, label: 'Payslips', color: EcoColors.teal, onTap: () => context.push('/payslips')),
                      ],
                      IconTile(icon: Icons.notifications_rounded, label: 'Notifications', color: EcoColors.red, badge: unread, onTap: () => context.push('/alerts')),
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
    return EcoCard(
      onTap: onTap,
      child: Row(children: [
        Icon(checkedIn ? Icons.check_circle : Icons.login_rounded, color: checkedIn ? EcoColors.green : EcoColors.orange, size: 34),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(checkedIn ? (checkOut != null ? 'Checked out' : 'Checked in') : 'Not checked in yet', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            Text(checkedIn ? 'In: ${inTime(checkIn)}${checkOut != null ? '   Out: ${inTime(checkOut)}' : ''}' : 'Tap to mark attendance', style: const TextStyle(color: EcoColors.muted)),
            if (checkedIn && checkOut == null)
              ListenableBuilder(
                listenable: tracker,
                builder: (context, _) {
                  final ok = tracker.isRecording && tracker.problem == null;
                  return Text(
                    ok ? 'Route recording on' : 'Route recording paused: open Attendance',
                    style: TextStyle(color: ok ? EcoColors.green : EcoColors.amber, fontSize: 12, fontWeight: FontWeight.w600),
                  );
                },
              ),
          ]),
        ),
        const Icon(Icons.chevron_right),
      ]),
    );
  }
}
