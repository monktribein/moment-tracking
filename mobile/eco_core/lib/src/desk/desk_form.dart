import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../auth/session.dart';
import '../theme/eco_theme.dart';
import '../util/device.dart';
import '../util/format.dart';
import '../widgets/eco_widgets.dart';
import 'desk_widgets.dart';

/// Forms of the work desk: a list of [DeskField]s becomes a full-screen form.

typedef Json = Map<String, dynamic>;

enum DeskFieldType { text, multiline, number, phone, email, date, month, dateTime, toggle, choice, multi, pick }

class DeskChoice {
  const DeskChoice(this.value, [this._label]);

  final String value;
  final String? _label;
  String get label => _label ?? words(value);
}

List<DeskChoice> deskChoices(List<String> values) => [for (final v in values) DeskChoice(v)];

/// Where a "choose a record" field gets its rows from.
class DeskPick {
  const DeskPick(this.path, {this.query = const {}, required this.label, this.subtitle, this.paged = true});

  final String path;
  final Map<String, dynamic> query;
  final String Function(Json row) label;
  final String Function(Json row)? subtitle;

  /// false: the endpoint returns the whole list at once and takes no search.
  final bool paged;
}

class DeskField {
  const DeskField(this.key, this.label, {this.type = DeskFieldType.text, this.required = false, this.options = const [], this.source, this.initial, this.help, this.section, this.showWhen, this.max});

  final String key;
  final String label;
  final DeskFieldType type;
  final bool required;
  final List<DeskChoice> options;
  final DeskPick? source;
  final Object? initial;
  final String? help;

  /// Starts a new group of fields with this heading.
  final String? section;

  /// Shows the field only while this is true for the values chosen so far.
  final bool Function(Json values)? showWhen;

  /// The longest text the server takes.
  final int? max;
}

/// A full-screen form. [submit] gets the fields that have a value, and a key that stays the same
/// when the person presses the button again after a network error.
class DeskFormScreen extends StatefulWidget {
  const DeskFormScreen({super.key, required this.title, required this.fields, required this.submit, this.row = const {}, this.submitLabel = 'Save', this.note, this.danger = false});

  final String title;
  final List<DeskField> fields;
  final Future<Object?> Function(Json values, String key) submit;

  /// An existing record: fields start with its values.
  final Json row;
  final String submitLabel;
  final String? note;
  final bool danger;

  @override
  State<DeskFormScreen> createState() => _DeskFormScreenState();
}

class _DeskFormScreenState extends State<DeskFormScreen> {
  static const _typed = {DeskFieldType.text, DeskFieldType.multiline, DeskFieldType.number, DeskFieldType.phone, DeskFieldType.email};

  final _values = <String, Object?>{};
  final _labels = <String, String>{};
  final _text = <String, TextEditingController>{};
  final _errors = <String, String>{};
  final _anchors = <String, GlobalKey>{};
  final _key = SubmitKey();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      _anchors[f.key] = GlobalKey();
      final start = widget.row[f.key] ?? f.initial;
      if (_typed.contains(f.type)) {
        final text = start is double && start % 1 == 0 ? '${start.toInt()}' : '${start ?? ''}';
        _text[f.key] = TextEditingController(text: text);
      } else if (f.type == DeskFieldType.toggle) {
        _values[f.key] = start == true;
      } else if (f.type == DeskFieldType.multi) {
        _values[f.key] = <String>{if (start is List) ...start.map((e) => '$e')};
      } else if ('${start ?? ''}'.isNotEmpty) {
        _values[f.key] = f.type == DeskFieldType.date && '$start'.length > 10 ? '$start'.substring(0, 10) : '$start';
        if (f.type == DeskFieldType.pick) _labels[f.key] = '${widget.row[f.key.replaceAll(RegExp(r'Id$'), 'Name')] ?? 'Selected'}';
      }
    }
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  Json get _current => {for (final e in _values.entries) e.key: e.value, for (final e in _text.entries) e.key: e.value.text};

  bool _shown(DeskField f) => f.showWhen?.call(_current) ?? true;

  Json? _collect() {
    _errors.clear();
    final out = <String, dynamic>{};
    for (final f in widget.fields.where(_shown)) {
      Object? v;
      if (_typed.contains(f.type)) {
        final s = _text[f.key]!.text.trim();
        if (s.isNotEmpty) {
          v = s;
          if (f.type == DeskFieldType.number) {
            v = num.tryParse(s.replaceAll(',', ''));
            if (v == null) _errors[f.key] = 'Enter a number';
          } else if (f.type == DeskFieldType.phone && s.replaceAll(RegExp(r'\D'), '').length < 10) {
            _errors[f.key] = 'Enter a 10-digit mobile number';
          } else if (f.type == DeskFieldType.email && !RegExp(r'^\S+@\S+\.\S+$').hasMatch(s)) {
            _errors[f.key] = 'Enter a valid email';
          }
        }
      } else {
        v = _values[f.key];
        if (v is Set) v = v.isEmpty ? null : v.toList();
      }
      if (v == null || v == '') {
        if (f.required && _errors[f.key] == null) _errors[f.key] = f.type == DeskFieldType.pick || f.type == DeskFieldType.choice || f.type == DeskFieldType.date ? 'Choose ${f.label.toLowerCase()}' : '${f.label} is required';
        continue;
      }
      out[f.key] = v;
    }
    return _errors.isEmpty ? out : null;
  }

  Future<void> _submit() async {
    final values = _collect();
    FocusScope.of(context).unfocus();
    if (values == null) {
      setState(() {});
      final first = _anchors[_errors.keys.first]?.currentContext;
      if (first != null) await Scrollable.ensureVisible(first, alignment: 0.2, duration: const Duration(milliseconds: 250));
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await widget.submit(values, _key.value);
      if (!mounted) return;
      await showOneTimePassword(context, result);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final offline = e is ApiException && e.offline;
      showSnack(context, offline ? 'No internet. Your entry is kept: press the button again when you are online.' : '$e', error: true);
    }
  }

  void _set(DeskField f, Object? v) => setState(() {
        _values[f.key] = v;
        _errors.remove(f.key);
      });

  @override
  Widget build(BuildContext context) {
    final fields = widget.fields.where(_shown).toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      // Not a lazy list: every field stays alive while scrolling.
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (widget.note != null)
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: EcoColors.blueBright.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.info_outline, size: 18, color: EcoColors.blue),
                const SizedBox(width: 8),
                Expanded(child: Text(widget.note!, style: const TextStyle(color: EcoColors.blue, height: 1.35))),
              ]),
            ),
          for (final f in fields) ...[
            if (f.section != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 6, 2, 12),
                child: Text(f.section!, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: EcoColors.blue)),
              ),
            Padding(key: _anchors[f.key], padding: const EdgeInsets.only(bottom: 14), child: _field(f)),
          ],
        ]),
      ),
      bottomNavigationBar: DeskBottomBar(children: [
        ElevatedButton(
          onPressed: _busy ? null : _submit,
          style: widget.danger ? ElevatedButton.styleFrom(backgroundColor: EcoColors.red) : null,
          child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : Text(widget.submitLabel),
        ),
      ]),
    );
  }

  InputDecoration _decoration(DeskField f, {Widget? suffix}) => InputDecoration(
        labelText: f.required ? '${f.label} *' : f.label,
        helperText: f.help,
        helperMaxLines: 3,
        errorText: _errors[f.key],
        errorMaxLines: 2,
        suffixIcon: suffix,
        counterText: '',
        alignLabelWithHint: true,
      );

  Widget _tap(DeskField f, String? text, IconData icon, VoidCallback onTap) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          FocusScope.of(context).unfocus();
          onTap();
        },
        child: InputDecorator(
          isEmpty: text == null,
          decoration: _decoration(
            f,
            suffix: text != null && !f.required
                ? IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      _labels.remove(f.key);
                      _set(f, null);
                    },
                  )
                : Icon(icon, size: 20, color: EcoColors.muted),
          ),
          child: text == null ? null : Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );

  Widget _heading(DeskField f) => Padding(
        padding: const EdgeInsets.only(left: 2, bottom: 8),
        child: Text(f.required ? '${f.label} *' : f.label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
      );

  Widget _under(DeskField f) => _errors[f.key] == null && f.help == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(left: 12, top: 6),
          child: Text(_errors[f.key] ?? f.help!, style: TextStyle(fontSize: 12, color: _errors[f.key] == null ? EcoColors.muted : Theme.of(context).colorScheme.error)),
        );

  Widget _field(DeskField f) {
    switch (f.type) {
      case DeskFieldType.text || DeskFieldType.multiline || DeskFieldType.number || DeskFieldType.phone || DeskFieldType.email:
        final long = f.type == DeskFieldType.multiline;
        return TextField(
          controller: _text[f.key],
          maxLines: long ? 5 : 1,
          minLines: long ? 3 : 1,
          maxLength: f.type == DeskFieldType.phone ? 15 : f.max ?? (long ? 1000 : 120),
          textCapitalization: f.type == DeskFieldType.text || long ? TextCapitalization.sentences : TextCapitalization.none,
          textInputAction: long ? TextInputAction.newline : TextInputAction.next,
          inputFormatters: [if (f.type == DeskFieldType.phone) FilteringTextInputFormatter.allow(RegExp(r'[\d+ ]'))],
          keyboardType: switch (f.type) {
            DeskFieldType.number => const TextInputType.numberWithOptions(decimal: true, signed: true),
            DeskFieldType.phone => TextInputType.phone,
            DeskFieldType.email => TextInputType.emailAddress,
            DeskFieldType.multiline => TextInputType.multiline,
            _ => TextInputType.text,
          },
          decoration: _decoration(f),
          onChanged: (_) {
            if (_errors.remove(f.key) != null) setState(() {});
          },
        );
      case DeskFieldType.toggle:
        return Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: EcoColors.border)),
          clipBehavior: Clip.antiAlias,
          child: SwitchListTile(
            title: Text(f.label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
            subtitle: f.help == null ? null : Text(f.help!),
            value: _values[f.key] == true,
            onChanged: (v) => _set(f, v),
          ),
        );
      case DeskFieldType.choice:
        // A few options are quicker to tap than to open a menu for.
        if (f.options.length <= 5) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _heading(f),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final o in f.options)
                ChoiceChip(label: Text(o.label), showCheckmark: false, selected: _values[f.key] == o.value, onSelected: (on) => _set(f, on || f.required ? o.value : null)),
            ]),
            _under(f),
          ]);
        }
        return DropdownButtonFormField<String>(
          value: f.options.any((o) => o.value == _values[f.key]) ? _values[f.key] as String : null,
          isExpanded: true,
          decoration: _decoration(f),
          items: [for (final o in f.options) DropdownMenuItem(value: o.value, child: Text(o.label, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => _set(f, v),
        );
      case DeskFieldType.multi:
        final chosen = _values[f.key] as Set<String>;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _heading(f),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final o in f.options)
              FilterChip(label: Text(o.label), selected: chosen.contains(o.value), onSelected: (on) => _set(f, on ? {...chosen, o.value} : chosen.difference({o.value}))),
          ]),
          _under(f),
        ]);
      case DeskFieldType.date:
        final v = _values[f.key] as String?;
        return _tap(f, v == null ? null : inDate(v), Icons.calendar_today_outlined, () async {
          final d = await showDatePicker(context: context, initialDate: DateTime.tryParse(v ?? '') ?? DateTime.now(), firstDate: DateTime(1970), lastDate: DateTime(2100));
          if (d != null && mounted) _set(f, apiDay(d));
        });
      case DeskFieldType.month:
        final v = _values[f.key] as String?;
        return _tap(f, v == null ? null : monthText(v), Icons.calendar_month_outlined, () async {
          final m = await pickMonth(context, v);
          if (m != null && mounted) _set(f, m);
        });
      case DeskFieldType.dateTime:
        final v = _values[f.key] as String?;
        return _tap(f, v == null ? null : inDateTime(v), Icons.schedule, () async {
          final now = DateTime.tryParse(v ?? '')?.toLocal() ?? DateTime.now();
          final d = await showDatePicker(context: context, initialDate: now, firstDate: DateTime(2020), lastDate: DateTime(2100));
          if (d == null || !mounted) return;
          final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now));
          if (t != null && mounted) _set(f, DateTime(d.year, d.month, d.day, t.hour, t.minute).toUtc().toIso8601String());
        });
      case DeskFieldType.pick:
        return _tap(f, _labels[f.key], Icons.expand_more, () async {
          final row = await pickDeskRecord(context, f.source!, f.label);
          if (row == null || !mounted) return;
          _labels[f.key] = f.source!.label(row);
          _set(f, '${row['id']}');
        });
    }
  }
}

/// A searchable bottom sheet to choose one record.
Future<Json?> pickDeskRecord(BuildContext context, DeskPick source, String title) => showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _PickSheet(source: source, title: title),
    );

class _PickSheet extends ConsumerStatefulWidget {
  const _PickSheet({required this.source, required this.title});

  final DeskPick source;
  final String title;

  @override
  ConsumerState<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends ConsumerState<_PickSheet> {
  List<Json>? _rows;
  Object? _error;
  String _search = '';
  Timer? _debounce;
  int _ticket = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final mine = ++_ticket;
    final s = widget.source;
    try {
      final page = await ref.read(apiClientProvider).page(s.path, query: {...s.query, if (s.paged) 'limit': 100, if (s.paged) 'search': _search});
      if (mounted && mine == _ticket) {
        setState(() {
          _rows = page.items;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted && mine == _ticket) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.source;
    final needle = _search.toLowerCase();
    // Lists that come whole are searched on the phone; the server searched the others.
    final rows = s.paged ? _rows : _rows?.where((r) => needle.isEmpty || '${s.label(r)} ${s.subtitle?.call(r) ?? ''}'.toLowerCase().contains(needle)).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 10), child: Text('Choose ${widget.title.toLowerCase()}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              decoration: const InputDecoration(hintText: 'Search', prefixIcon: Icon(Icons.search)),
              onChanged: (v) {
                setState(() => _search = v.trim());
                if (!s.paged) return;
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 400), _load);
              },
            ),
          ),
          Expanded(
            child: _error != null
                ? SingleChildScrollView(child: ErrorView(error: _error!, onRetry: _load))
                : rows == null
                    ? const Center(child: CircularProgressIndicator())
                    : rows.isEmpty
                        ? const SingleChildScrollView(child: EmptyView(text: 'Nothing found', icon: Icons.search_off))
                        : ListView.builder(
                            itemCount: rows.length,
                            itemBuilder: (_, i) {
                              final label = s.label(rows[i]);
                              final sub = s.subtitle?.call(rows[i]) ?? '';
                              return ListTile(
                                leading: DeskAvatar(label, size: 40),
                                title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: sub.isEmpty ? null : Text(sub),
                                onTap: () => Navigator.pop(context, rows[i]),
                              );
                            },
                          ),
          ),
        ]),
      ),
    );
  }
}
