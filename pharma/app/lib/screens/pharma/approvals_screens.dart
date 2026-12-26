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
  final _dcrs = GlobalKey<PagedListState>();
  final _plans = GlobalKey<PagedListState>();

  /// Opens what waits. Once it is decided it leaves the list at once.
  Future<void> _open(GlobalKey<PagedListState> list, Map<String, dynamic> r, String path) async {
    final decided = await context.push<bool>('$path/${r['id']}', extra: r);
    if (decided != true) return;
    await list.currentState?.optimistic((all) => all.withItems([for (final x in all.items) if (x['id'] != r['id']) x]), () async {});
    await list.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is SignedIn ? auth.user : null;
    final api = PharmaApi(ref.read(apiClientProvider));
    final dcrOn = user != null && user.hasModule(PharmaModule.dcr) && user.can('dcr.approve');
    final plansOn = user != null && user.hasModule(PharmaModule.tourPlans) && user.can('tour_plans.approve');
    final tabs = [if (dcrOn) fitTab('Daily reports'), if (plansOn) fitTab('Tour plans')];
    final views = <Widget>[
      if (dcrOn)
        PagedList(
          key: _dcrs,
          load: (page) => api.dcrs(toReview: true, page: page),
          empty: const EmptyView(text: 'No reports waiting', icon: Icons.task_alt),
          row: (_, r, __) => DcrTile(dcr: r, onTap: () => _open(_dcrs, r, '/approvals/dcr')),
        ),
      if (plansOn)
        PagedList(
          key: _plans,
          load: (page) => api.tourPlans(toReview: true, page: page),
          empty: const EmptyView(text: 'No tour plans waiting', icon: Icons.task_alt),
          row: (_, r, __) => EcoCard(
            onTap: () => _open(_plans, r, '/approvals/plan'),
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
        // The report itself is known from the list.
        skeleton: _page(api, r, null),
        builder: (_, d, __) => _page(api, (d['dcr'] as Map?)?.cast<String, dynamic>() ?? r, [for (final v in (d['visits'] as List?) ?? const []) (v as Map).cast<String, dynamic>()]),
      ),
    );
  }

  /// [visits] is null while they are loading.
  Widget _page(PharmaApi api, Map<String, dynamic> report, List<Map<String, dynamic>>? visits) => ListView(padding: const EdgeInsets.all(14), children: [
        EcoCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            StatusChip(report['status'] as String?),
            const SizedBox(height: 6),
            InfoRow('Work', '${words(report['workType'])}${report['area'] != null ? ' · ${report['area']}' : ''}'),
            InfoRow('Calls', 'Doctors ${report['doctorCalls']} · Chemists ${report['chemistCalls']} · Stockists ${report['stockistCalls']}'),
            InfoRow('Submitted', inDateTime(report['submittedAt'])),
            InfoRow('Remarks', report['remarks'] as String?),
          ]),
        ),
        const SectionTitle('Visits'),
        if (visits == null)
          const SkeletonList(rows: 3, inList: true, radius: 16, gap: 12, padding: EdgeInsets.only(top: 6))
        else if (visits.isEmpty)
          const EmptyView(text: 'No visits recorded that day', icon: Icons.location_off_outlined)
        else
          for (final v in visits) VisitTile(visit: v, showEmployee: false),
        if (visits != null && report['status'] == 'submitted') ReviewButtons(what: 'report', approve: () => api.approveDcr(id), reject: (note) => api.rejectDcr(id, note)),
      ]);
}
