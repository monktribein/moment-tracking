import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api_client.dart';
import '../auth/session.dart';
import '../screens/common_screens.dart';
import '../theme/eco_theme.dart';
import '../util/format.dart';
import '../widgets/eco_widgets.dart';
import 'desk_form.dart';
import 'desk_kinds.dart';
import 'desk_records.dart';
import 'desk_widgets.dart';

/// Work desk screens that are not plain record lists: targets, reports, orders summary, salary rules
/// and the figures on a manager's home.

Json _json(Object? v) => v is Map ? Json.from(v) : <String, dynamic>{};
List<Json> _rows(Object? v) => v is List ? [for (final x in v.whereType<Map>()) Json.from(x)] : <Json>[];
num _n(Object? v) => v is num ? v : 0;

// ------------------------------------------------------------------ targets

/// A month's sales targets against what was done: my own, or the whole team's for a manager.
class TargetsScreen extends ConsumerStatefulWidget {
  const TargetsScreen({super.key});

  @override
  ConsumerState<TargetsScreen> createState() => _TargetsScreenState();
}

class _TargetsScreenState extends ConsumerState<TargetsScreen> {
  final _loader = GlobalKey<LoaderState<Json>>();
  String _month = todayIst().substring(0, 7);

  Future<void> _set(Json row) async {
    final api = ref.read(apiClientProvider);
    final saved = await context.openDesk<bool>(DeskFormScreen(
      title: 'Set target',
      note: '${row['employeeName']} · ${monthText(_month)}',
      row: row,
      fields: const [
        DeskField('targetUnits', 'Units to sell', type: DeskFieldType.number, required: true),
        DeskField('targetAmount', 'Sales amount (₹)', type: DeskFieldType.number, required: true),
        DeskField('targetVisits', 'Visits', type: DeskFieldType.number, required: true),
        DeskField('targetLeads', 'New leads', type: DeskFieldType.number, required: true),
        DeskField('notes', 'Notes', type: DeskFieldType.multiline, max: 300),
      ],
      submitLabel: 'Save target',
      submit: (v, _) => api.post('/v1/sales/targets', body: {'month': _month, 'employeeId': row['employeeId'], ...v}),
    ));
    if (saved == true && mounted) {
      showSnack(context, 'Target saved');
      await _loader.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final manage = context.ecoUser.can('targets.manage');
    return Scaffold(
      appBar: AppBar(title: Text(manage ? 'Team targets' : 'My targets')),
      body: Column(children: [
        MonthBar(month: _month, onChanged: (m) => setState(() => _month = m)),
        Expanded(
          child: KeyedSubtree(
            key: ValueKey(_month),
            child: Loader<Json>(
              key: _loader,
              load: () async => _json(await ref.read(apiClientProvider).get('/v1/sales/targets', query: {'month': _month})),
              builder: (context, d, _) {
                final s = _json(d['summary']);
                final people = _rows(d['rows']);
                final orders = _rows(d['orders']);
                return ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 28), children: [
                  if (people.isEmpty) const EmptyView(text: 'No sales people to show', icon: Icons.flag_outlined),
                  if (people.length > 1)
                    DeskPanel(
                      title: 'Whole team',
                      child: Column(children: [
                        DeskProgress(label: 'Units', done: _n(s['totalActualUnits']), target: _n(s['totalTargetUnits'])),
                        DeskProgress(label: 'Sales', done: _n(s['totalActualAmount']), target: _n(s['totalTargetAmount']), money: true, color: EcoColors.orange),
                        DeskProgress(label: 'Visits', done: _n(s['totalActualVisits']), target: _n(s['totalTargetVisits']), color: EcoColors.violet),
                        DeskProgress(label: 'Leads', done: _n(s['totalActualLeads']), target: _n(s['totalTargetLeads']), color: EcoColors.teal),
                      ]),
                    ),
                  for (final p in people)
                    EcoCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          DeskAvatar('${p['employeeName']}', size: 40),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${p['employeeName']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                              Text(joinParts([words(p['role']), '${p['ordersCount'] ?? 0} orders']), style: const TextStyle(color: EcoColors.muted, fontSize: 12.5)),
                            ]),
                          ),
                          if (manage) TextButton.icon(onPressed: () => _set(p), icon: const Icon(Icons.flag_outlined, size: 18), label: const Text('Set')),
                        ]),
                        const SizedBox(height: 8),
                        DeskProgress(label: 'Units', done: _n(p['actualUnits']), target: _n(p['targetUnits'])),
                        DeskProgress(label: 'Sales', done: _n(p['actualAmount']), target: _n(p['targetAmount']), money: true, color: EcoColors.orange),
                        DeskProgress(label: 'Visits', done: _n(p['actualVisits']), target: _n(p['targetVisits']), color: EcoColors.violet),
                        DeskProgress(label: 'Leads', done: _n(p['actualLeads']), target: _n(p['targetLeads']), color: EcoColors.teal),
                        if ('${p['notes'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${p['notes']}', style: const TextStyle(color: EcoColors.muted, fontSize: 13))),
                      ]),
                    ),
                  if (orders.isNotEmpty) ...[
                    SectionTitle('Orders of ${monthText(_month)}'),
                    for (final o in orders)
                      EcoCard(
                        onTap: () => context.openDesk<void>(DeskRecordScreen(kind: ordersKind, row: o)),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${o['distributorName']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(joinParts([o['requestNo'], '${o['units']} units', inDate(o['createdAt'])]), style: const TextStyle(color: EcoColors.muted, fontSize: 13)),
                            ]),
                          ),
                          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            if (_n(o['amount']) > 0) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(inr(o['amount']), style: const TextStyle(fontWeight: FontWeight.w800))),
                            StatusChip('${o['status']}'),
                          ]),
                        ]),
                      ),
                  ],
                ]);
              },
            ),
          ),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ reports

/// The report tables [me] may open: kind -> sections. The server applies the same rules.
Map<String, List<String>> reportsFor(EcoUser me) {
  if (!me.can('reports.view')) return const {};
  const builtIn = {'sales': 'sales_manager', 'purchases': 'sales_manager', 'service': 'support_manager', 'hr': 'hr'};
  const module = {'sales': 'sales', 'purchases': 'orders', 'service': 'service', 'hr': 'hr'};
  const sections = {
    'sales': {'visits': 'visits.view', 'calls': 'calls.log', 'followups': 'followups.manage', 'distributors': 'distributors.view'},
    'purchases': {'requests': 'purchases.view', 'payments': 'payments.verify'},
    'service': {'complaints': 'complaints.view', 'engineers': 'complaints.assign'},
    'hr': {'attendance': 'attendance.view', 'expenses': 'expenses.approve', 'leaves': 'leaves.approve', 'payroll': 'payroll.manage'},
  };
  return {
    for (final kind in sections.keys)
      if (me.hasModule(module[kind]!))
        if (me.role == builtIn[kind])
          kind: sections[kind]!.keys.toList()
        else if (me.isCustomRole && sections[kind]!.values.any(me.can))
          kind: [for (final s in sections[kind]!.entries) if (me.can(s.value)) s.key],
  };
}

/// What a report row leads with; the other columns follow as small labelled values.
const _rowTitle = {
  'visits': ('distributor', 'employee'),
  'calls': ('distributor', 'employee'),
  'followups': ('distributor', 'employee'),
  'distributors': ('firmName', 'contactPerson'),
  'requests': ('distributor', 'requestNo'),
  'payments': ('distributor', 'requestNo'),
  'complaints': ('customer', 'complaintNo'),
  'engineers': ('engineer', 'employeeCode'),
  'attendance': ('employee', 'employeeCode'),
  'expenses': ('employee', 'category'),
  'leaves': ('employee', 'leaveType'),
  'payroll': ('employee', 'month'),
};

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  static const _limit = 50;

  late final Map<String, List<String>> _all = reportsFor(context.ecoUser);
  late String _kind = _all.keys.firstOrNull ?? '';
  late String _section = _all[_kind]?.first ?? '';
  DateTimeRange? _range;
  bool _sharing = false;
  final _more = <Json>[];
  int _page = 1;
  bool _loadingMore = false;

  Map<String, dynamic> get _query => {'section': _section, if (_range != null) ...{'from': apiDay(_range!.start), 'to': apiDay(_range!.end)}};

  void _choose(VoidCallback change) => setState(() {
        change();
        _more.clear();
        _page = 1;
      });

  Future<void> _share() async {
    setState(() => _sharing = true);
    await runSubmit(context, () async {
      final csv = await ref.read(apiClientProvider).text('/v1/reports/$_kind', query: {..._query, 'format': 'csv'});
      await SharePlus.instance.share(ShareParams(files: [XFile.fromData(utf8.encode(csv), mimeType: 'text/csv')], fileNameOverrides: ['$_kind-$_section-${todayIst()}.csv']));
    });
    if (mounted) setState(() => _sharing = false);
  }

  Future<void> _loadMore() async {
    final kind = _kind, section = _section;
    setState(() => _loadingMore = true);
    await runSubmit(context, () async {
      final p = await ref.read(apiClientProvider).page('/v1/reports/$kind', query: {..._query, 'page': _page + 1, 'limit': _limit});
      if (kind != _kind || section != _section) return;
      _more.addAll(p.items);
      _page++;
    });
    if (mounted) setState(() => _loadingMore = false);
  }

  Widget _chips(List<String> values, String selected, ValueChanged<String> pick) => SizedBox(
        height: 50,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 14), children: [
          for (final v in values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(label: Text(v == 'hr' ? 'HR' : (v == 'requests' ? 'Orders' : (v == 'followups' ? 'Follow-ups' : words(v)))), showCheckmark: false, selected: v == selected, onSelected: (_) => _choose(() => pick(v))),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final me = context.ecoUser;
    if (_all.isEmpty) return Scaffold(appBar: AppBar(title: const Text('Reports')), body: const EmptyView(text: 'No reports for your role', icon: Icons.bar_chart));
    return Scaffold(
      appBar: AppBar(title: const Text('Reports'), actions: [
        IconButton(
          tooltip: 'Choose dates',
          icon: Badge(isLabelVisible: _range != null, child: const Icon(Icons.date_range_outlined)),
          onPressed: () async {
            final r = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 365)), initialDateRange: _range);
            if (r != null) _choose(() => _range = r);
          },
        ),
        if (me.can('reports.export')) IconButton(tooltip: 'Share as CSV', onPressed: _sharing ? null : _share, icon: const Icon(Icons.ios_share)),
      ]),
      body: Column(children: [
        const SizedBox(height: 6),
        if (_all.length > 1)
          _chips(_all.keys.toList(), _kind, (v) {
            _kind = v;
            _section = _all[v]!.first;
          }),
        _chips(_all[_kind]!, _section, (v) => _section = v),
        if (_range != null)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: InputChip(label: Text('${inDate(apiDay(_range!.start))} – ${inDate(apiDay(_range!.end))}'), onDeleted: () => _choose(() => _range = null)),
            ),
          ),
        Expanded(
          child: Loader<Paged>(
            key: ValueKey('$_kind$_section$_range'),
            load: () {
              _more.clear();
              _page = 1;
              return ref.read(apiClientProvider).page('/v1/reports/$_kind', query: {..._query, 'limit': _limit});
            },
            builder: (context, p, _) {
              final rows = [...p.items, ..._more];
              final summary = _json(p.extra['summary']).entries.where((e) => e.value is num).toList();
              const colors = [EcoColors.blue, EcoColors.green, EcoColors.orange, EcoColors.violet];
              return ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 28), children: [
                if (summary.isNotEmpty)
                  SummaryStrip(items: [
                    for (var i = 0; i < summary.length && i < 4; i++) (label: _label(summary[i].key), value: _figure(summary[i].key, summary[i].value as num), color: colors[i]),
                  ]),
                if (rows.isEmpty) const Padding(padding: EdgeInsets.only(top: 30), child: EmptyView(text: 'Nothing to report', hint: 'Choose other dates.', icon: Icons.bar_chart)),
                const SizedBox(height: 4),
                for (final r in rows) _ReportRow(section: _section, row: r),
                if (rows.length < p.total)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton(onPressed: _loadingMore ? null : _loadMore, child: Text(_loadingMore ? 'Loading…' : 'Show more (${rows.length} of ${p.total})')),
                  ),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}

/// "totalNetPayable" -> "Total net payable".
String _label(String key) => key == 'checkinAt' ? 'Checked in' : words(key.replaceAllMapped(RegExp(r'[A-Z]'), (m) => ' ${m[0]!.toLowerCase()}'));

final _moneyKey = RegExp(r'(amount|salary|payable|adjustments)$', caseSensitive: false);

String _figure(String key, num v) {
  if (key.toLowerCase().contains('minutes')) return '${(v / 60).round()} h';
  return RegExp(r'(amount|netpayable)$', caseSensitive: false).hasMatch(key) ? inrShort(v) : NumberFormat.decimalPattern('en_IN').format(v);
}

String _value(String key, Object? v) {
  if (v is bool) return v ? 'Yes' : 'No';
  final text = '$v';
  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) return inDate(text);
  if (RegExp(r'^\d{4}-\d{2}-\d{2}T').hasMatch(text)) return key.endsWith('Time') ? inTime(text) : inDateTime(text);
  if (key == 'month') return monthText(text);
  if (v is num && _moneyKey.hasMatch(key)) return inr(v);
  return RegExp(r'^[a-z]+(_[a-z]+)*$').hasMatch(text) ? words(text) : text;
}

class _ReportRow extends StatelessWidget {
  const _ReportRow({required this.section, required this.row});

  final String section;
  final Json row;

  @override
  Widget build(BuildContext context) {
    final (title, sub) = _rowTitle[section] ?? ('name', 'status');
    // Shown elsewhere on the card, or of no use to a person reading on a phone.
    final skip = {title, sub, 'id', 'status', 'employeeCode', 'distributorCode', 'checkinLat', 'checkinLng', 'version', 'totalWorkingMinutes'};
    final rest = row.entries.where((e) => !skip.contains(e.key) && !e.key.endsWith('Id') && e.value != null && '${e.value}'.isNotEmpty).toList();
    return EcoCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${row[title] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              if (row[sub] != null) Text(_value(sub, row[sub]), style: const TextStyle(color: EcoColors.muted, fontSize: 13)),
            ]),
          ),
          if (row['status'] != null) StatusChip('${row['status']}'),
        ]),
        if (rest.isNotEmpty) ...[
          const Divider(height: 20, color: EcoColors.border),
          LayoutBuilder(
            builder: (context, box) => Wrap(runSpacing: 10, spacing: 10, children: [
              for (final e in rest)
                SizedBox(
                  // Long texts take a whole line.
                  width: '${e.value}'.length > 30 && !'${e.value}'.contains('T') ? box.maxWidth : (box.maxWidth - 10) / 2,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_label(e.key), style: const TextStyle(color: EcoColors.muted, fontSize: 11.5)),
                    const SizedBox(height: 1),
                    Text(_value(e.key, e.value), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  ]),
                ),
            ]),
          ),
        ],
      ]),
    );
  }
}

// ------------------------------------------------------------------ orders summary

class OrdersSummaryScreen extends ConsumerWidget {
  const OrdersSummaryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Orders summary')),
      body: Loader<Json>(
        load: () async => _json(await ref.read(apiClientProvider).get('/v1/dashboard/orders')),
        builder: (context, d, _) {
          final pay = _json(d['payments']);
          final status = _json(d['requestsByStatus']);
          final total = status.values.whereType<num>().fold<num>(0, (a, b) => a + b);
          return ListView(padding: const EdgeInsets.all(14), children: [
            DeskStats([
              StatTile(label: 'Orders', value: '$total', icon: Icons.shopping_bag_outlined, color: EcoColors.blue),
              StatTile(label: 'Units', value: NumberFormat.decimalPattern('en_IN').format(_n(d['totalUnits'])), icon: Icons.inventory_2_outlined, color: EcoColors.violet),
              StatTile(label: '${_n(pay['verifiedCount'])} payments verified', value: inrShort(pay['verifiedAmount']), icon: Icons.verified_outlined, color: EcoColors.green),
              StatTile(label: '${_n(pay['pendingCount'])} payments waiting', value: inrShort(pay['pendingAmount']), icon: Icons.hourglass_empty, color: EcoColors.orange),
            ]),
            DeskPanel(
              title: 'Last 6 months',
              child: DeskBars(rows: _rows(d['trend']), series: const [(key: 'requests', label: 'Orders', color: EcoColors.blueBright), (key: 'verifiedPayments', label: 'Payments verified', color: EcoColors.orange)]),
            ),
            DeskPanel(
              title: 'By status',
              onAction: () => context.openDesk<void>(DeskListScreen(ordersKind)),
              child: Column(children: [
                for (final e in status.entries) _CountRow(words(e.key), _n(e.value), total, StatusChip.colorOf(e.key), onTap: () => context.openDesk<void>(DeskListScreen(ordersKind, filters: {'status': e.key}))),
                if (status.isEmpty) const Text('No orders yet', style: TextStyle(color: EcoColors.muted)),
              ]),
            ),
            if (_rows(d['paymentsByMethod']).isNotEmpty)
              DeskPanel(
                title: 'Payments by method',
                child: Column(children: [
                  for (final m in _rows(d['paymentsByMethod']))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        Expanded(child: Text('${m['key']}'.toUpperCase().replaceAll('_', ' '), style: const TextStyle(fontWeight: FontWeight.w700))),
                        Text('${m['n']} · ${inr(m['amount'])}', style: const TextStyle(color: EcoColors.muted, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                ]),
              ),
            _TopDistributors(_rows(d['topDistributors'])),
          ]);
        },
      ),
    );
  }
}

class _CountRow extends StatelessWidget {
  const _CountRow(this.label, this.count, this.total, this.color, {this.onTap});

  final String label;
  final num count;
  final num total;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            SizedBox(width: 130, child: Text(label, style: const TextStyle(fontSize: 13.5))),
            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(5), child: LinearProgressIndicator(value: total == 0 ? 0 : (count / total).toDouble(), minHeight: 8, color: color, backgroundColor: EcoColors.border))),
            SizedBox(width: 40, child: Text('$count', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800))),
          ]),
        ),
      );
}

class _TopDistributors extends StatelessWidget {
  const _TopDistributors(this.rows);

  final List<Json> rows;

  @override
  Widget build(BuildContext context) => rows.isEmpty
      ? const SizedBox.shrink()
      : DeskPanel(
          title: 'Top distributors',
          child: Column(children: [
            for (final d in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  DeskAvatar('${d['firmName']}', size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${d['firmName']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(joinParts([d['city'], '${d['requests']} orders']), style: const TextStyle(color: EcoColors.muted, fontSize: 12.5)),
                    ]),
                  ),
                  Text('${d['units']} units', style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
              ),
          ]),
        );
}

// ------------------------------------------------------------------ salary rules

/// How salaries are worked out. Only people with the settings permission can change it.
class PayrollRulesScreen extends ConsumerStatefulWidget {
  const PayrollRulesScreen({super.key});

  @override
  ConsumerState<PayrollRulesScreen> createState() => _PayrollRulesScreenState();
}

class _PayrollRulesScreenState extends ConsumerState<PayrollRulesScreen> {
  final _loader = GlobalKey<LoaderState<Json>>();
  static const _modes = {'calendar': 'Days in the month', 'fixed': 'A fixed number of days', 'working': 'Working days only'};

  Future<void> _edit(Json d) async {
    final api = ref.read(apiClientProvider);
    final ok = await context.openDesk<bool>(DeskFormScreen(
      title: 'Salary rules',
      row: d,
      fields: [
        DeskField('calcDaysMode', 'Divide the salary by', type: DeskFieldType.choice, required: true, options: [for (final e in _modes.entries) DeskChoice(e.key, e.value)]),
        DeskField('calcDaysFixed', 'Number of days', type: DeskFieldType.number, required: true, help: '20 to 31', showWhen: (v) => v['calcDaysMode'] == 'fixed'),
        const DeskField('halfDayEnabled', 'Count half days', type: DeskFieldType.toggle),
        DeskField('halfDayMinutes', 'Half day when worked less than (minutes)', type: DeskFieldType.number, required: true, showWhen: (v) => v['halfDayEnabled'] == true),
        const DeskField('absentUnpaid', 'Deduct absent days', type: DeskFieldType.toggle),
        DeskField('paidLeaveTypes', 'Paid leave', type: DeskFieldType.multi, options: deskChoices(const ['casual', 'sick', 'earned', 'other'])),
      ],
      submit: (v, _) => api.put('/v1/settings/payroll', body: {
        'payroll': {
          'calc_days_mode': v['calcDaysMode'],
          if (v['calcDaysFixed'] != null) 'calc_days_fixed': v['calcDaysFixed'],
          'half_day_enabled': v['halfDayEnabled'],
          if (v['halfDayMinutes'] != null) 'half_day_minutes': v['halfDayMinutes'],
          'absent_unpaid': v['absentUnpaid'],
          'paid_leave_types': v['paidLeaveTypes'] ?? <String>[],
        },
      }),
    ));
    if (ok == true && mounted) await _loader.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final edit = context.ecoUser.can('settings.manage');
    return Scaffold(
      appBar: AppBar(title: const Text('Salary rules')),
      body: Loader<Json>(
        key: _loader,
        load: () async => _json(await ref.read(apiClientProvider).get('/v1/settings/payroll')),
        builder: (context, d, _) => ListView(padding: const EdgeInsets.all(14), children: [
          DeskSectionCard(DeskSection('How salaries are worked out', [
            DeskInfo('Salary per day', joinParts([_modes['${d['calcDaysMode']}'], d['calcDaysMode'] == 'fixed' ? '${d['calcDaysFixed']} days' : null])),
            DeskInfo('Half days', d['halfDayEnabled'] == true ? 'Under ${d['halfDayMinutes']} minutes of work' : 'Not counted'),
            DeskInfo('Absent days', d['absentUnpaid'] == true ? 'Deducted' : 'Paid'),
            DeskInfo('Paid leave', (d['paidLeaveTypes'] as List? ?? const []).map(words).join(', ')),
          ])),
          const SizedBox(height: 10),
          if (edit) ElevatedButton.icon(onPressed: () => _edit(d), icon: const Icon(Icons.edit_outlined), label: const Text('Change rules')) else const Text('Only the Super Admin can change these rules.', textAlign: TextAlign.center, style: TextStyle(color: EcoColors.muted)),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------------ dashboards (parts of a home screen)

/// The Sales Manager's figures: GET /v1/dashboard/sales-manager.
class SalesManagerBoard extends StatelessWidget {
  const SalesManagerBoard(this.d, {super.key, required this.orders});

  final Json d;

  /// The company has the orders module.
  final bool orders;

  @override
  Widget build(BuildContext context) {
    void open(DeskKind k, [Map<String, String> f = const {}]) => context.openDesk<void>(DeskListScreen(k, filters: f));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DeskStats([
        StatTile(label: "Today's visits", value: '${d['visitsToday'] ?? 0}', icon: Icons.location_on_outlined, color: EcoColors.green, onTap: () => open(teamVisitsKind)),
        StatTile(label: 'Overdue follow-ups', value: '${d['overdueFollowups'] ?? 0}', icon: Icons.warning_amber_rounded, color: EcoColors.red, onTap: () => open(teamFollowupsKind, {'overdue': 'true'})),
        if (orders) StatTile(label: 'Orders in review', value: '${d['purchaseRequestsToReview'] ?? 0}', icon: Icons.receipt_long_outlined, color: EcoColors.orange, onTap: () => open(ordersKind, {'status': 'submitted'})),
        StatTile(label: 'Calls (7 days)', value: '${d['callsLast7Days'] ?? 0}', icon: Icons.call_outlined, color: EcoColors.blue, onTap: () => open(callsKind)),
      ]),
      DeskPanel(title: 'Last 6 months', child: DeskBars(rows: _rows(d['trend']), series: [const (key: 'visits', label: 'Visits', color: EcoColors.blueBright), if (orders) const (key: 'requests', label: 'Orders', color: EcoColors.orange)])),
      _PeoplePanel(title: 'My sales team', rows: [
        for (final m in _rows(d['team']))
          (name: '${m['name'] ?? ''}', line: '${m['distributors'] ?? 0} distributors · ${m['visitsLast7Days'] ?? 0} visits this week', alert: _n(m['overdueFollowups']) > 0 ? '${m['overdueFollowups']} overdue' : null, onTap: () => open(teamVisitsKind, {'employeeId': '${m['employeeId']}'})),
      ]),
      if (_rows(d['upcomingVisits']).isNotEmpty)
        DeskPanel(
          title: 'Upcoming visits',
          onAction: () => open(teamVisitsKind, {'status': 'scheduled'}),
          child: Column(children: [
            for (final v in _rows(d['upcomingVisits'])) _Line(title: '${v['distributorName']}', subtitle: joinParts([v['employeeName'], v['purpose'], v['city']]), end: inDate(v['visitDate']), onTap: () => context.openDesk<void>(DeskRecordScreen(kind: teamVisitsKind, row: v))),
          ]),
        ),
      if (orders && _rows(d['recentRequests']).isNotEmpty)
        DeskPanel(
          title: 'Recent orders',
          onAction: () => open(ordersKind),
          child: Column(children: [
            for (final r in _rows(d['recentRequests'])) _Line(title: '${r['distributorName']}', subtitle: joinParts([r['requestNo'], '${r['units']} units']), status: '${r['status']}', onTap: () => context.openDesk<void>(DeskRecordScreen(kind: ordersKind, row: r))),
          ]),
        ),
    ]);
  }
}

/// HR's figures: GET /v1/dashboard/hr.
class HrBoard extends StatelessWidget {
  const HrBoard(this.d, {super.key});

  final Json d;

  @override
  Widget build(BuildContext context) {
    void open(DeskKind k, [Map<String, String> f = const {}]) => context.openDesk<void>(DeskListScreen(k, filters: f));
    final people = _n(d['activeEmployees']), present = _n(d['presentToday']), away = _n(d['onLeaveToday']);
    final payroll = _json(d['payroll']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DeskStats([
        StatTile(label: 'Leave to approve', value: '${d['pendingLeaves'] ?? 0}', icon: Icons.beach_access_outlined, color: EcoColors.orange, onTap: () => open(leavesKind)),
        StatTile(label: 'Claims to approve', value: '${d['expensesAwaitingApproval'] ?? 0}', icon: Icons.receipt_long_outlined, color: EcoColors.violet, onTap: () => open(expensesKind)),
        StatTile(label: 'Claims to pay', value: '${d['expensesAwaitingReimbursement'] ?? 0}', icon: Icons.payments_outlined, color: EcoColors.teal, onTap: () => open(expensesKind, {'status': 'approved'})),
        StatTile(label: 'Payroll ${monthText(payroll['month']).split(' ').first}', value: _n(d['payrollTotal']) == 0 ? '—' : inrShort(d['payrollTotal']), icon: Icons.account_balance_outlined, color: EcoColors.blue, onTap: () => open(payrollKind)),
      ]),
      DeskPanel(
        title: "Today's attendance",
        onAction: () => open(staffAttendanceKind),
        child: Column(children: [
          _CountRow('Checked in', present, people, EcoColors.green),
          _CountRow('On leave', away, people, EcoColors.orange),
          _CountRow('Not checked in', (people - present - away).clamp(0, 1 << 30), people, EcoColors.muted),
        ]),
      ),
      DeskPanel(title: 'Average present per day', child: DeskBars(rows: _rows(d['trend']), series: const [(key: 'avgPresentPerDay', label: 'People', color: EcoColors.blueBright)])),
      if (_rows(d['recentLeaves']).isNotEmpty)
        DeskPanel(
          title: 'Recent leave requests',
          onAction: () => open(leavesKind, {'status': ''}),
          child: Column(children: [
            for (final l in _rows(d['recentLeaves']))
              _Line(title: '${l['employeeName']}', subtitle: joinParts([words(l['leaveType']), l['fromDate'] == l['toDate'] ? inDate(l['fromDate']) : '${inDate(l['fromDate'])} – ${inDate(l['toDate'])}']), status: '${l['status']}', onTap: () => context.openDesk<void>(DeskRecordScreen(kind: leavesKind, row: l))),
          ]),
        ),
      if (_rows(d['expensesByCategory']).isNotEmpty)
        DeskPanel(
          title: 'Claims this month',
          child: Column(children: [for (final e in _rows(d['expensesByCategory'])) _Line(title: words(e['category']), subtitle: '${e['claims']} claim${e['claims'] == 1 ? '' : 's'}', end: inr(e['amount']))]),
        ),
      if (_rows(d['upcomingHolidays']).isNotEmpty)
        DeskPanel(
          title: 'Upcoming holidays',
          onAction: () => open(holidaysKind),
          child: Column(children: [for (final h in _rows(d['upcomingHolidays'])) _Line(title: '${h['name']}', subtitle: '', end: inDate(h['holidayDate']))]),
        ),
    ]);
  }
}

/// The Support Manager's figures: GET /v1/dashboard/support-manager. Complaints open in the app's own screens.
class SupportBoard extends StatelessWidget {
  const SupportBoard(this.d, {super.key, required this.onComplaints, required this.onComplaint, required this.onEngineer});

  final Json d;
  final VoidCallback onComplaints;
  final void Function(String id) onComplaint;
  final void Function(String id, String name) onEngineer;

  @override
  Widget build(BuildContext context) {
    final hours = d['avgHoursToClose'];
    final status = _json(d['complaints']);
    final total = status.values.whereType<num>().fold<num>(0, (a, b) => a + b);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DeskStats([
        StatTile(label: 'Waiting for an engineer', value: '${d['awaitingAssignment'] ?? 0}', icon: Icons.assignment_late_outlined, color: EcoColors.orange, onTap: onComplaints),
        StatTile(label: 'Reopened', value: '${d['reopenedEver'] ?? 0}', icon: Icons.replay, color: EcoColors.red, onTap: onComplaints),
        StatTile(label: 'Closed (7 days)', value: '${d['closedLast7Days'] ?? 0}', icon: Icons.check_circle_outline, color: EcoColors.green, onTap: onComplaints),
        StatTile(label: 'Average time to close', value: hours is! num ? '—' : (hours >= 48 ? '${(hours / 24).toStringAsFixed(1)} days' : '$hours h'), icon: Icons.timer_outlined, color: EcoColors.blue),
      ]),
      _PeoplePanel(title: 'My engineers', rows: [
        for (final m in _rows(d['engineers']))
          (name: '${m['name'] ?? ''}', line: '${m['activeJobs'] ?? 0} active jobs · ${m['reportsLast30Days'] ?? 0} reports in 30 days', alert: null, onTap: m['engineerId'] == null ? null : () => onEngineer('${m['engineerId']}', '${m['name'] ?? ''}')),
      ]),
      if (_rows(d['todaysAssignments']).isNotEmpty)
        DeskPanel(
          title: "Today's visits",
          child: Column(children: [
            for (final a in _rows(d['todaysAssignments'])) DeskProgress(label: '${a['name']}${_n(a['inProgress']) > 0 ? ' · at a customer now' : ''}', done: _n(a['completed']), target: _n(a['visits']), color: EcoColors.orange),
          ]),
        ),
      DeskPanel(title: 'Last 6 months', child: DeskBars(rows: _rows(d['trend']), series: const [(key: 'received', label: 'Received', color: EcoColors.orange), (key: 'closed', label: 'Closed', color: EcoColors.green)])),
      if (total > 0)
        DeskPanel(title: 'Complaints by status', onAction: onComplaints, child: Column(children: [for (final e in status.entries) _CountRow(words(e.key), _n(e.value), total, StatusChip.colorOf(e.key))])),
      if (_rows(d['recentComplaints']).isNotEmpty)
        DeskPanel(
          title: 'Recent complaints',
          onAction: onComplaints,
          child: Column(children: [
            for (final c in _rows(d['recentComplaints'])) _Line(title: '${c['customerName']}', subtitle: joinParts([c['complaintNo'], words(c['category']), c['city']]), status: '${c['status']}', onTap: () => onComplaint('${c['id']}')),
          ]),
        ),
    ]);
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.title, required this.subtitle, this.end, this.status, this.onTap});

  final String title;
  final String subtitle;
  final String? end;
  final String? status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (subtitle.isNotEmpty) Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: EcoColors.muted, fontSize: 12.5)),
              ]),
            ),
            const SizedBox(width: 8),
            if (status != null) StatusChip(status) else if (end != null) Text(end!, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          ]),
        ),
      );
}

class _PeoplePanel extends StatelessWidget {
  const _PeoplePanel({required this.title, required this.rows});

  final String title;
  final List<({String name, String line, String? alert, VoidCallback? onTap})> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return DeskPanel(
      title: title,
      child: Column(children: [
        for (final r in rows)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: DeskAvatar(r.name, size: 40),
            title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
            subtitle: Text(r.line, style: const TextStyle(color: EcoColors.muted)),
            onTap: r.onTap,
            trailing: r.alert != null ? Text(r.alert!, style: const TextStyle(color: EcoColors.red, fontWeight: FontWeight.w700, fontSize: 12)) : (r.onTap != null ? const Icon(Icons.chevron_right, color: EcoColors.muted) : null),
          ),
      ]),
    );
  }
}
