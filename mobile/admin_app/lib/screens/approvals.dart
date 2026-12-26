import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/resource.dart';
import '../ui/widgets.dart';
import 'business.dart';
import 'field.dart';
import 'hr.dart';
import 'pharma.dart';

class ApprovalSource {
  const ApprovalSource(this.title, this.resource, this.query);

  final String title;
  final Resource resource;

  /// Picks the records that are waiting.
  final Map<String, dynamic> query;
}

/// Everything that is waiting for the admin, per module.
List<ApprovalSource> approvalSources(Session s) => [
      // Every order, newest first, so not only the ones that are waiting.
      if (s.has('orders')) ApprovalSource('Orders', purchasesResource(), const {}),
      if (s.has('field_tracking')) ApprovalSource('Leads to review', leadsResource(), const {'status': 'pending'}),
      if (s.has('orders')) ApprovalSource('Payments to verify', paymentsResource(), const {'status': 'pending'}),
      if (s.has('pharma_dcr')) ApprovalSource('Daily Call Reports', dcrResource(), const {'status': 'submitted'}),
      if (s.has('pharma_tour_plans')) ApprovalSource('Tour plans', tourPlansResource(), const {'status': 'submitted'}),
      if (s.has('hr')) ApprovalSource('Expense claims', expensesResource(), const {'status': 'submitted'}),
    ];

typedef _Block = ({ApprovalSource source, List<Json> rows, int total, String? error});

/// One inbox for every approval, with the actions right on the card.
class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({super.key});

  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends State<ApprovalsScreen> {
  final _loader = GlobalKey<LoaderState<List<_Block>>>();

  /// Records whose decision is on its way to the server, and those whose decision is made but not in a fresh
  /// list yet.
  final _sent = <String>{}, _made = <String>{};

  bool _decided(String key) => _sent.contains(key) || _made.contains(key);

  static String _key(ApprovalSource source, Json row) => '${source.title} ${row['id'] ?? row['_id']}';

  Future<List<_Block>> _load() async {
    final api = context.api;
    final known = {..._made};
    final blocks = await Future.wait([
      for (final source in approvalSources(context.session))
        api.list(source.resource.path, query: {...source.query, 'limit': 5}).then<_Block>(
          (p) => (source: source, rows: p.items, total: p.total, error: null),
          onError: (Object e) => (source: source, rows: <Json>[], total: 0, error: '$e'),
        ),
    ]);
    _made.removeAll(known);
    return blocks;
  }

  /// The card leaves the list, or its buttons go grey, as soon as nothing more is asked of the person. It comes
  /// back when the server refuses.
  Future<void> _run(RecordAction action, ApprovalSource source, Json row) async {
    final key = _key(source, row);
    final done = await runAction(context, action, row, sent: () => setState(() => _sent.add(key)));
    if (!mounted) return;
    setState(() {
      _sent.remove(key);
      if (done) _made.add(key);
    });
    if (done) await _loader.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Approvals')),
        body: Loader<List<_Block>>(
          key: _loader,
          load: _load,
          builder: (context, blocks, reload) {
            // Blocks that hold only what waits lose a card with its decision; the others show every record.
            bool gone(_Block b, Json row) => b.source.query.isNotEmpty && _decided(_key(b.source, row));
            final waiting = blocks.where((b) => b.rows.any((r) => !gone(b, r)) || b.error != null).toList();
            return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
              if (waiting.isEmpty) const EmptyState('All caught up. Nothing is waiting for you.', icon: Icons.task_alt),
              for (final b in waiting) ...[
                SectionHeader(
                  b.error == null ? '${b.source.title} (${b.total - b.rows.where((r) => gone(b, r)).length})' : b.source.title,
                  action: 'See all',
                  onAction: () async {
                    await push(context, ResourceScreen(b.source.resource));
                    await reload();
                  },
                ),
                if (b.error != null) AppCard(child: Text(b.error!, style: const TextStyle(color: AppColors.red))),
                for (final row in b.rows)
                  if (!gone(b, row)) _card(context, b.source, row, reload),
              ],
            ]);
          },
        ),
      );

  Widget _card(BuildContext context, ApprovalSource source, Json row, Future<void> Function() reload) {
    final r = source.resource;
    // The two or three actions that matter, without opening the record.
    final quick = r.actions.where((a) => (a.when?.call(row) ?? true) && !a.closes && !const ['Edit', 'Send message', 'Unassign', 'Submit', 'Add payment proof', 'Cancel request'].contains(a.label)).take(3).toList();
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(children: [
        RecordTile(
          flat: true,
          resource: r,
          row: row,
          onTap: () async {
            await push(context, RecordScreen(resource: r, row: row));
            await reload();
          },
        ),
        if (quick.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 12), child: Align(alignment: Alignment.centerLeft, child: ActionBar(quick, _decided(_key(source, row)) ? null : (a) => _run(a, source, row)))),
      ]),
    );
  }
}
