import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../roles.dart';
import 'common.dart';

String _month(DateTime d) => DateFormat('yyyy-MM').format(d);
String _monthLabel(String month) => DateFormat('MMMM yyyy', 'en_IN').format(DateTime.parse('$month-01'));
List<String> _daysOf(String month) {
  final first = DateTime.parse('$month-01');
  final count = DateTime(first.year, first.month + 1, 0).day;
  return [for (var i = 1; i <= count; i++) '$month-${i.toString().padLeft(2, '0')}'];
}

String _weekday(String day) => DateFormat('EEE', 'en_IN').format(DateTime.parse(day));

/// One planned day as the API takes it.
class PlanDay {
  PlanDay({required this.date, this.workType = 'field', this.area = '', Set<String>? doctorIds, Set<String>? chemistIds, Set<String>? stockistIds, this.jointEmployeeId, this.notes = ''})
      : doctorIds = doctorIds ?? {},
        chemistIds = chemistIds ?? {},
        stockistIds = stockistIds ?? {};

  factory PlanDay.fromApi(Map<String, dynamic> d) => PlanDay(
        date: d['planDate'] as String,
        workType: (d['workType'] as String?) ?? 'field',
        area: (d['area'] as String?) ?? '',
        doctorIds: ((d['doctorIds'] as List?) ?? []).map((e) => '$e').toSet(),
        chemistIds: ((d['chemistIds'] as List?) ?? []).map((e) => '$e').toSet(),
        stockistIds: ((d['stockistIds'] as List?) ?? []).map((e) => '$e').toSet(),
        jointEmployeeId: d['jointEmployeeId'] as String?,
        notes: (d['notes'] as String?) ?? '',
      );

  final String date;
  String workType;
  String area;
  Set<String> doctorIds;
  Set<String> chemistIds;
  Set<String> stockistIds;
  String? jointEmployeeId;
  String notes;

  int get calls => doctorIds.length + chemistIds.length + stockistIds.length;

  PlanDay copy() => PlanDay(date: date, workType: workType, area: area, doctorIds: {...doctorIds}, chemistIds: {...chemistIds}, stockistIds: {...stockistIds}, jointEmployeeId: jointEmployeeId, notes: notes);

  Map<String, dynamic> toApi() => {
        'date': date,
        'workType': workType,
        if (area.isNotEmpty) 'area': area,
        'doctorIds': workType == 'field' ? doctorIds.toList() : <String>[],
        'chemistIds': workType == 'field' ? chemistIds.toList() : <String>[],
        'stockistIds': workType == 'field' ? stockistIds.toList() : <String>[],
        if (jointEmployeeId != null) 'jointEmployeeId': jointEmployeeId,
        if (notes.isNotEmpty) 'notes': notes,
      };
}

/// The caller's Monthly Tour Plan: plan each day, save, submit; then see planned against actual.
class TourPlanScreen extends ConsumerStatefulWidget {
  const TourPlanScreen({super.key});

  @override
  ConsumerState<TourPlanScreen> createState() => _TourPlanScreenState();
}

class _TourPlanScreenState extends ConsumerState<TourPlanScreen> {
  String _monthKey = todayIst().substring(0, 7);

  /// The plan of this month: null while it is loading, and when that failed. What was planned for another month
  /// must not be saved or sent as this one.
  Map<String, dynamic>? _plan;
  final _days = <String, PlanDay>{};

  /// Names by id: of those in the plan, and of those chosen here.
  final _names = <String, String>{};
  bool _busy = false, _dirty = false;
  Object? _error;
  int _ticket = 0;

  PharmaApi get _api => PharmaApi(ref.read(apiClientProvider));

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ticket = ++_ticket;
    setState(() {
      _plan = null;
      _days.clear();
      _dirty = false;
      _error = null;
    });
    try {
      final plan = await _api.myTourPlan(_monthKey);
      if (mounted && ticket == _ticket) _show(plan);
    } catch (e) {
      if (mounted && ticket == _ticket) setState(() => _error = e);
    }
  }

  void _show(Map<String, dynamic> plan) => setState(() {
        _plan = plan;
        _dirty = false;
        _names.addAll(((plan['names'] as Map?) ?? const {}).cast<String, String>());
        _days.clear();
        for (final d in (plan['days'] as List?) ?? const []) {
          final day = PlanDay.fromApi((d as Map).cast<String, dynamic>());
          _days[day.date] = day;
          if (d['jointEmployeeName'] != null) _names['${d['jointEmployeeId']}'] = '${d['jointEmployeeName']}';
        }
      });

  Future<bool> _send(Future<Map<String, dynamic>> Function() work, {required bool editable, required String success}) async {
    setState(() => _busy = true);
    // The answer does not say whether the plan can still be changed: a saved one can, a submitted one cannot.
    final ok = await runSubmit(context, () async {
      final plan = await work();
      if (mounted) _show({...plan, 'editable': editable});
    }, success: success);
    if (mounted) setState(() => _busy = false);
    return ok;
  }

  Future<bool> _save() {
    final days = _days.values.toList()..sort((a, b) => a.date.compareTo(b.date));
    return _send(() => _api.saveTourPlan(_monthKey, [for (final d in days) d.toApi()]), editable: true, success: 'Tour plan saved');
  }

  Future<void> _submit() async {
    if (_dirty && !await _save()) return;
    final id = _plan?['id'] as String?;
    if (id == null || !mounted) return;
    await _send(() => _api.submitTourPlan(id), editable: false, success: 'Sent to your manager for approval');
  }

  Future<void> _choose(String month) async {
    if (_busy || month == _monthKey) return;
    if (_dirty && !await confirmDialog(context, title: 'Leave without saving?', message: 'Your changes to this month are not saved yet.', confirm: 'Leave')) return;
    if (!mounted) return;
    _monthKey = month;
    await _load();
  }

  Future<void> _editDay(String date) async {
    final current = _days[date];
    final result = await Navigator.of(context).push<Object>(MaterialPageRoute(
      builder: (_) => _DayEditor(day: current?.copy() ?? PlanDay(date: date), canClear: current != null, names: _names),
    ));
    if (result == null || !mounted) return;
    setState(() {
      if (result is PlanDay) {
        _days[date] = result;
      } else {
        _days.remove(date);
      }
      _dirty = true;
    });
  }

  Widget _day(String date, Map<String, dynamic>? actual, bool editable) {
    final d = _days[date];
    return EcoCard(
      onTap: editable && !_busy ? () => _editDay(date) : null,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(children: [
        SizedBox(
          width: 44,
          child: Column(children: [
            Text(date.substring(8), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            Text(_weekday(date), style: const TextStyle(color: EcoColors.muted, fontSize: 11)),
          ]),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: d == null
              ? Text(editable ? 'Tap to plan' : 'Not planned', style: const TextStyle(color: EcoColors.muted))
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${words(d.workType)}${d.area.isNotEmpty ? ' · ${d.area}' : ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (d.calls > 0)
                    Text(
                      [if (d.doctorIds.isNotEmpty) '${d.doctorIds.length} doctors', if (d.chemistIds.isNotEmpty) '${d.chemistIds.length} chemists', if (d.stockistIds.isNotEmpty) '${d.stockistIds.length} stockists'].join(', '),
                      style: const TextStyle(color: EcoColors.muted, fontSize: 12),
                    ),
                  if (d.jointEmployeeId != null) Text('With ${_names[d.jointEmployeeId] ?? '—'}', style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
                ]),
        ),
        if (actual != null && (actual['planned'] as num? ?? 0) > 0)
          Text('${actual['met']}/${actual['planned']}', style: TextStyle(fontWeight: FontWeight.w800, color: actual['met'] == actual['planned'] ? EcoColors.green : EcoColors.amber)),
        if (editable) const Icon(Icons.chevron_right),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = DateTime.parse(todayIst());
    final plan = _plan;
    final editable = plan?['editable'] == true;
    final status = (plan?['status'] as String?) ?? 'draft';
    final adherence = (plan?['adherence'] as Map?)?.cast<String, dynamic>();
    final byDate = {for (final a in ((adherence?['days'] as List?) ?? [])) (a as Map)['date'] as String: a.cast<String, dynamic>()};
    final dates = _daysOf(_monthKey);
    return Scaffold(
      appBar: AppBar(title: const Text('Tour plan')),
      // It stays while a month is loading, so that the page does not jump.
      bottomNavigationBar: plan != null && !editable
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  Expanded(child: OutlinedButton(onPressed: _busy || !_dirty ? null : _save, child: const Text('Save draft'))),
                  const SizedBox(width: 10),
                  Expanded(child: FilledButton(onPressed: _busy || _days.isEmpty ? null : _submit, child: Text(_busy ? 'Please wait…' : 'Submit'))),
                ]),
              ),
            ),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Wrap(spacing: 8, runSpacing: 4, children: [
            for (final m in [_month(today), _month(DateTime(today.year, today.month + 1))]) ChoiceChip(label: Text(_monthLabel(m)), selected: _monthKey == m, onSelected: (_) => _choose(m)),
          ]),
        ),
        if (_error == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Row(children: [
              if (plan == null)
                Skeleton(child: SkeletonBox(width: 58, height: 8 + lineHeight(context, 12), radius: 20))
              else
                StatusChip(status, label: status == 'submitted' ? 'Waiting for approval' : (status == 'rejected' ? 'Returned' : null)),
              const SizedBox(width: 8),
              if (plan?['reviewNote'] != null) Expanded(child: Text('“${plan!['reviewNote']}”', style: const TextStyle(color: EcoColors.muted), overflow: TextOverflow.ellipsis)),
            ]),
          ),
        if (adherence != null && adherence['planned'] != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Text(
              'So far: ${adherence['met']} of ${adherence['planned']} planned calls made${adherence['percent'] != null ? ' (${adherence['percent']}%)' : ''}, ${adherence['unplanned']} unplanned.',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        Expanded(
          child: _error != null
              ? InTheMiddle(ErrorView(error: _error!, onRetry: _load))
              : plan == null
                  ? const SkeletonList(rows: 9, lines: 1, picture: false, radius: 16, gap: 12, padding: EdgeInsets.fromLTRB(14, 16, 14, 0))
                  : ListView.builder(padding: const EdgeInsets.fromLTRB(14, 10, 14, 10), itemCount: dates.length, itemBuilder: (_, i) => _day(dates[i], byDate[dates[i]], editable)),
        ),
      ]),
    );
  }
}

/// Edits one day: work type, area, the doctors, chemists and stockists to call on, joint working.
/// Pops a [PlanDay], or the string 'clear' to remove the day.
class _DayEditor extends StatefulWidget {
  const _DayEditor({required this.day, required this.canClear, required this.names});

  final PlanDay day;
  final bool canClear;

  /// Names by id. Those of what is chosen here are added.
  final Map<String, String> names;

  @override
  State<_DayEditor> createState() => _DayEditorState();
}

class _DayEditorState extends State<_DayEditor> {
  late final PlanDay _d = widget.day;
  late final _area = TextEditingController(text: widget.day.area);
  late final _notes = TextEditingController(text: widget.day.notes);

  @override
  void dispose() {
    _area.dispose();
    _notes.dispose();
    super.dispose();
  }

  Widget _picker(PartyKind kind, Set<String> ids) {
    return EcoCard(
      onTap: () async {
        final picked = await pickDeskRecords(context, PharmaApi.pick(kind), kind.plural, chosen: {for (final id in ids) id: widget.names[id] ?? '—'});
        if (picked == null || !mounted) return;
        widget.names.addAll(picked);
        setState(() => ids
          ..clear()
          ..addAll(picked.keys));
      },
      child: Row(children: [
        Icon(kind.icon, color: kind.color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${kind.plural} (${ids.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(ids.isEmpty ? 'Tap to choose' : ids.map((id) => widget.names[id] ?? '—').join(', '), style: const TextStyle(color: EcoColors.muted, fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
          ]),
        ),
        const Icon(Icons.chevron_right),
      ]),
    );
  }

  Future<void> _pickPartner() async {
    final partner = await pickDeskRecord(context, PharmaApi.partners, 'Who comes along');
    if (partner == null || !mounted) return;
    widget.names[partner['id'] as String] = '${partner['name']}';
    setState(() => _d.jointEmployeeId = partner['id'] as String);
  }

  @override
  Widget build(BuildContext context) {
    final me = context.ecoUser;
    return Scaffold(
      appBar: AppBar(
        title: Text('${_weekday(_d.date)} ${inDate(_d.date)}'),
        actions: [if (widget.canClear) TextButton(style: TextButton.styleFrom(foregroundColor: Colors.white), onPressed: () => Navigator.pop(context, 'clear'), child: const Text('Clear day'))],
      ),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        DropdownButtonFormField<String>(
          value: _d.workType,
          decoration: const InputDecoration(labelText: 'Work type'),
          items: [for (final w in workTypes) DropdownMenuItem(value: w, child: Text(words(w)))],
          onChanged: (v) => setState(() => _d.workType = v ?? 'field'),
        ),
        const SizedBox(height: 10),
        TextField(controller: _area, maxLength: 200, decoration: const InputDecoration(labelText: 'Area', hintText: 'e.g. Saket, South Delhi')),
        if (_d.workType == 'field') ...[
          for (final (kind, ids) in [(PartyKind.doctor, _d.doctorIds), (PartyKind.chemist, _d.chemistIds), (PartyKind.stockist, _d.stockistIds)])
            if (me.hasModule(kind.module) && me.can('${kind.permission}.view')) _picker(kind, ids),
          const SizedBox(height: 10),
          TapField(
            decoration: const InputDecoration(labelText: 'Joint working with'),
            text: _d.jointEmployeeId == null ? null : widget.names[_d.jointEmployeeId] ?? '—',
            onTap: _pickPartner,
            onClear: () => setState(() => _d.jointEmployeeId = null),
          ),
        ],
        const SizedBox(height: 10),
        TextField(controller: _notes, maxLines: 2, maxLength: 500, decoration: const InputDecoration(labelText: 'Notes')),
        const SizedBox(height: 10),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: () {
            _d.area = _area.text.trim();
            _d.notes = _notes.text.trim();
            if (_d.workType != 'field') _d.jointEmployeeId = null;
            Navigator.pop(context, _d);
          },
          child: const Text('Done'),
        ),
      ]),
    );
  }
}

/// A manager's view of a submitted plan: each day, planned against actual, approve or return.
class TourPlanReviewScreen extends ConsumerWidget {
  const TourPlanReviewScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = PharmaApi(ref.read(apiClientProvider));
    final auth = ref.watch(authControllerProvider);
    final me = auth is SignedIn ? auth.user : null;
    return Scaffold(
      appBar: AppBar(title: const Text('Tour plan')),
      body: Loader<Map<String, dynamic>>(
        load: () => api.tourPlan(id),
        skeleton: ecoPage,
        builder: (context, p, _) {
          final names = ((p['names'] as Map?) ?? {}).cast<String, dynamic>();
          String name(Object? i) => (names['$i'] as String?) ?? '—';
          final days = ((p['days'] as List?) ?? []).map((e) => (e as Map).cast<String, dynamic>()).toList();
          final adherence = (p['adherence'] as Map?)?.cast<String, dynamic>();
          final byDate = {for (final a in ((adherence?['days'] as List?) ?? [])) (a as Map)['date'] as String: a.cast<String, dynamic>()};
          final waiting = p['status'] == 'submitted' && (me?.can('tour_plans.approve') ?? false) && p['employeeId'] != me?.employeeId;
          return ListView(padding: const EdgeInsets.all(14), children: [
            EcoCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${p['employeeName']} · ${_monthLabel(p['month'] as String)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                StatusChip(p['status'] as String?),
                if (adherence != null && (adherence['planned'] ?? 0) != 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${adherence['met']} of ${adherence['planned']} planned calls made, ${adherence['unplanned']} unplanned')),
                if (p['reviewNote'] != null) Text('Note: “${p['reviewNote']}”', style: const TextStyle(color: EcoColors.muted)),
              ]),
            ),
            for (final d in days)
              EcoCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('${_weekday(d['planDate'] as String)} ${inDate(d['planDate'])} · ${words(d['workType'])}${d['area'] != null ? ' · ${d['area']}' : ''}', style: const TextStyle(fontWeight: FontWeight.w700))),
                    if (byDate[d['planDate']] != null && (byDate[d['planDate']]!['planned'] as num? ?? 0) > 0) Text('${byDate[d['planDate']]!['met']}/${byDate[d['planDate']]!['planned']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  ]),
                  if (((d['doctorIds'] as List?) ?? []).isNotEmpty) Text('Doctors: ${(d['doctorIds'] as List).map(name).join(', ')}', style: const TextStyle(fontSize: 12)),
                  if (((d['chemistIds'] as List?) ?? []).isNotEmpty) Text('Chemists: ${(d['chemistIds'] as List).map(name).join(', ')}', style: const TextStyle(fontSize: 12)),
                  if (((d['stockistIds'] as List?) ?? []).isNotEmpty) Text('Stockists: ${(d['stockistIds'] as List).map(name).join(', ')}', style: const TextStyle(fontSize: 12)),
                  if (d['jointEmployeeName'] != null) Text('Joint working with ${d['jointEmployeeName']}', style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
                ]),
              ),
            if (waiting) ReviewButtons(what: 'plan', approve: () => api.approveTourPlan(id), reject: (note) => api.rejectTourPlan(id, note)),
          ]);
        },
      ),
    );
  }
}
