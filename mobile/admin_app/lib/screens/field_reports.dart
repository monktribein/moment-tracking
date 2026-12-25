import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/resource.dart';
import '../ui/widgets.dart';
import 'field.dart';

const _a = '/lead-collection/admin';

Json _map(Object? v) => v is Map ? Json.from(v) : <String, dynamic>{};
String _text(Object? v) => '${v ?? ''}'.trim();
String _place(Json at) => {for (final k in ['city', 'district', 'state']) _text(at[k])}.where((x) => x.isNotEmpty).join(', ');

/// A CSV cell. One that a spreadsheet would run as a formula is kept as text.
String csvCell(Object? value) {
  var text = '${value ?? ''}';
  if (RegExp(r'^[=+\-@\t\r]').hasMatch(text)) text = "'$text";
  return RegExp('[",\r\n]').hasMatch(text) ? '"${text.replaceAll('"', '""')}"' : text;
}

String toCsv(List<String> headers, List<List<Object?>> rows) => [headers, ...rows].map((r) => '${r.map(csvCell).join(',')}\r\n').join();

/// The server calls the last stage of a lead `converted`; the app shows it as Dispatch.
String _stage(Object? status) => status == 'converted' ? 'Dispatch' : words(status);

/// One person of the field team with today's shift and their totals.
class FieldAgentRow {
  FieldAgentRow(this.staff, this.today, this.totals);

  final Json staff;
  final Json? today;
  final Json totals;

  String get duty => today?['checkedOut'] == true ? 'Checked out' : (today?['checkedIn'] == true ? 'On duty' : 'Not checked in');
  Color get dutyColor => switch (duty) { 'On duty' => AppColors.green, 'Checked out' => AppColors.blue, _ => AppColors.amber };
}

/// Reports of the field team: every lead, and every agent with attendance and distance. Both can be shared as CSV.
class FieldReportsScreen extends StatefulWidget {
  const FieldReportsScreen({super.key});

  @override
  State<FieldReportsScreen> createState() => _FieldReportsScreenState();
}

class _FieldReportsScreenState extends State<FieldReportsScreen> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 2, vsync: this)..addListener(() => setState(() {}));
  final _leads = GlobalKey<_LeadsReportState>();
  final _agents = GlobalKey<_AgentsReportState>();
  bool _exporting = false;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      final leads = _tabs.index == 0;
      final csv = leads ? await _leads.currentState?.csv() : _agents.currentState?.csv();
      if (csv == null) {
        if (mounted) toast(context, 'There is nothing to share yet', error: true);
      } else {
        final name = 'field-tracking-${leads ? 'leads' : 'agents'}-${isoDay(DateTime.now())}.csv';
        await SharePlus.instance.share(ShareParams(files: [XFile.fromData(utf8.encode(csv), mimeType: 'text/csv')], fileNameOverrides: [name]));
      }
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
    if (mounted) setState(() => _exporting = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Field reports'),
          actions: [
            _exporting
                ? const Padding(padding: EdgeInsets.all(16), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
                : IconButton(tooltip: 'Share CSV', onPressed: _export, icon: const Icon(Icons.ios_share)),
          ],
          bottom: TabBar(controller: _tabs, tabs: const [Tab(text: 'Leads'), Tab(text: 'Field agents')]),
        ),
        body: TabBarView(controller: _tabs, children: [_LeadsReport(key: _leads), _AgentsReport(key: _agents)]),
      );
}

class _Search extends StatelessWidget {
  const _Search(this.hint, this.onChanged);

  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(hintText: hint, prefixIcon: const Icon(Icons.search), contentPadding: const EdgeInsets.symmetric(vertical: 12)),
      );
}

/// A row of choices; null is "all".
class _Chips extends StatelessWidget {
  const _Chips(this.options, this.selected, this.onSelected);

  final Map<String?, String> options;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final o in options.entries)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(label: Text(o.value), showCheckmark: false, selected: o.key == selected, onSelected: (_) => onSelected(o.key)),
            ),
        ]),
      );
}

// ------------------------------------------------------------------ leads

class _LeadsReport extends StatefulWidget {
  const _LeadsReport({super.key});

  @override
  State<_LeadsReport> createState() => _LeadsReportState();
}

class _LeadsReportState extends State<_LeadsReport> with AutomaticKeepAliveClientMixin {
  static const _limit = 25;

  /// The server gives at most 100 rows a page; this many pages go into one CSV.
  static const _csvPages = 50;

  final _rows = <Json>[];
  Json? _stats;
  String? _status;
  String? _interest;
  String _search = '';
  Timer? _debounce;
  int _total = 0;
  int _page = 0;
  bool _loading = true;
  String? _error;
  int _generation = 0;

  @override
  bool get wantKeepAlive => true;

  Json get _filters => {'status': _status, 'interest': _interest, 'search': _search};

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _reload() => Future.wait([_load(1), _loadStats()]);

  Future<void> _loadStats() async {
    try {
      final stats = await context.api.getMap('$_a/leads/stats');
      if (mounted) setState(() => _stats = stats);
    } catch (_) {
      // The list below says what is wrong.
    }
  }

  Future<void> _load(int page) async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await context.api.list('$_a/leads', query: {..._filters, 'page': page, 'limit': _limit});
      if (!mounted || generation != _generation) return;
      setState(() {
        if (page == 1) _rows.clear();
        _rows.addAll(res.items);
        _total = res.total;
        _page = page;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  void _filter(VoidCallback change) {
    setState(change);
    _load(1);
  }

  void _typed(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _filter(() => _search = text.trim()));
  }

  /// Every lead that matches the filters, not only the ones on the screen. Null when there are none.
  Future<String?> csv() async {
    final api = context.api;
    final query = _filters;
    final all = <Json>[];
    var total = 0;
    for (var page = 1; page <= _csvPages; page++) {
      final res = await api.list('$_a/leads', query: {...query, 'page': page, 'limit': 100});
      all.addAll(res.items);
      total = res.total;
      if (res.items.isEmpty || all.length >= total) break;
    }
    if (all.isEmpty) return null;
    if (mounted && all.length < total) toast(context, 'The file has the newest ${all.length} of $total leads. Use a filter for the rest.');
    return toCsv(
      const ['Shop', 'Owner', 'Phone', 'City', 'District', 'State', 'Interest', 'Assigned agent', 'Added by', 'Added on', 'Field visited', 'Status'],
      [
        for (final l in all)
          [
            l['name'], _map(l['contact'])['ownerName'], _map(l['contact'])['phone'], _map(l['location'])['city'], _map(l['location'])['district'], _map(l['location'])['state'], //
            l['interest'], l['assignedAgentName'], l['capturedByName'], day(l['capturedAt'] ?? l['createdAt']), l['fieldVerified'] == true ? 'Yes' : 'No', _stage(l['status']),
          ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = _stats;
    String stat(String key) => s == null ? '–' : number(s[key] ?? 0);
    final filtered = _status != null || _interest != null || _search.isNotEmpty;
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 14, 16, 28), children: [
        StatGrid([
          StatCard(label: s == null ? 'Total leads' : 'Total · ${s['capturedLast7Days'] ?? 0} in 7 days', value: stat('total'), icon: Icons.assignment_outlined, color: AppColors.blue),
          StatCard(label: 'Waiting for review', value: stat('pending'), icon: Icons.schedule, color: AppColors.amber),
          StatCard(label: 'Approved', value: stat('approved'), icon: Icons.check_circle_outline, color: AppColors.green),
          StatCard(label: 'Dispatch', value: stat('converted'), icon: Icons.celebration_outlined, color: AppColors.violet),
        ]),
        const SizedBox(height: 14),
        _Search('Shop, owner, phone, city', _typed),
        const SizedBox(height: 8),
        _Chips(const {null: 'All', 'pending': 'Pending', 'approved': 'Approved', 'converted': 'Dispatch', 'rejected': 'Rejected'}, _status, (v) => _filter(() => _status = v)),
        _Chips(const {null: 'Any interest', 'Interested': 'Interested', 'Follow-up Required': 'Follow-up', 'Not Interested': 'Not interested'}, _interest, (v) => _filter(() => _interest = v)),
        if (_error == null && !(_loading && _page == 0)) SectionHeader('${count(number(_total), 'lead')}${filtered ? ' match' : ''}'),
        if (_loading && _page <= 1) const LinearProgressIndicator(minHeight: 2),
        if (_error != null)
          EmptyState(_error!, icon: Icons.cloud_off, action: 'Try again', onAction: () => _load(1))
        else if (_rows.isEmpty && !_loading)
          EmptyState(filtered ? 'No lead matches. Try another search or filter.' : 'Leads your team adds show here.', icon: filtered ? Icons.search_off : Icons.assignment_outlined)
        else ...[
          for (final l in _rows) _LeadRow(l),
          if (_rows.length < _total && _page > 0) OutlinedButton(onPressed: _loading ? null : () => _load(_page + 1), child: Text(_loading ? 'Loading…' : 'Show more (${_rows.length} of $_total)')),
        ],
      ]),
    );
  }
}

class _LeadRow extends StatelessWidget {
  const _LeadRow(this.lead);

  final Json lead;

  @override
  Widget build(BuildContext context) {
    final contact = _map(lead['contact']);
    final agent = _text(lead['assignedAgentName']);
    final owner = [contact['ownerName'], contact['phone']].map(_text).where((x) => x.isNotEmpty).join(' · ');
    final place = _place(_map(lead['location']));
    return AppCard(
      onTap: () => push(context, RecordScreen(resource: leadsResource(), row: lead)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(_text(lead['name']).isEmpty ? '—' : _text(lead['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
          const SizedBox(width: 8),
          StatusPill(lead['status'] == 'converted' ? 'Dispatch' : lead['status']),
        ]),
        if (owner.isNotEmpty) Text(owner, style: const TextStyle(fontSize: 13)),
        if (place.isNotEmpty) Text(place, style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
        const SizedBox(height: 8),
        Wrap(spacing: 14, runSpacing: 4, children: [
          _Fact(Icons.person_pin_circle_outlined, agent.isEmpty ? 'Unassigned' : agent, agent.isEmpty ? AppColors.red : AppColors.muted),
          if (_text(lead['interest']).isNotEmpty) _Fact(Icons.flag_outlined, _text(lead['interest']), statusColor(lead['interest'])),
          _Fact(Icons.event_outlined, day(lead['capturedAt'] ?? lead['createdAt'])),
          if (lead['fieldVerified'] == true) const _Fact(Icons.verified_outlined, 'Visited', AppColors.green),
        ]),
      ]),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.text, [this.color = AppColors.muted]);

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 4),
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600))),
      ]);
}

// ------------------------------------------------------------------ agents

class _AgentsReport extends StatefulWidget {
  const _AgentsReport({super.key});

  @override
  State<_AgentsReport> createState() => _AgentsReportState();
}

class _AgentsReportState extends State<_AgentsReport> with AutomaticKeepAliveClientMixin {
  static const _roles = {'field_agent', 'field_supervisor'};

  List<FieldAgentRow> _all = [];
  String _search = '';
  String? _role;
  String? _duty;
  String? _status;

  @override
  bool get wantKeepAlive => true;

  Future<List<FieldAgentRow>> _load() async {
    final api = context.api;
    final summary = api.getMap('$_a/attendance/summary');
    // A failure is reported when it is awaited below, not while the pages are still loading.
    summary.ignore();
    final staff = <Json>[];
    for (var page = 1; page <= 50; page++) {
      final res = await api.list('$_a/users', query: {'page': page, 'limit': 100});
      staff.addAll(res.items);
      if (res.items.isEmpty || staff.length >= res.total) break;
    }
    final today = _map((await summary)['todayMap']), totals = _map((await summary)['summaryMap']);
    return _all = [
      for (final s in staff)
        if (_roles.contains(s['role']) || today[s['_id']] != null) FieldAgentRow(s, today[s['_id']] == null ? null : _map(today[s['_id']]), _map(totals[s['_id']])),
    ];
  }

  List<FieldAgentRow> get _shown => [
        for (final r in _all)
          if ((_role == null || r.staff['role'] == _role) &&
              (_duty == null || r.duty == _duty) &&
              (_status == null || r.staff['status'] == _status) &&
              (_search.isEmpty || ['name', 'phone', 'employeeCode', 'district', 'state'].any((k) => _text(r.staff[k]).toLowerCase().contains(_search))))
            r,
      ];

  String? csv() {
    final rows = _shown;
    if (rows.isEmpty) return null;
    return toCsv(
      const ['Employee code', 'Name', 'Mobile', 'Role', 'District', 'State', 'Status', 'Leads', 'Today', 'Check-in', 'Check-out', 'Hours', 'Distance (km)', 'Days present', 'Last present'],
      [
        for (final r in rows)
          [
            r.staff['employeeCode'], r.staff['name'], r.staff['phone'], words(r.staff['role']), r.staff['district'], r.staff['state'], words(r.staff['status']), r.staff['leadCount'] ?? 0, r.duty, //
            r.today?['checkInTime'] == null ? '' : dateTime(r.today!['checkInTime']), r.today?['checkOutTime'] == null ? '' : dateTime(r.today!['checkOutTime']),
            r.today?['totalWorkingMinutes'] == null ? '' : minutes(r.today!['totalWorkingMinutes']), r.today?['distanceKm'] == null ? '' : km(r.today!['distanceKm']), r.totals['daysPresent'] ?? 0,
            r.totals['lastAttendanceDate'] == null ? '' : day(r.totals['lastAttendanceDate']),
          ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Loader<List<FieldAgentRow>>(
      load: _load,
      builder: (context, all, _) {
        final rows = _shown;
        int duty(String d) => all.where((r) => r.duty == d).length;
        final filtered = _role != null || _duty != null || _status != null || _search.isNotEmpty;
        void tap(String d) => setState(() => _duty = _duty == d ? null : d);
        return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 14, 16, 28), children: [
          StatGrid([
            StatCard(label: 'Field team', value: number(all.length), icon: Icons.groups_outlined, color: AppColors.blue),
            StatCard(label: 'On duty now', value: number(duty('On duty')), icon: Icons.event_available_outlined, color: AppColors.green, onTap: () => tap('On duty')),
            StatCard(label: 'Checked out', value: number(duty('Checked out')), icon: Icons.logout, color: AppColors.accent, onTap: () => tap('Checked out')),
            StatCard(label: 'Not checked in', value: number(duty('Not checked in')), icon: Icons.person_off_outlined, color: AppColors.amber, onTap: () => tap('Not checked in')),
          ]),
          const SizedBox(height: 14),
          _Search('Name, mobile, code, district', (v) => setState(() => _search = v.trim().toLowerCase())),
          const SizedBox(height: 8),
          _Chips(const {null: 'Everyone', 'On duty': 'On duty', 'Checked out': 'Checked out', 'Not checked in': 'Not checked in'}, _duty, (v) => setState(() => _duty = v)),
          _Chips(const {null: 'All roles', 'field_agent': 'Field agents', 'field_supervisor': 'Supervisors'}, _role, (v) => setState(() => _role = v)),
          _Chips(const {null: 'Any status', 'active': 'Active', 'suspended': 'Suspended'}, _status, (v) => setState(() => _status = v)),
          SectionHeader('${rows.length} ${rows.length == 1 ? 'person' : 'people'} · ${count(number(rows.fold<num>(0, (n, r) => n + (r.staff['leadCount'] as num? ?? 0))), 'lead')}'),
          if (rows.isEmpty) EmptyState(filtered ? 'Nobody matches. Try another search or filter.' : 'Add field agents under Field staff.', icon: Icons.groups_outlined),
          for (final r in rows) _AgentCard(r),
        ]);
      },
    );
  }
}

class _AgentCard extends StatelessWidget {
  const _AgentCard(this.row);

  final FieldAgentRow row;

  Widget _figure(String value, String label) => Expanded(
        child: Column(children: [
          FittedBox(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5))),
          Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 11)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = row.staff, t = row.today;
    final suspended = s['status'] == 'suspended';
    return AppCard(
      onTap: () => push(context, AgentScreen(agent: s)),
      child: Column(children: [
        Row(children: [
          Avatar(_text(s['name']), color: row.dutyColor),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_text(s['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              Text([words(s['role']), _text(s['employeeCode']), _text(s['district'])].where((x) => x.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
            ]),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(color: (suspended ? AppColors.red : row.dutyColor).withValues(alpha: 0.11), borderRadius: BorderRadius.circular(30)),
            child: Text(suspended ? 'Suspended' : row.duty, style: TextStyle(color: suspended ? AppColors.red : row.dutyColor, fontSize: 11, fontWeight: FontWeight.w800)),
          ),
        ]),
        const Divider(height: 22, color: AppColors.line),
        Row(children: [
          _figure('${s['leadCount'] ?? 0}', 'Leads'),
          _figure(t?['totalWorkingMinutes'] == null ? '—' : minutes(t!['totalWorkingMinutes']), 'Today'),
          _figure(t?['distanceKm'] == null ? '—' : '${km(t!['distanceKm'])} km', 'Distance'),
          _figure('${row.totals['daysPresent'] ?? 0}', 'Days present'),
        ]),
      ]),
    );
  }
}
