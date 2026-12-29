import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// On a complaint, for the support manager: who it is with, and a button to give it to an engineer
/// (or to hand it to a different one). The engineer then sees it in My tickets.
class AssignEngineerCard extends ConsumerWidget {
  const AssignEngineerCard({super.key, required this.complaint, required this.onDone});

  final Map<String, dynamic> complaint;
  final Future<void> Function() onDone;

  static const _assignable = {'open', 'reopened', 'assigned', 'pending', 'in_progress'};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = '${complaint['status']}';
    final name = '${complaint['engineerName'] ?? ''}'.trim();
    final has = name.isNotEmpty && status != 'open' && status != 'reopened';
    final canChange = _assignable.contains(status);
    if (!has && !canChange) return const SizedBox.shrink();
    return EcoCard(
      color: has ? null : const Color(0xFFFFF7ED),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          CircleAvatar(backgroundColor: has ? const Color(0xFFE0E7FF) : const Color(0xFFFFEDD5), child: Icon(has ? Icons.engineering : Icons.assignment_late_outlined, color: has ? EcoColors.blue : EcoColors.orange)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(has ? name : 'Not assigned yet', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              Text(has ? 'Engineer on this complaint${complaint['scheduledDate'] != null ? ' · visit ${inDate(complaint['scheduledDate'])}' : ''}' : 'Choose an engineer. The complaint then shows in their app.', style: const TextStyle(color: EcoColors.muted, fontSize: 12.5)),
            ]),
          ),
        ]),
        if (canChange) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () async {
              final done = await showModalBottomSheet<bool>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => _AssignSheet(complaintId: '${complaint['id']}', reassign: has),
              );
              if (done == true) await onDone();
            },
            icon: Icon(has ? Icons.swap_horiz : Icons.person_add_alt_1),
            label: Text(has ? 'Change engineer' : 'Assign engineer'),
          ),
        ],
      ]),
    );
  }
}

class _AssignSheet extends ConsumerStatefulWidget {
  const _AssignSheet({required this.complaintId, required this.reassign});

  final String complaintId;
  final bool reassign;

  @override
  ConsumerState<_AssignSheet> createState() => _AssignSheetState();
}

class _AssignSheetState extends ConsumerState<_AssignSheet> {
  final _note = TextEditingController();
  final _reason = TextEditingController();
  late Future<List<Map<String, dynamic>>> _engineers = _load();
  String? _engineerId;
  late String _day = todayIst();
  bool _busy = false;
  int? _dayJobs; // jobs the chosen engineer already has on the chosen day

  /// How many visits the chosen engineer already has that day, so the manager does not overload them.
  Future<void> _countDay() async {
    final id = _engineerId;
    if (id == null) return;
    setState(() => _dayJobs = null);
    try {
      final p = await ref.read(apiClientProvider).page('/v1/complaints', query: {'engineerId': id, 'scheduledDate': _day, 'limit': 50});
      final n = p.items.where((c) => !const {'closed', 'cancelled'}.contains((c as Map)['status'])).length;
      if (mounted && _engineerId == id) setState(() => _dayJobs = n);
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final d = ((await ref.read(apiClientProvider).get('/v1/dashboard/support-manager')) as Map).cast<String, dynamic>();
    return (d['engineers'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }

  @override
  void dispose() {
    _note.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final picked = await showDatePicker(context: context, initialDate: DateTime.tryParse(_day) ?? now, firstDate: now.subtract(const Duration(days: 1)), lastDate: now.add(const Duration(days: 60)));
    if (picked != null) {
      setState(() => _day = apiDay(picked));
      _countDay();
    }
  }

  Future<void> _submit() async {
    if (_engineerId == null) {
      showSnack(context, 'Choose an engineer first.', error: true);
      return;
    }
    if (widget.reassign && _reason.text.trim().isEmpty) {
      showSnack(context, 'Write why the engineer is being changed.', error: true);
      return;
    }
    setState(() => _busy = true);
    final api = ref.read(apiClientProvider);
    final ok = await runSubmit(
      context,
      () async {
        await api.post('/v1/complaints/${widget.complaintId}/${widget.reassign ? 'reassign' : 'assign'}', body: {
          'engineerId': _engineerId,
          'scheduledDate': _day,
          if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
          if (widget.reassign) 'reason': _reason.text.trim(),
        });
      },
      success: widget.reassign ? 'Engineer changed' : 'Complaint sent to the engineer',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(context).bottom + 16),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(widget.reassign ? 'Change engineer' : 'Assign an engineer', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _engineers,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) return const SkeletonList(rows: 4, inList: true, gap: 2, padding: EdgeInsets.zero);
              if (snap.hasError) {
                return Column(children: [
                  const Text('Could not load the engineers.', style: TextStyle(color: EcoColors.red)),
                  TextButton(onPressed: () => setState(() => _engineers = _load()), child: const Text('Try again')),
                ]);
              }
              final list = snap.data!;
              if (list.isEmpty) return const Padding(padding: EdgeInsets.all(16), child: Text('No active engineers found.', style: TextStyle(color: EcoColors.muted)));
              return Column(children: [
                for (final e in list)
                  RadioListTile<String>(
                    value: '${e['engineerId']}',
                    groupValue: _engineerId,
                    onChanged: _busy ? null : (v) {
                      setState(() => _engineerId = v);
                      _countDay();
                    },
                    title: Text('${e['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('${e['activeJobs'] ?? 0} active job${e['activeJobs'] == 1 ? '' : 's'}'),
                    contentPadding: EdgeInsets.zero,
                  ),
              ]);
            },
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(onPressed: _busy ? null : _pickDay, icon: const Icon(Icons.event), label: Text('Visit on ${inDate(_day)}')),
          if (_engineerId != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _dayJobs == null ? 'Checking this day...' : (_dayJobs == 0 ? 'Free on ${inDate(_day)}' : 'Already has $_dayJobs job${_dayJobs == 1 ? '' : 's'} on ${inDate(_day)}'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: (_dayJobs ?? 0) >= 4 ? EcoColors.red : EcoColors.muted),
              ),
            ),
          const SizedBox(height: 10),
          if (widget.reassign) ...[
            TextField(controller: _reason, maxLength: 300, decoration: const InputDecoration(labelText: 'Why change the engineer?', border: OutlineInputBorder())),
            const SizedBox(height: 4),
          ],
          TextField(controller: _note, maxLength: 300, decoration: const InputDecoration(labelText: 'Note for the engineer (optional)', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy ? null : _submit,
            icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send),
            label: Text(widget.reassign ? 'Change engineer' : 'Send to engineer'),
          ),
        ]),
      ),
    );
  }
}
