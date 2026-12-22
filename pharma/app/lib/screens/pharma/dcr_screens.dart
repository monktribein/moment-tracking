import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../roles.dart';
import 'common.dart';
import 'visit_screens.dart';

/// The caller's day: the visits recorded, then the Daily Call Report (work type, area, remarks).
/// The call counts come from the visits, so nothing is typed twice.
class DcrDayScreen extends ConsumerStatefulWidget {
  const DcrDayScreen({super.key});

  @override
  ConsumerState<DcrDayScreen> createState() => _DcrDayScreenState();
}

class _DcrDayScreenState extends ConsumerState<DcrDayScreen> {
  final _loader = GlobalKey<LoaderState<Map<String, dynamic>>>();
  DateTime _day = DateTime.now();
  String _workType = 'field';
  final _area = TextEditingController();
  final _remarks = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _area.dispose();
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _submit(String date) async {
    setState(() => _busy = true);
    final api = PharmaApi(ref.read(apiClientProvider));
    final ok = await runSubmit(
      context,
      () => api.submitDcr({
        'date': date,
        'workType': _workType,
        if (_area.text.trim().isNotEmpty) 'area': _area.text.trim(),
        if (_remarks.text.trim().isNotEmpty) 'remarks': _remarks.text.trim(),
      }),
      success: 'Daily Call Report submitted',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) _loader.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is SignedIn ? auth.user : null;
    final api = PharmaApi(ref.read(apiClientProvider));
    final date = apiDay(_day);
    final canRecord = user != null && user.can('pharma_visits.record') && user.hasModule(PharmaModule.visits);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Daily Call Report'),
        actions: [
          IconButton(tooltip: 'My reports', icon: const Icon(Icons.history), onPressed: () => context.push('/dcr/history')),
          TextButton.icon(
            onPressed: () async {
              final d = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime.now().subtract(const Duration(days: 31)), lastDate: DateTime.now());
              if (d != null) {
                setState(() => _day = d);
                _loader.currentState?.reload();
              }
            },
            icon: const Icon(Icons.calendar_today, size: 18),
            label: Text(date == todayIst() ? 'Today' : inDate(date)),
          ),
        ],
      ),
      body: user?.employeeId == null
          ? const EmptyView(text: 'Daily Call Reports are filed by field employees.')
          : Loader<Map<String, dynamic>>(
              key: _loader,
              load: () => api.dcrDay(date: date),
              builder: (context, d, reload) {
                final counts = (d['counts'] as Map?) ?? {};
                final visits = ((d['visits'] as List?) ?? []).map((e) => (e as Map).cast<String, dynamic>()).toList();
                final dcr = (d['dcr'] as Map?)?.cast<String, dynamic>();
                final planned = (d['planned'] as Map?)?.cast<String, dynamic>();
                final canSubmit = d['canSubmit'] == true;
                return ListView(padding: const EdgeInsets.all(14), children: [
                  GridView.count(crossAxisCount: 3, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), childAspectRatio: 1.25, crossAxisSpacing: 6, children: [
                    _Count(label: 'Doctors', value: counts['doctorCalls'], color: EcoColors.blue),
                    _Count(label: 'Chemists', value: counts['chemistCalls'], color: EcoColors.green),
                    _Count(label: 'Stockists', value: counts['stockistCalls'], color: EcoColors.violet),
                  ]),
                  if (planned != null)
                    EcoCard(
                      color: const Color(0xFFEFF4FF),
                      child: Text(
                        'Planned: ${words(planned['workType'])}${planned['area'] != null ? ' · ${planned['area']}' : ''} · ${(planned['doctorIds'] as List?)?.length ?? 0} doctors, ${(planned['chemistIds'] as List?)?.length ?? 0} chemists',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  SectionTitle('Visits',
                      action: canRecord && date == todayIst() && (dcr == null || dcr['status'] == 'rejected')
                          ? TextButton.icon(
                              onPressed: () async {
                                await context.push('/visits/new');
                                reload();
                              },
                              icon: const Icon(Icons.add_location_alt_outlined),
                              label: const Text('Record visit'),
                            )
                          : null),
                  if (visits.isEmpty) const EmptyView(text: 'No visits recorded for this day', icon: Icons.location_off_outlined),
                  for (final v in visits) VisitTile(visit: v, showEmployee: false),
                  const SectionTitle('Report'),
                  if (dcr != null)
                    EcoCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          StatusChip(dcr['status'] as String?, label: dcr['status'] == 'submitted' ? 'Waiting for approval' : (dcr['status'] == 'rejected' ? 'Returned' : null)),
                          const Spacer(),
                          Text(inDateTime(dcr['submittedAt']), style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
                        ]),
                        const SizedBox(height: 6),
                        Text('${words(dcr['workType'])}${dcr['area'] != null ? ' · ${dcr['area']}' : ''}'),
                        if (dcr['reviewedByName'] != null)
                          Text('${dcr['status'] == 'approved' ? 'Approved' : 'Returned'} by ${dcr['reviewedByName']}${dcr['reviewNote'] != null ? ': “${dcr['reviewNote']}”' : ''}', style: const TextStyle(color: EcoColors.muted)),
                      ]),
                    ),
                  if (canSubmit) ...[
                    DropdownButtonFormField<String>(
                      value: _workType,
                      decoration: const InputDecoration(labelText: 'Work type'),
                      items: [for (final w in workTypes) DropdownMenuItem(value: w, child: Text(words(w)))],
                      onChanged: (v) => setState(() => _workType = v ?? 'field'),
                    ),
                    const SizedBox(height: 10),
                    TextField(controller: _area, maxLength: 200, decoration: InputDecoration(labelText: 'Area worked', hintText: planned?['area'] as String?)),
                    TextField(controller: _remarks, maxLines: 2, maxLength: 2000, decoration: const InputDecoration(labelText: 'Remarks')),
                    const SizedBox(height: 6),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: _busy ? null : () => _submit(date),
                      icon: const Icon(Icons.send),
                      label: Text(_busy ? 'Submitting…' : (dcr?['status'] == 'rejected' ? 'Submit again' : 'Submit report')),
                    ),
                    const SizedBox(height: 6),
                    const Text('Once submitted, no more visits can be added for this day unless your manager returns the report.', textAlign: TextAlign.center, style: TextStyle(color: EcoColors.muted, fontSize: 12)),
                  ] else if (dcr == null)
                    const Text('Reports can be filed for today and the last 3 days.', style: TextStyle(color: EcoColors.muted)),
                ]);
              },
            ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({required this.label, required this.value, required this.color});

  final String label;
  final Object? value;
  final Color color;

  @override
  Widget build(BuildContext context) => EcoCard(
        padding: const EdgeInsets.all(10),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('${value ?? 0}', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: color)),
          Text(label, style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
        ]),
      );
}

/// The caller's past reports and their status.
class DcrHistoryScreen extends ConsumerWidget {
  const DcrHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final me = auth is SignedIn ? auth.user.employeeId : null;
    final api = PharmaApi(ref.read(apiClientProvider));
    return Scaffold(
      appBar: AppBar(title: const Text('My reports')),
      body: Loader<Paged>(
        load: () => api.dcrs(employeeId: me),
        isEmpty: (p) => p.items.isEmpty,
        empty: const EmptyView(text: 'No reports yet', icon: Icons.fact_check_outlined),
        builder: (context, p, reload) => ListView(padding: const EdgeInsets.all(10), children: [for (final r in p.items) DcrTile(dcr: r, showEmployee: false)]),
      ),
    );
  }
}

/// One DCR in a list.
class DcrTile extends StatelessWidget {
  const DcrTile({super.key, required this.dcr, this.onTap, this.showEmployee = true});

  final Map<String, dynamic> dcr;
  final VoidCallback? onTap;
  final bool showEmployee;

  @override
  Widget build(BuildContext context) {
    final r = dcr;
    return EcoCard(
      onTap: onTap,
      child: Row(children: [
        const Icon(Icons.fact_check_outlined, color: EcoColors.blue),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(showEmployee ? '${r['employeeName']} · ${inDate(r['reportDate'])}' : inDate(r['reportDate']), style: const TextStyle(fontWeight: FontWeight.w700)),
            Text('${words(r['workType'])}${r['area'] != null ? ' · ${r['area']}' : ''}', style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
            Text('Dr ${r['doctorCalls']} · Ch ${r['chemistCalls']} · St ${r['stockistCalls']}', style: const TextStyle(fontSize: 12)),
          ]),
        ),
        StatusChip(r['status'] as String?, label: r['status'] == 'submitted' ? 'Waiting' : (r['status'] == 'rejected' ? 'Returned' : null)),
      ]),
    );
  }
}
