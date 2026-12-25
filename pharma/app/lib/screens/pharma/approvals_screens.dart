import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../roles.dart';
import 'common.dart';
import 'dcr_screens.dart';
import 'visit_screens.dart';

/// A manager's queue: Daily Call Reports and tour plans of their team waiting for approval.
class ApprovalsScreen extends ConsumerStatefulWidget {
  const ApprovalsScreen({super.key});

  @override
  ConsumerState<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends ConsumerState<ApprovalsScreen> {
  final _dcrs = GlobalKey<LoaderState<Paged>>();
  final _plans = GlobalKey<LoaderState<Paged>>();

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is SignedIn ? auth.user : null;
    final api = PharmaApi(ref.read(apiClientProvider));
    final dcrOn = user != null && user.hasModule(PharmaModule.dcr) && user.can('dcr.approve');
    final plansOn = user != null && user.hasModule(PharmaModule.tourPlans) && user.can('tour_plans.approve');
    final tabs = [if (dcrOn) const Tab(text: 'Daily reports'), if (plansOn) const Tab(text: 'Tour plans')];
    final views = <Widget>[
      if (dcrOn)
        Loader<Paged>(
          key: _dcrs,
          load: () => api.dcrs(toReview: true),
          isEmpty: (p) => p.items.isEmpty,
          empty: const EmptyView(text: 'No reports waiting', icon: Icons.task_alt),
          builder: (context, p, reload) => ListView(padding: const EdgeInsets.all(10), children: [
            for (final r in p.items)
              DcrTile(
                dcr: r,
                onTap: () async {
                  await context.push('/approvals/dcr/${r['id']}', extra: r);
                  reload();
                },
              ),
          ]),
        ),
      if (plansOn)
        Loader<Paged>(
          key: _plans,
          load: () => api.tourPlans(toReview: true),
          isEmpty: (p) => p.items.isEmpty,
          empty: const EmptyView(text: 'No tour plans waiting', icon: Icons.task_alt),
          builder: (context, p, reload) => ListView(padding: const EdgeInsets.all(10), children: [
            for (final r in p.items)
              EcoCard(
                onTap: () async {
                  await context.push('/approvals/plan/${r['id']}');
                  reload();
                },
                child: Row(children: [
                  const Icon(Icons.calendar_month_outlined, color: EcoColors.violet),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${r['employeeName']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('${DateFormat('MMMM yyyy', 'en_IN').format(DateTime.parse('${r['month']}-01'))} · ${r['dayCount']} days planned', style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
                    ]),
                  ),
                  const Icon(Icons.chevron_right),
                ]),
              ),
          ]),
        ),
    ];
    if (tabs.isEmpty) {
      return Scaffold(appBar: AppBar(title: const Text('Approvals')), body: const EmptyView(text: 'Nothing for you to approve'));
    }
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(title: const Text('Approvals'), bottom: tabs.length > 1 ? TabBar(labelColor: Colors.white, unselectedLabelColor: Colors.white70, indicatorColor: EcoColors.orange, tabs: tabs) : null),
        body: tabs.length > 1 ? TabBarView(children: views) : views.first,
      ),
    );
  }
}

/// A team member's DCR with that day's visits: approve, or return it with a note.
class DcrReviewScreen extends ConsumerWidget {
  const DcrReviewScreen({super.key, required this.id, this.dcr});

  final String id;

  /// The report as the list returned it (date and employee are needed to load the day).
  final Map<String, dynamic>? dcr;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = PharmaApi(ref.read(apiClientProvider));
    final r = dcr;
    if (r == null) return Scaffold(appBar: AppBar(title: const Text('Daily Call Report')), body: const EmptyView(text: 'Open the report from the Approvals list.'));
    return Scaffold(
      appBar: AppBar(title: Text('${r['employeeName']} · ${inDate(r['reportDate'])}')),
      body: Loader<Map<String, dynamic>>(
        load: () => api.dcrDay(date: r['reportDate'] as String, employeeId: r['employeeId'] as String),
        builder: (context, d, reload) {
          final visits = ((d['visits'] as List?) ?? []).map((e) => (e as Map).cast<String, dynamic>()).toList();
          final current = (d['dcr'] as Map?)?.cast<String, dynamic>() ?? r;
          final waiting = current['status'] == 'submitted';
          return ListView(padding: const EdgeInsets.all(14), children: [
            EcoCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                StatusChip(current['status'] as String?),
                const SizedBox(height: 6),
                InfoRow('Work', '${words(current['workType'])}${current['area'] != null ? ' · ${current['area']}' : ''}'),
                InfoRow('Calls', 'Doctors ${current['doctorCalls']} · Chemists ${current['chemistCalls']} · Stockists ${current['stockistCalls']}'),
                InfoRow('Submitted', inDateTime(current['submittedAt'])),
                InfoRow('Remarks', current['remarks'] as String?),
              ]),
            ),
            const SectionTitle('Visits'),
            if (visits.isEmpty) const EmptyView(text: 'No visits recorded that day', icon: Icons.location_off_outlined),
            for (final v in visits) VisitTile(visit: v, showEmployee: false),
            if (waiting) ...[
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final note = await askNote(context, title: 'Return this report', label: 'What needs fixing', confirm: 'Return');
                      if (note == null || !context.mounted) return;
                      if (await runSubmit(context, () => api.rejectDcr(id, note), success: 'Report returned') && context.mounted) context.pop(true);
                    },
                    child: const Text('Return'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () async {
                      if (await runSubmit(context, () => api.approveDcr(id), success: 'Report approved') && context.mounted) context.pop(true);
                    },
                    child: const Text('Approve'),
                  ),
                ),
              ]),
            ],
          ]);
        },
      ),
    );
  }
}
