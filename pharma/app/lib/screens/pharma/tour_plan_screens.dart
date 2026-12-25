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
  String _monthKey = _month(DateTime.now());
  Map<String, dynamic>? _plan;
  final Map<String, PlanDay> _days = {};
  List<Map<String, dynamic>> _doctors = [], _chemists = [], _stockists = [], _partners = [];
  bool _loading = true, _busy = false, _dirty = false;
  Object? _error;

  PharmaApi get _api => PharmaApi(ref.read(apiClientProvider));

  EcoUser? get _user {
    final a = ref.read(authControllerProvider);
    return a is SignedIn ? a.user : null;
  }

  @override
  void initState() {
    super.initState();
    _loadLists();
    _load();
  }

  Future<void> _loadLists() async {
    try {
      final u = _user;
      final doctors = u?.hasModule(PharmaModule.doctors) ?? false ? (await _api.parties(PartyKind.doctor, limit: 100)).items : <Map<String, dynamic>>[];
      final trade = u?.hasModule(PharmaModule.trade) ?? false;
      final chemists = trade ? (await _api.parties(PartyKind.chemist, limit: 100)).items : <Map<String, dynamic>>[];
      final stockists = trade ? (await _api.parties(PartyKind.stockist, limit: 100)).items : <Map<String, dynamic>>[];
      final partners = await _api.jointPartners();
      if (mounted) {
        setState(() {
          _doctors = doctors;
          _chemists = chemists;
          _stockists = stockists;
          _partners = partners;
        });
      }
    } catch (_) {
      // Shown as empty pickers; the plan itself still loads.
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final plan = await _api.myTourPlan(_monthKey);
      _days
        ..clear()
        ..addEntries(((plan['days'] as List?) ?? []).map((e) => PlanDay.fromApi((e as Map).cast<String, dynamic>())).map((d) => MapEntry(d.date, d)));
      _plan = plan;
      _dirty = false;
    } catch (e) {
      _error = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<bool> _save() async {
    setState(() => _busy = true);
    final days = _days.values.toList()..sort((a, b) => a.date.compareTo(b.date));
    final ok = await runSubmit(context, () async {
      _plan = await _api.saveTourPlan(_monthKey, [for (final d in days) d.toApi()]);
    }, success: 'Tour plan saved');
    if (mounted) {
      setState(() {
        _busy = false;
        if (ok) _dirty = false;
      });
    }
    return ok;
  }

  Future<void> _submit() async {
    if (_dirty && !await _save()) return;
    final id = _plan?['id'] as String?;
    if (id == null || !mounted) return;
    setState(() => _busy = true);
    final ok = await runSubmit(context, () => _api.submitTourPlan(id), success: 'Sent to your manager for approval');
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) await _load();
  }

  String _name(String id) {
    for (final r in [..._doctors, ..._chemists, ..._stockists, ..._partners]) {
      if (r['id'] == id) return (r['name'] ?? r['firmName'] ?? '') as String;
    }
    return ((_plan?['names'] as Map?)?[id] as String?) ?? '—';
  }

  Future<void> _editDay(String date) async {
    final current = _days[date];
    final result = await Navigator.of(context).push<Object>(MaterialPageRoute(
      builder: (_) => _DayEditor(
        day: current != null
            ? PlanDay(date: date, workType: current.workType, area: current.area, doctorIds: {...current.doctorIds}, chemistIds: {...current.chemistIds}, stockistIds: {...current.stockistIds}, jointEmployeeId: current.jointEmployeeId, notes: current.notes)
            : PlanDay(date: date),
        canClear: current != null,
        doctors: _doctors,
        chemists: _chemists,
        stockists: _stockists,
        partners: _partners,
        name: _name,
      ),
    ));
    if (result == null) return;
    setState(() {
      if (result is PlanDay) {
        _days[date] = result;
      } else {
        _days.remove(date);
      }
      _dirty = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final thisMonth = _month(DateTime.now());
    final nextMonth = _month(DateTime(DateTime.now().year, DateTime.now().month + 1, 1));
    final plan = _plan;
    final editable = plan?['editable'] == true;
    final status = (plan?['status'] as String?) ?? 'draft';
    final adherence = (plan?['adherence'] as Map?)?.cast<String, dynamic>();
    final byDate = {for (final a in ((adherence?['days'] as List?) ?? [])) (a as Map)['date'] as String: a.cast<String, dynamic>()};
    return Scaffold(
      appBar: AppBar(title: const Text('Tour plan')),
      bottomNavigationBar: editable
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  Expanded(child: OutlinedButton(onPressed: _busy || !_dirty ? null : _save, child: const Text('Save draft'))),
                  const SizedBox(width: 10),
                  Expanded(child: FilledButton(onPressed: _busy || _days.isEmpty ? null : _submit, child: Text(_busy ? 'Please wait…' : 'Submit'))),
                ]),
              ),
            )
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Row(children: [
            for (final m in [thisMonth, nextMonth])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(_monthLabel(m)),
                  selected: _monthKey == m,
                  onSelected: (_) async {
                    if (_dirty && !await confirmDialog(context, title: 'Leave without saving?', message: 'Your changes to this month are not saved yet.', confirm: 'Leave')) return;
                    setState(() => _monthKey = m);
                    await _load();
                  },
                ),
              ),
          ]),
        ),
        if (plan != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Row(children: [
              StatusChip(status, label: status == 'submitted' ? 'Waiting for approval' : (status == 'rejected' ? 'Returned' : null)),
              const SizedBox(width: 8),
              if (plan['reviewNote'] != null) Expanded(child: Text('“${plan['reviewNote']}”', style: const TextStyle(color: EcoColors.muted), overflow: TextOverflow.ellipsis)),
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
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? ErrorView(error: _error!, onRetry: _load)
                  : ListView(
                      padding: const EdgeInsets.all(10),
                      children: [
                        for (final date in _daysOf(_monthKey))
                          Builder(builder: (context) {
                            final d = _days[date];
                            final a = byDate[date];
                            return EcoCard(
                              onTap: editable ? () => _editDay(date) : null,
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
                                          if (d.jointEmployeeId != null) Text('With ${_name(d.jointEmployeeId!)}', style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
                                        ]),
                                ),
                                if (a != null && (a['planned'] as num? ?? 0) > 0)
                                  Text('${a['met']}/${a['planned']}', style: TextStyle(fontWeight: FontWeight.w800, color: a['met'] == a['planned'] ? EcoColors.green : EcoColors.amber)),
                                if (editable) const Icon(Icons.chevron_right),
                              ]),
                            );
                          }),
                      ],
                    ),
        ),
      ]),
    );
  }
}

/// Edits one day: work type, area, the doctors, chemists and stockists to call on, joint working.
/// Pops a [PlanDay], or the string 'clear' to remove the day.
class _DayEditor extends StatefulWidget {
  const _DayEditor({required this.day, required this.canClear, required this.doctors, required this.chemists, required this.stockists, required this.partners, required this.name});

  final PlanDay day;
  final bool canClear;
  final List<Map<String, dynamic>> doctors, chemists, stockists, partners;
  final String Function(String id) name;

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

  Widget _picker(String title, PartyKind kind, List<Map<String, dynamic>> rows, Set<String> ids) {
    return EcoCard(
      onTap: () async {
        final picked = await pickMany(context, title: title, rows: rows, label: kind.nameOf, subtitle: kind.subtitleOf, selected: ids);
        if (picked != null) {
          setState(() {
            ids
              ..clear()
              ..addAll(picked);
          });
        }
      },
      child: Row(children: [
        Icon(kind.icon, color: kind.color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$title (${ids.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(ids.isEmpty ? 'Tap to choose' : ids.map(widget.name).join(', '), style: const TextStyle(color: EcoColors.muted, fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
          ]),
        ),
        const Icon(Icons.chevron_right),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${_weekday(_d.date)} ${inDate(_d.date)}'),
        actions: [if (widget.canClear) TextButton(onPressed: () => Navigator.pop(context, 'clear'), child: const Text('Clear day'))],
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
          if (widget.doctors.isNotEmpty) _picker('Doctors', PartyKind.doctor, widget.doctors, _d.doctorIds),
          if (widget.chemists.isNotEmpty) _picker('Chemists', PartyKind.chemist, widget.chemists, _d.chemistIds),
          if (widget.stockists.isNotEmpty) _picker('Stockists', PartyKind.stockist, widget.stockists, _d.stockistIds),
          const SizedBox(height: 10),
          DropdownButtonFormField<String?>(
            value: widget.partners.any((p) => p['id'] == _d.jointEmployeeId) ? _d.jointEmployeeId : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Joint working with'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Nobody')),
              for (final p in widget.partners) DropdownMenuItem<String?>(value: p['id'] as String, child: Text('${p['name']}${p['role'] != null ? ' (${'${p['role']}'.toUpperCase()})' : ''}')),
            ],
            onChanged: (v) => setState(() => _d.jointEmployeeId = v),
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
        builder: (context, p, reload) {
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
            if (waiting) ...[
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final note = await askNote(context, title: 'Return this plan', label: 'What needs changing', confirm: 'Return');
                      if (note == null || !context.mounted) return;
                      if (await runSubmit(context, () => api.rejectTourPlan(id, note), success: 'Plan returned') && context.mounted) Navigator.pop(context, true);
                    },
                    child: const Text('Return'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () async {
                      if (await runSubmit(context, () => api.approveTourPlan(id), success: 'Plan approved') && context.mounted) Navigator.pop(context, true);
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
