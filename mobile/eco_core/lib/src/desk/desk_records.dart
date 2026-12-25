import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../auth/session.dart';
import '../screens/common_screens.dart';
import '../theme/eco_theme.dart';
import '../util/device.dart';
import '../util/format.dart';
import '../widgets/eco_widgets.dart';
import 'desk_form.dart';
import 'desk_widgets.dart';

/// The record engine of the work desk: a [DeskKind] says how one kind of record is listed, shown,
/// created and acted on; [DeskListScreen] and [DeskRecordScreen] draw it.

extension DeskContext on BuildContext {
  ApiClient get ecoApi => ProviderScope.containerOf(this, listen: false).read(apiClientProvider);

  EcoUser get ecoUser => (ProviderScope.containerOf(this, listen: false).read(authControllerProvider) as SignedIn).user;

  /// Opens a screen over the tabs.
  Future<T?> openDesk<T>(Widget screen) => Navigator.of(this, rootNavigator: true).push<T>(MaterialPageRoute(builder: (_) => screen));
}

/// What an action or a create form sends: the record, the form's values and a key that lets the
/// server ignore a repeated tap.
class DeskCall {
  DeskCall(this.api, this.row, this.values, this._key);

  final ApiClient api;
  final Json row;
  final Json values;
  final String _key;

  String get id => '${row['id']}';

  Future<Object?> post(String path, [Json? body]) => api.post(path, body: body ?? values, headers: {'Idempotency-Key': _key});
  Future<Object?> patch(String path, [Json? body]) => api.patch(path, body: body ?? values);
}

class DeskAction {
  const DeskAction(this.label, this.icon, this.run, {this.fields, this.when, this.confirm, this.danger = false, this.main = false, this.closes = false, this.start, this.note});

  final String label;
  final IconData icon;
  final Future<Object?> Function(DeskCall call) run;

  /// Asked for first, in a form.
  final List<DeskField>? fields;

  /// Whether this person may do it to this record now.
  final bool Function(Json row, EcoUser me)? when;
  final String? confirm;
  final bool danger;

  /// Shown as a big button at the bottom of the record.
  final bool main;

  /// The record is gone afterwards.
  final bool closes;

  /// What the form starts with (empty when left out).
  final Json Function(Json row)? start;
  final String Function(Json row)? note;
}

class DeskFilter {
  const DeskFilter(this.key, this.options, {this.initial, this.all = 'All'});

  final String key;
  final List<DeskChoice> options;
  final String? initial;
  final String all;
}

/// One line of a record: hidden when it has no value.
class DeskInfo {
  const DeskInfo(this.label, this.value, {this.phone = false, this.map = false, this.color});

  final String label;
  final Object? value;
  final bool phone;
  final bool map;
  final Color? color;

  bool get empty => value == null || '$value'.trim().isEmpty || '$value' == '—';
}

class DeskSection {
  const DeskSection(this.title, this.lines);

  final String title;
  final List<DeskInfo> lines;
}

typedef DeskFigure = ({String label, String value, Color color});

class DeskKind {
  const DeskKind({
    required this.title,
    required this.path,
    required this.icon,
    required this.name,
    required this.sections,
    this.color = EcoColors.blue,
    this.subtitle,
    this.status,
    this.trailing,
    this.query = const {},
    this.searchHint,
    this.filters = const [],
    this.dates = false,
    this.paged = true,
    this.createLabel,
    this.createFields,
    this.create,
    this.detail,
    this.actions = const [],
    this.listActions = const [],
    this.figures,
    this.extra,
    this.empty,
    this.emptyHint,
  });

  final String title;
  final String path;
  final IconData icon;
  final Color color;
  final String Function(Json row) name;
  final String Function(Json row)? subtitle;
  final String? Function(Json row)? status;
  final String Function(Json row)? trailing;
  final Map<String, dynamic> query;

  /// null: the list has no search box (the server does not search it).
  final String? searchHint;
  final List<DeskFilter> filters;

  /// The list takes `from` and `to` days.
  final bool dates;

  /// false: the endpoint returns everything at once.
  final bool paged;
  final String? createLabel;
  final List<DeskField>? createFields;
  final Future<Object?> Function(DeskCall call)? create;

  /// Loads the full record; without it the list row is shown.
  final Future<Json> Function(ApiClient api, Json row)? detail;
  final List<DeskSection> Function(Json row) sections;
  final List<DeskAction> actions;

  /// Actions on the whole list (e.g. generate payroll).
  final List<DeskAction> listActions;

  /// Figures over the list, from the response's `summary`.
  final List<DeskFigure> Function(Json summary)? figures;

  /// More content under the record's details.
  final List<Widget> Function(BuildContext context, Json row)? extra;
  final String? empty;
  final String? emptyHint;
}

/// Runs [action] with its form or confirmation; true when it was done.
Future<bool> runDeskAction(BuildContext context, DeskAction action, Json row) async {
  final api = context.ecoApi;
  if (action.fields != null) {
    return await context.openDesk<bool>(DeskFormScreen(
          title: action.label,
          fields: action.fields!,
          row: action.start?.call(row) ?? const {},
          note: action.note?.call(row),
          submitLabel: action.label,
          danger: action.danger,
          submit: (values, key) => action.run(DeskCall(api, row, values, key)),
        )) ??
        false;
  }
  if (!await confirmDialog(context, title: '${action.label}?', message: action.confirm ?? 'Do you want to continue?', confirm: action.label, danger: action.danger)) return false;
  if (!context.mounted) return false;
  Object? result;
  final done = await runSubmit(context, () async => result = await action.run(DeskCall(api, row, {}, SubmitKey().value)), success: '${action.label}: done');
  if (context.mounted) await showOneTimePassword(context, result);
  return done;
}

/// A searchable, filterable list of one kind of record.
class DeskListScreen extends ConsumerStatefulWidget {
  const DeskListScreen(this.kind, {super.key, this.filters = const {}, this.title});

  final DeskKind kind;

  /// Filters to open with instead of the kind's own (a dashboard figure opens its list).
  final Map<String, String> filters;
  final String? title;

  @override
  ConsumerState<DeskListScreen> createState() => _DeskListScreenState();
}

class _DeskListScreenState extends ConsumerState<DeskListScreen> {
  static const _limit = 25;

  final _scroll = ScrollController();
  final _filters = <String, String>{};
  final _rows = <Json>[];
  Json _summary = const {};
  DateTimeRange? _range;
  Timer? _debounce;
  String _search = '';
  int _page = 0;
  int _total = 0;
  bool _loading = true;
  bool _more = false;
  Object? _error;
  int _ticket = 0;

  DeskKind get k => widget.kind;

  @override
  void initState() {
    super.initState();
    for (final f in k.filters) {
      if (f.initial != null) _filters[f.key] = f.initial!;
    }
    for (final e in widget.filters.entries) {
      e.value.isEmpty ? _filters.remove(e.key) : _filters[e.key] = e.value;
    }
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _loadMore();
    });
    _reload(spinner: false);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Map<String, dynamic> _query(int page) => {
        ...k.query,
        ..._filters,
        if (_range != null) ...{'from': apiDay(_range!.start), 'to': apiDay(_range!.end)},
        if (k.paged) ...{'page': page, 'limit': _limit, if (k.searchHint != null) 'search': _search},
      };

  Future<void> _reload({bool spinner = true}) async {
    final mine = ++_ticket;
    if (spinner) setState(() => _loading = true);
    try {
      final page = await ref.read(apiClientProvider).page(k.path, query: _query(1));
      if (!mounted || mine != _ticket) return;
      setState(() {
        _rows
          ..clear()
          ..addAll(page.items);
        _summary = page.extra['summary'] is Map ? Json.from(page.extra['summary'] as Map) : const {};
        _total = page.total;
        _page = 1;
        _loading = false;
        _more = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || mine != _ticket) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    }
  }

  Future<void> _loadMore() async {
    if (!k.paged || _loading || _more || _error != null || _rows.length >= _total) return;
    final mine = _ticket;
    setState(() => _more = true);
    try {
      final page = await ref.read(apiClientProvider).page(k.path, query: _query(_page + 1));
      if (!mounted || mine != _ticket) return;
      setState(() {
        _rows.addAll(page.items);
        _total = page.items.isEmpty ? _rows.length : page.total;
        _page++;
        _more = false;
      });
    } catch (_) {
      if (mounted) setState(() => _more = false);
    }
  }

  Future<void> _create() async {
    final api = ref.read(apiClientProvider);
    final done = await context.openDesk<bool>(DeskFormScreen(
      title: k.createLabel ?? 'Add',
      fields: k.createFields!,
      submitLabel: k.createLabel ?? 'Add',
      submit: (values, key) => k.create!(DeskCall(api, const {}, values, key)),
    ));
    if (done == true && mounted) {
      showSnack(context, 'Saved');
      await _reload();
    }
  }

  Future<void> _open(Json row) async {
    await context.openDesk<void>(DeskRecordScreen(kind: k, row: row));
    if (mounted) await _reload(spinner: false);
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime(now.year + 1, 12, 31), initialDateRange: _range);
    if (r == null || !mounted) return;
    _range = r;
    await _reload();
  }

  List<Json> get _shown {
    // Lists the server returns whole are searched on the phone.
    if (k.paged || _search.isEmpty) return _rows;
    final needle = _search.toLowerCase();
    return _rows.where((r) => '${k.name(r)} ${k.subtitle?.call(r) ?? ''}'.toLowerCase().contains(needle)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _shown;
    final figures = k.figures == null || _summary.isEmpty ? const <DeskFigure>[] : k.figures!(_summary);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? k.title),
        actions: [
          if (k.dates) IconButton(tooltip: 'Choose dates', onPressed: _pickRange, icon: Badge(isLabelVisible: _range != null, child: const Icon(Icons.date_range_outlined))),
          for (final a in k.listActions)
            IconButton(
              tooltip: a.label,
              icon: Icon(a.icon),
              onPressed: () async {
                if (await runDeskAction(context, a, const {}) && context.mounted) {
                  showSnack(context, '${a.label}: done');
                  await _reload();
                }
              },
            ),
        ],
      ),
      floatingActionButton: k.create == null
          ? null
          : FloatingActionButton.extended(heroTag: null, backgroundColor: EcoColors.orange, foregroundColor: Colors.white, onPressed: _create, icon: const Icon(Icons.add), label: Text(k.createLabel ?? 'Add')),
      body: Column(children: [
        if (k.searchHint != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: TextField(
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(hintText: k.searchHint, prefixIcon: const Icon(Icons.search), isDense: true),
              onChanged: (v) {
                setState(() => _search = v.trim());
                if (!k.paged) return;
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 450), _reload);
              },
            ),
          ),
        for (final f in k.filters)
          SizedBox(
            height: 50,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 14), children: [
              for (final o in [DeskChoice('', f.all), ...f.options])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(o.label),
                    showCheckmark: false,
                    selected: (_filters[f.key] ?? '') == o.value,
                    onSelected: (_) {
                      o.value.isEmpty ? _filters.remove(f.key) : _filters[f.key] = o.value;
                      _reload();
                    },
                  ),
                ),
            ]),
          ),
        if (_range != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                avatar: const Icon(Icons.date_range, size: 18),
                label: Text('${inDate(apiDay(_range!.start))} – ${inDate(apiDay(_range!.end))}'),
                onDeleted: () {
                  _range = null;
                  _reload();
                },
              ),
            ),
          ),
        Expanded(
          child: _loading
              ? const DeskSkeleton()
              : _error != null
                  ? SingleChildScrollView(child: ErrorView(error: _error!, onRetry: _reload))
                  : RefreshIndicator(
                      onRefresh: () => _reload(spinner: false),
                      child: ListView.builder(
                        controller: _scroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
                        itemCount: rows.length + 2,
                        itemBuilder: (_, i) {
                          if (i == 0) return figures.isEmpty ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(bottom: 6), child: SummaryStrip(items: figures));
                          if (i <= rows.length) return DeskTile(kind: k, row: rows[i - 1], onTap: () => _open(rows[i - 1]));
                          if (rows.isEmpty) return Padding(padding: const EdgeInsets.only(top: 40), child: EmptyView(text: _search.isEmpty ? k.empty ?? 'No ${k.title.toLowerCase()} here' : 'Nothing matches "$_search"', hint: _search.isEmpty ? k.emptyHint : 'Try another word.', icon: _search.isEmpty ? k.icon : Icons.search_off));
                          if (_more) return const Padding(padding: EdgeInsets.all(14), child: Center(child: CircularProgressIndicator()));
                          return Padding(padding: const EdgeInsets.all(12), child: Text(k.paged ? '${rows.length} of $_total' : '${rows.length} in all', textAlign: TextAlign.center, style: const TextStyle(color: EcoColors.muted, fontSize: 12)));
                        },
                      ),
                    ),
        ),
      ]),
    );
  }
}

class DeskTile extends StatelessWidget {
  const DeskTile({super.key, required this.kind, required this.row, this.onTap});

  final DeskKind kind;
  final Json row;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final name = kind.name(row);
    final sub = kind.subtitle?.call(row) ?? '';
    final status = kind.status?.call(row);
    final trailing = kind.trailing?.call(row) ?? '';
    return EcoCard(
      onTap: onTap,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        DeskAvatar(name),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name.isEmpty ? '—' : name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: EcoColors.muted, fontSize: 13, height: 1.3))),
            if (status != null || trailing.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Row(children: [
                  if (status != null) StatusChip(status),
                  const SizedBox(width: 8),
                  Expanded(child: Text(trailing, textAlign: TextAlign.end, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }
}

/// One record: who or what it is, what can be done with it, and its details.
class DeskRecordScreen extends ConsumerStatefulWidget {
  const DeskRecordScreen({super.key, required this.kind, required this.row});

  final DeskKind kind;
  final Json row;

  @override
  ConsumerState<DeskRecordScreen> createState() => _DeskRecordScreenState();
}

class _DeskRecordScreenState extends ConsumerState<DeskRecordScreen> {
  late Json _row = widget.row;
  late bool _loading = widget.kind.detail != null;
  Object? _error;
  int _version = 0;

  @override
  void initState() {
    super.initState();
    if (widget.kind.detail != null) _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final full = await widget.kind.detail!(ref.read(apiClientProvider), _row);
      if (mounted) {
        setState(() {
          _row = {..._row, ...full};
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _run(DeskAction action) async {
    if (!await runDeskAction(context, action, _row) || !mounted) return;
    showSnack(context, '${action.label}: done');
    // Without a detail endpoint the row is out of date now: back to the refreshed list.
    if (action.closes || widget.kind.detail == null) {
      Navigator.pop(context);
      return;
    }
    await _load();
    if (mounted) setState(() => _version++);
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.kind;
    final me = context.ecoUser;
    final actions = k.actions.where((a) => a.when?.call(_row, me) ?? true).toList();
    final main = actions.where((a) => a.main).take(2).toList();
    final rest = actions.where((a) => !main.contains(a)).toList();
    final status = k.status?.call(_row);
    final sub = k.subtitle?.call(_row) ?? '';
    final trailing = k.trailing?.call(_row) ?? '';
    return Scaffold(
      appBar: AppBar(
        title: Text(k.title),
        bottom: _loading ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator(minHeight: 3, color: EcoColors.orange, backgroundColor: Colors.transparent)) : null,
      ),
      bottomNavigationBar: main.isEmpty
          ? null
          : DeskBottomBar(children: [
              // The button that says no is on the left, like the approval screens.
              for (final a in main.reversed)
                a.danger
                    ? OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), foregroundColor: EcoColors.red, side: const BorderSide(color: EcoColors.red)),
                        onPressed: () => _run(a),
                        icon: Icon(a.icon, size: 20),
                        label: FittedBox(child: Text(a.label)),
                      )
                    : ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: a.label.startsWith('Approve') || a.label.startsWith('Verify') ? EcoColors.green : null),
                        onPressed: () => _run(a),
                        icon: Icon(a.icon, size: 20),
                        label: FittedBox(child: Text(a.label)),
                      ),
            ]),
      body: RefreshIndicator(
        onRefresh: k.detail == null ? () async {} : _load,
        child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(14, 8, 14, 32), children: [
          EcoCard(
            padding: const EdgeInsets.all(16),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              DeskAvatar(k.name(_row), size: 54),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(k.name(_row), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.2)),
                  if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(sub, style: const TextStyle(color: EcoColors.muted, height: 1.35))),
                  const SizedBox(height: 10),
                  Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (status != null) StatusChip(status),
                    if (trailing.isNotEmpty) Text(trailing, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  ]),
                ]),
              ),
            ]),
          ),
          if (rest.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final a in rest)
                  ActionChip(
                    avatar: Icon(a.icon, size: 18, color: a.danger ? EcoColors.red : EcoColors.blue),
                    label: Text(a.label, style: TextStyle(color: a.danger ? EcoColors.red : EcoColors.blue, fontWeight: FontWeight.w700)),
                    backgroundColor: Colors.white,
                    side: BorderSide(color: (a.danger ? EcoColors.red : EcoColors.blue).withValues(alpha: 0.3)),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    onPressed: () => _run(a),
                  ),
              ]),
            ),
          if (_error != null) EcoCard(child: Row(children: [const Icon(Icons.cloud_off, color: EcoColors.amber), const SizedBox(width: 10), Expanded(child: Text('Could not load all details. $_error')), TextButton(onPressed: _load, child: const Text('Retry'))])),
          for (final s in k.sections(_row)) DeskSectionCard(s),
          if (k.extra != null)
            KeyedSubtree(key: ValueKey('extra$_version'), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: k.extra!(context, _row))),
        ]),
      ),
    );
  }
}

class DeskSectionCard extends StatelessWidget {
  const DeskSectionCard(this.section, {super.key});

  final DeskSection section;

  @override
  Widget build(BuildContext context) {
    final lines = section.lines.where((l) => !l.empty).toList();
    if (lines.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle(section.title),
      EcoCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Column(children: [
          for (final l in lines)
            InkWell(
              onTap: l.phone ? () => openPhone('${l.value}') : (l.map ? () => openMaps('${l.value}') : null),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 118, child: Text(l.label, style: const TextStyle(color: EcoColors.muted, fontSize: 13))),
                  Expanded(child: Text('${l.value}', style: TextStyle(fontWeight: FontWeight.w600, height: 1.3, color: l.color ?? (l.phone || l.map ? EcoColors.blueBright : EcoColors.text)))),
                  if (l.phone || l.map) Icon(l.phone ? Icons.call : Icons.directions, size: 18, color: EcoColors.blueBright),
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }
}
