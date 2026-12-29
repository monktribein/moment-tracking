import 'dart:async';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import 'form.dart';
import 'widgets.dart';

/// One thing an admin can do with a record.
class RecordAction {
  const RecordAction(this.label, this.icon, this.run, {this.fields, this.when, this.confirmText, this.danger = false, this.closes = false, this.row});

  final String label;
  final IconData icon;
  final Future<Object?> Function(Api api, Json row, Json values) run;

  /// Fields to ask for first (a form opens).
  final List<Field>? fields;
  final bool Function(Json row)? when;
  final String? confirmText;
  final bool danger;

  /// The record is gone afterwards (delete).
  final bool closes;

  /// Values the form starts with, when they differ from the record.
  final Json Function(Json row)? row;
}

/// Runs an action with its form or confirmation. Returns true when it was done. [sent] is called when nothing
/// more is asked of the person, so the screen can show the result at once; [refused] when the server said no.
Future<bool> runAction(BuildContext context, RecordAction action, Json row, {VoidCallback? sent, VoidCallback? refused}) async {
  final api = context.api;
  if (action.fields != null) {
    final done = await push<bool>(
          context,
          FormScreen(
            title: action.label,
            fields: action.fields!,
            row: action.row?.call(row) ?? row,
            submitLabel: action.label,
            submit: (values) => action.run(api, row, values),
          ),
        ) ??
        false;
    if (done && context.mounted) sent?.call();
    return done;
  }
  if (action.confirmText != null && !await confirm(context, action.label, action.confirmText!, ok: action.label, danger: action.danger)) return false;
  if (!context.mounted) return false;
  sent?.call();
  try {
    final result = await action.run(api, row, const {});
    if (!context.mounted) return true;
    await showTemporaryPassword(context, result);
    if (context.mounted) toast(context, '${action.label}: done');
    return true;
  } catch (e) {
    refused?.call();
    if (context.mounted) toast(context, '$e', error: true);
    return false;
  }
}

class ListFilter {
  const ListFilter(this.key, this.label, this.options, {this.initial, this.allLabel, this.query});

  final String key;
  final String label;
  final List<Choice> options;
  final String? initial;
  final String? allLabel;

  /// What the server is asked for a choice, when that is not simply [key] = the choice.
  final Map<String, dynamic> Function(String choice)? query;
}

/// How one kind of record is listed, shown, created and acted on.
class Resource {
  const Resource({
    required this.title,
    required this.path,
    required this.icon,
    required this.name,
    this.color = AppColors.primary,
    this.subtitle,
    this.status,
    this.trailing,
    this.query = const {},
    this.searchable = true,
    this.filters = const [],
    this.paged = true,
    this.createLabel,
    this.createFields,
    this.create,
    this.detail,
    this.actions = const [],
    this.listActions = const [],
    this.extra,
    this.header,
    this.emptyText,
  });

  final String title;
  final String path;
  final IconData icon;
  final Color color;
  final String Function(Json row) name;
  final String Function(Json row)? subtitle;
  final Object? Function(Json row)? status;
  final String Function(Json row)? trailing;
  final Map<String, dynamic> query;
  final bool searchable;
  final List<ListFilter> filters;

  /// false: the endpoint returns everything at once.
  final bool paged;
  final String? createLabel;
  final List<Field>? createFields;
  final Future<Object?> Function(Api api, Json values)? create;

  /// Loads the full record; null shows the list row.
  final Future<Json> Function(Api api, Json row)? detail;
  final List<RecordAction> actions;

  /// Actions on the whole list (app bar menu), e.g. generate payroll.
  final List<RecordAction> listActions;

  /// Extra content under the record's details.
  final Widget Function(BuildContext context, Json row)? extra;

  /// Quick buttons under the record's title (call, directions).
  final Widget Function(BuildContext context, Json row)? header;
  final String? emptyText;
}

class ResourceScreen extends StatefulWidget {
  const ResourceScreen(this.resource, {super.key, this.top});

  final Resource resource;

  /// Shown under the search box, e.g. a switch between two lists.
  final Widget? top;

  @override
  State<ResourceScreen> createState() => _ResourceScreenState();
}

class _ResourceScreenState extends State<ResourceScreen> {
  static const _limit = 25;

  final _scroll = ScrollController();
  final _filters = <String, String>{};
  final _rows = <Json>[];
  String _search = '';

  /// Bumped to give the search box a fresh, empty start.
  int _cleared = 0;
  int _page = 0;
  int _total = 0;
  bool _loading = true;

  /// The rows on the screen answer an earlier search or filter.
  bool _outdated = false;
  bool _more = false;
  String? _error;
  int _generation = 0;

  Resource get r => widget.resource;

  @override
  void initState() {
    super.initState();
    for (final f in r.filters) {
      if (f.initial != null) _filters[f.key] = f.initial!;
    }
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _loadMore();
    });
    _reload();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Map<String, dynamic> _query(int page) => {...r.query, for (final f in r.filters) if (_filters[f.key] case final choice?) ...f.query?.call(choice) ?? {f.key: choice}, if (r.paged) 'page': page, if (r.paged) 'limit': _limit, if (r.searchable && r.paged) 'search': _search};

  /// The rows on the screen stay until the new ones are there; pale when they answer another question ([changed]).
  Future<void> _reload({bool changed = false}) async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _outdated = _outdated || changed;
    });
    try {
      final page = await context.api.list(r.path, query: _query(1));
      if (!mounted || generation != _generation) return;
      setState(() {
        _rows
          ..clear()
          ..addAll(page.items);
        _total = page.total;
        _page = 1;
        _loading = false;
        _outdated = false;
        _more = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      final keep = _rows.isNotEmpty && !_outdated;
      setState(() {
        _loading = false;
        _more = false;
        if (!keep) _error = '$e';
      });
      if (keep) toast(context, '$e', error: true);
    }
  }

  bool get _narrowed => _search.isNotEmpty || _filters.isNotEmpty;

  void _showAll() {
    setState(() {
      _search = '';
      _filters.clear();
      _cleared++;
    });
    _reload(changed: true);
  }

  Future<void> _loadMore() async {
    if (!r.paged || _loading || _more || _error != null || _rows.length >= _total) return;
    final generation = _generation;
    setState(() => _more = true);
    try {
      final page = await context.api.list(r.path, query: _query(_page + 1));
      if (!mounted || generation != _generation) return;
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
    final api = context.api;
    final done = await push<bool>(
      context,
      FormScreen(title: r.createLabel ?? 'Add', fields: r.createFields!, submitLabel: r.createLabel ?? 'Add', submit: (v) => r.create!(api, v)),
    );
    if (done == true && mounted) await _reload();
  }

  Future<void> _open(Json row) async {
    await push<void>(context, RecordScreen(resource: r, row: row));
    if (mounted) await _reload();
  }

  List<Json> get _visible {
    // Lists the server returns whole are searched on the phone.
    if (r.paged || !r.searchable || _search.isEmpty) return _rows;
    return _rows.where((x) => '${r.name(x)} ${r.subtitle?.call(x) ?? ''}'.toLowerCase().contains(_search.toLowerCase())).toList();
  }

  Widget _empty() {
    final things = r.title.toLowerCase();
    if (_narrowed) return EmptyState('No $things match', icon: Icons.search_off, action: 'Show all', onAction: _showAll);
    return EmptyState(r.emptyText ?? 'No $things yet', icon: r.icon, action: r.create == null ? null : r.createLabel ?? 'Add', onAction: _create);
  }

  @override
  Widget build(BuildContext context) {
    final rows = _visible;
    return Scaffold(
      appBar: AppBar(
        title: Text(r.title),
        actions: [
          if (r.listActions.isNotEmpty)
            PopupMenuButton<RecordAction>(
              onSelected: (a) async {
                if (await runAction(context, a, const {}) && mounted) await _reload();
              },
              itemBuilder: (_) => [
                for (final a in r.listActions) PopupMenuItem(value: a, child: Row(children: [Icon(a.icon, size: 20), const SizedBox(width: 10), Text(a.label)])),
              ],
            ),
        ],
        bottom: RefreshLine(_loading && _rows.isNotEmpty),
      ),
      floatingActionButton: r.create == null ? null : FloatingActionButton.extended(heroTag: null, onPressed: _create, icon: const Icon(Icons.add), label: Text(r.createLabel ?? 'Add')),
      body: Column(children: [
        if (r.searchable)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: SearchField(
              key: ValueKey(_cleared),
              decoration: InputDecoration(hintText: 'Search ${r.title.toLowerCase()}', prefixIcon: const Icon(Icons.search), isDense: true),
              onSearch: (text) {
                setState(() => _search = text);
                if (r.paged) _reload(changed: true);
              },
            ),
          ),
        if (widget.top != null) widget.top!,
        for (final f in r.filters)
          SizedBox(
            height: 46,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
              for (final o in [const Choice('', 'All'), ...f.options])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(o.value.isEmpty ? f.allLabel ?? 'All ${f.label.toLowerCase()}' : o.label),
                    showCheckmark: false,
                    selected: (_filters[f.key] ?? '') == o.value,
                    onSelected: (_) {
                      o.value.isEmpty ? _filters.remove(f.key) : _filters[f.key] = o.value;
                      _reload(changed: true);
                    },
                  ),
                ),
            ]),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _reload,
            child: _loading && rows.isEmpty
                ? const SkeletonList(rows: 8, lines: 2, radius: 18)
                : _error != null
                    ? ListView(children: [EmptyState(_error!, icon: Icons.cloud_off, action: 'Try again', onAction: _reload)])
                    : rows.isEmpty
                        ? ListView(children: [_empty()])
                        : AnimatedOpacity(
                            opacity: _outdated ? 0.45 : 1,
                            duration: const Duration(milliseconds: 150),
                            child: ListView.builder(
                              controller: _scroll,
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                              itemCount: rows.length + (_more ? 1 : 0),
                              itemBuilder: (_, i) => i >= rows.length
                                  ? const SkeletonList(rows: 1, lines: 2, radius: 18, inList: true, padding: EdgeInsets.zero)
                                  : RecordTile(resource: r, row: rows[i], onTap: () => _open(rows[i])),
                            ),
                          ),
          ),
        ),
      ]),
    );
  }
}

class RecordTile extends StatelessWidget {
  const RecordTile({super.key, required this.resource, required this.row, this.onTap, this.flat = false});

  /// Without its own card: used inside another card.
  final bool flat;

  final Resource resource;
  final Json row;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = resource;
    final name = r.name(row);
    final sub = r.subtitle?.call(row) ?? '';
    final status = r.status?.call(row);
    final trailing = r.trailing?.call(row) ?? '';
    final content = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Avatar(name, color: r.color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name.isEmpty ? '—' : name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            if (sub.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 13))),
            if (status != null || trailing.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                // With large letters both may not fit on one line: then the text goes under the status.
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: status == null ? WrapAlignment.end : WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (status != null) StatusPill(status),
                      if (trailing.isNotEmpty) Text(trailing, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                    ],
                  ),
                ),
              ),
          ]),
        ),
      ]);
    if (flat) return InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.all(14), child: content));
    return AppCard(onTap: onTap, child: content);
  }
}

/// A record: header, its actions, then everything the server says about it.
class RecordScreen extends StatefulWidget {
  const RecordScreen({super.key, required this.resource, required this.row});

  final Resource resource;
  final Json row;

  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> {
  late Json _row = widget.row;
  bool _loading = false;

  /// An action is on its way to the server.
  bool _sending = false;
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final load = widget.resource.detail;
    if (load == null) return;
    setState(() => _loading = true);
    try {
      final full = await load(context.api, _row);
      if (mounted) setState(() => _row = {..._row, ...full});
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _run(RecordAction action) async {
    final done = await runAction(context, action, _row, sent: () => setState(() => _sending = true));
    if (!mounted) return;
    setState(() => _sending = false);
    if (!done) return;
    // Without a detail endpoint the list row is stale now: go back to the refreshed list.
    if (action.closes || widget.resource.detail == null) {
      Navigator.pop(context);
      return;
    }
    await _load();
    if (mounted) setState(() => _version++);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.resource;
    final actions = r.actions.where((a) => a.when?.call(_row) ?? true).toList();
    final status = r.status?.call(_row);
    final sub = r.subtitle?.call(_row) ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(r.title), bottom: RefreshLine(_loading || _sending)),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        AppCard(
          child: Row(children: [
            Avatar(r.name(_row), color: r.color, size: 56),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.name(_row), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                if (sub.isNotEmpty) Text(sub, style: const TextStyle(color: AppColors.muted)),
                if (status != null) Padding(padding: const EdgeInsets.only(top: 8), child: StatusPill(status)),
              ]),
            ),
          ]),
        ),
        if (r.header != null) r.header!(context, _row),
        if (actions.isNotEmpty) ActionBar(actions, _sending ? null : _run),
        ...detailSections(context, _row),
        if (r.extra != null) KeyedSubtree(key: ValueKey(_version), child: r.extra!(context, _row)),
      ]),
    );
  }
}

class ActionBar extends StatelessWidget {
  const ActionBar(this.actions, this.onRun, {super.key});

  final List<RecordAction> actions;

  /// Null while an action is on its way.
  final void Function(RecordAction action)? onRun;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final a in actions)
          FilledButton.tonalIcon(
            onPressed: onRun == null ? null : () => onRun!(a),
            icon: Icon(a.icon, size: 18),
            label: Text(a.label),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              visualDensity: VisualDensity.compact,
              foregroundColor: a.danger ? AppColors.red : AppColors.primary,
              backgroundColor: (a.danger ? AppColors.red : AppColors.primary).withValues(alpha: 0.1),
            ),
          ),
      ]);
}

const _hidden = {'id', '_id', '__v', 'companyId', 'userId', 'version', 'success', '_nulls', '_extra', 'idempotencyKey', 'passwordHash', 'tokenVersion', 'logo', 'geo', 'permissions'};

bool _isHidden(String key) => _hidden.contains(key) || key.endsWith('Id') || key.endsWith('Ids') || key.endsWith('Key');

final _moneyKey = RegExp(r'(amount|salary|price|payable|mrp|ptr|adjustments)', caseSensitive: false);

/// A warranty in plain words, in place of the server's status, state, reason and number of days.
Json _plainWarranty(Json row) {
  if (!row.containsKey('warrantyStatus')) return row;
  final time = warrantyTime(row, day);
  return {
    for (final e in row.entries)
      if (e.key == 'warrantyStatus')
        'warranty': [words(warrantyTag(row)), if (time.isNotEmpty) time].join(' · ')
      else if (!const {'warrantyState', 'warrantyDaysLeft', 'warrantyReason', 'warrantyReminderStage', 'serviceBlockedReason'}.contains(e.key))
        e.key: e.value,
  };
}

bool _empty(Object? v) => v == null || v == '' || (v is List && v.isEmpty) || (v is Map && v.isEmpty);

/// A field agent's video is in the same list as the photos; its address tells it apart (as in the field app).
bool _isVideo(String url) => RegExp(r'\.(mp4|mov|3gp|webm|mkv)$', caseSensitive: false).hasMatch(url.split(RegExp('[?#]')).first);

/// Stands for a video in a list of pictures. Tapping it plays the video outside the app.
class _VideoTile extends StatelessWidget {
  const _VideoTile();

  @override
  Widget build(BuildContext context) => Container(
        width: 84,
        height: 84,
        decoration: BoxDecoration(color: const Color(0xFF0F172A), borderRadius: BorderRadius.circular(10)),
        child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.play_circle_fill, color: Colors.white, size: 32),
          SizedBox(height: 4),
          Text('Video', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
        ]),
      );
}

String _format(String key, Object? v) {
  if (v is bool) return v ? 'Yes' : 'No';
  if (looksLikeDate(v)) return smartDate(v);
  if (_moneyKey.hasMatch(key) && num.tryParse('$v') != null) return money(v);
  if (key.toLowerCase().contains('minutes') && v is num) return minutes(v);
  if (v is String && (key.toLowerCase().endsWith('status') || key == 'role' || RegExp(r'^[a-z]+(_[a-z]+)+$').hasMatch(v))) return words(v);
  return '$v';
}

/// Renders any record: plain values as a card of rows, nested objects and lists as sections.
List<Widget> detailSections(BuildContext context, Json record, {String title = 'Details'}) {
  final row = _plainWarranty(record);
  final plain = <MapEntry<String, Object?>>[];
  final nested = <Widget>[];
  for (final e in row.entries) {
    final v = e.value;
    if (_isHidden(e.key) || _empty(v)) continue;
    if (v is Map) {
      nested.addAll(detailSections(context, Json.from(v), title: words(e.key)));
    } else if (v is List) {
      nested.add(SectionHeader('${words(e.key)} (${v.length})'));
      if (v.first is Map) {
        for (final item in v.whereType<Map>()) {
          nested.add(_miniCard(context, Json.from(item)));
        }
      } else {
        nested.add(AppCard(
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final item in v)
              '$item'.startsWith('http')
                  ? InkWell(
                      onTap: () => openLink(context, '$item'),
                      child: _isVideo('$item') ? const _VideoTile() : NetPhoto('$item', width: 84, height: 84, radius: 10),
                    )
                  : Chip(label: Text(words(item))),
          ]),
        ));
      }
    } else {
      plain.add(e);
    }
  }
  return [
    if (plain.isNotEmpty) ...[SectionHeader(title), AppCard(child: Column(children: [for (final e in plain) _infoRow(context, e.key, e.value)]))],
    ...nested,
  ];
}

Widget _infoRow(BuildContext context, String key, Object? v) {
  final text = _format(key, v);
  final isLink = '$v'.startsWith('http');
  final isPhone = RegExp(r'(mobile|phone)', caseSensitive: false).hasMatch(key) && RegExp(r'^\+?[\d ]{8,}$').hasMatch('$v');
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 128, child: Text(words(key), style: const TextStyle(color: AppColors.muted, fontSize: 13))),
      Expanded(
        child: isLink || isPhone
            ? InkWell(
                onTap: () => isPhone ? call(context, '$v') : openLink(context, '$v'),
                child: Text(isLink ? 'Open' : text, style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700)),
              )
            : Text(text, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
      ),
    ]),
  );
}

Widget _miniCard(BuildContext context, Json item) => AppCard(
      child: Column(children: [
        for (final e in item.entries)
          if (!_isHidden(e.key) && !_empty(e.value) && e.value is! Map && e.value is! List) _infoRow(context, e.key, e.value),
      ]),
    );
