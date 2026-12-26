import 'dart:async';

import 'package:app_kit/app_kit.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import 'widgets.dart';

enum FieldType { text, multiline, number, phone, email, password, date, month, dateTime, toggle, choice, multi, pick, picks, items, image, file }

class Choice {
  const Choice(this.value, [this._label]);

  final String value;
  final String? _label;
  String get label => _label ?? words(value);
}

List<Choice> choices(List<String> values) => [for (final v in values) Choice(v)];

String rowId(Json row) => '${row['id'] ?? row['_id'] ?? ''}';

/// Where a "choose a record" field gets its rows.
class PickSource {
  const PickSource(this.path, {this.query = const {}, required this.label, this.subtitle, this.id = rowId});

  final String path;
  final Map<String, dynamic> query;
  final String Function(Json row) label;
  final String Function(Json row)? subtitle;
  final String Function(Json row) id;
}

class Field {
  const Field(this.key, this.label, {this.type = FieldType.text, this.required = false, this.options = const [], this.source, this.initial, this.help});

  /// A dot makes nested JSON: "location.city" -> {location: {city}}.
  final String key;
  final String label;
  final FieldType type;
  final bool required;
  final List<Choice> options;
  final PickSource? source;
  final Object? initial;
  final String? help;
}

/// A file chosen in a form (kept in memory until it is uploaded).
class Picked {
  Picked(this.name, this.bytes);

  final String name;
  final List<int> bytes;
}

Object? valueAt(Json? row, String key) {
  Object? v = row;
  for (final part in key.split('.')) {
    if (v is! Map) return null;
    v = v[part];
  }
  return v;
}

void _put(Json out, String key, Object? value) {
  final parts = key.split('.');
  var map = out;
  for (final part in parts.take(parts.length - 1)) {
    map = map.putIfAbsent(part, () => <String, dynamic>{}) as Json;
  }
  map[parts.last] = value;
}

/// A full-screen form. [submit] gets only the fields that have a value.
class FormScreen extends StatefulWidget {
  const FormScreen({super.key, required this.title, required this.fields, required this.submit, this.row, this.submitLabel = 'Save', this.note});

  final String title;
  final List<Field> fields;
  final Future<Object?> Function(Json values) submit;

  /// Existing record: fields start with its values.
  final Json? row;
  final String submitLabel;
  final String? note;

  @override
  State<FormScreen> createState() => _FormScreenState();
}

class _FormScreenState extends State<FormScreen> {
  final _values = <String, Object?>{};
  final _labels = <String, String>{};
  final _text = <String, TextEditingController>{};
  bool _busy = false;

  static const _typed = {FieldType.text, FieldType.multiline, FieldType.number, FieldType.phone, FieldType.email, FieldType.password};

  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      final start = f.initial ?? valueAt(widget.row, f.key);
      if (_typed.contains(f.type)) {
        _text[f.key] = TextEditingController(text: start == null ? '' : '$start');
      } else if (f.type == FieldType.toggle) {
        _values[f.key] = start == true;
      } else if (f.type == FieldType.multi) {
        _values[f.key] = <String>{if (start is List) ...start.map((e) => '$e')};
      } else if (f.type == FieldType.items) {
        _values[f.key] = <Json>[];
      } else if (f.type == FieldType.picks) {
        _values[f.key] = <String, String>{};
      } else if (f.type != FieldType.image && f.type != FieldType.file && start != null && '$start'.isNotEmpty) {
        _values[f.key] = f.type == FieldType.date && '$start'.length > 10 ? '$start'.substring(0, 10) : '$start';
        if (f.type == FieldType.pick) {
          final nameKey = f.key.replaceAll(RegExp(r'Id$'), 'Name');
          _labels[f.key] = '${widget.row?[nameKey] ?? 'Selected'}';
        }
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

  Json? _collect() {
    final out = <String, dynamic>{};
    for (final f in widget.fields) {
      Object? v;
      if (_typed.contains(f.type)) {
        final s = f.type == FieldType.password ? _text[f.key]!.text : _text[f.key]!.text.trim();
        if (s.isNotEmpty) {
          v = f.type == FieldType.number ? num.tryParse(s) : s;
          if (v == null) {
            toast(context, '${f.label}: enter a number', error: true);
            return null;
          }
        }
      } else {
        v = _values[f.key];
        if (v is Set) v = v.toList();
        if (v is Map<String, String>) v = v.keys.toList();
        if (v is List && v.isEmpty) v = null;
      }
      if (v == null || v == '') {
        if (f.required) {
          toast(context, '${f.label} is required', error: true);
          return null;
        }
        continue;
      }
      _put(out, f.key, v);
    }
    return out;
  }

  Future<void> _submit() async {
    final values = _collect();
    if (values == null) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final result = await widget.submit(values);
      if (!mounted) return;
      await showTemporaryPassword(context, result);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      toast(context, '$e', error: true);
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      // A scroll view (not a lazy list) keeps every field alive while scrolling.
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (widget.note != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: Text(widget.note!, style: const TextStyle(color: AppColors.muted))),
          for (final f in widget.fields) Padding(padding: const EdgeInsets.only(bottom: 14), child: _field(f)),
        ]),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
          child: FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(widget.submitLabel),
          ),
        ),
      ),
    );
  }

  Widget _tapField(Field f, String? text, IconData icon, VoidCallback onTap) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: InputDecorator(
          decoration: InputDecoration(labelText: f.required ? '${f.label} *' : f.label, helperText: f.help, helperMaxLines: 2, suffixIcon: Icon(icon, size: 20)),
          isEmpty: text == null,
          child: text == null ? null : Text(text),
        ),
      );

  Widget _field(Field f) {
    final label = f.required ? '${f.label} *' : f.label;
    switch (f.type) {
      case FieldType.text || FieldType.multiline || FieldType.number || FieldType.phone || FieldType.email || FieldType.password:
        return TextField(
          controller: _text[f.key],
          obscureText: f.type == FieldType.password,
          maxLines: f.type == FieldType.multiline ? 4 : 1,
          minLines: f.type == FieldType.multiline ? 2 : 1,
          keyboardType: switch (f.type) {
            FieldType.number => const TextInputType.numberWithOptions(decimal: true, signed: true),
            FieldType.phone => TextInputType.phone,
            FieldType.email => TextInputType.emailAddress,
            FieldType.multiline => TextInputType.multiline,
            _ => TextInputType.text,
          },
          decoration: InputDecoration(labelText: label, helperText: f.help, helperMaxLines: 2),
        );
      case FieldType.toggle:
        return Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          child: SwitchListTile(
            title: Text(f.label),
            subtitle: f.help == null ? null : Text(f.help!),
            value: _values[f.key] == true,
            onChanged: (v) => setState(() => _values[f.key] = v),
          ),
        );
      case FieldType.choice:
        return DropdownButtonFormField<String>(
          initialValue: f.options.any((o) => o.value == _values[f.key]) ? _values[f.key] as String : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: label, helperText: f.help),
          items: [for (final o in f.options) DropdownMenuItem(value: o.value, child: Text(o.label, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => _values[f.key] = v,
        );
      case FieldType.multi:
        final selected = _values[f.key] as Set<String>;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final o in f.options)
              FilterChip(label: Text(o.label), selected: selected.contains(o.value), onSelected: (v) => setState(() => v ? selected.add(o.value) : selected.remove(o.value))),
          ]),
        ]);
      case FieldType.date:
        final v = _values[f.key] as String?;
        return _tapField(f, v == null ? null : day(v), Icons.calendar_today, () async {
          final d = await showDatePicker(context: context, initialDate: DateTime.tryParse(v ?? '') ?? DateTime.now(), firstDate: DateTime(1970), lastDate: DateTime(2100));
          if (d != null) setState(() => _values[f.key] = isoDay(d));
        });
      case FieldType.month:
        final v = _values[f.key] as String?;
        return _tapField(f, v, Icons.calendar_month, () async {
          final d = await showDatePicker(context: context, initialDate: DateTime.tryParse('${v ?? isoMonth(DateTime.now())}-01') ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100), helpText: 'Pick any day of the month');
          if (d != null) setState(() => _values[f.key] = isoMonth(d));
        });
      case FieldType.dateTime:
        final v = _values[f.key] as String?;
        return _tapField(f, v == null ? null : dateTime(v), Icons.schedule, () async {
          final now = DateTime.tryParse(v ?? '')?.toLocal() ?? DateTime.now();
          final d = await showDatePicker(context: context, initialDate: now, firstDate: DateTime(2020), lastDate: DateTime(2100));
          if (d == null || !mounted) return;
          final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now));
          if (t != null) setState(() => _values[f.key] = DateTime(d.year, d.month, d.day, t.hour, t.minute).toUtc().toIso8601String());
        });
      case FieldType.pick:
        return _tapField(f, _labels[f.key], Icons.expand_more, () async {
          final row = await pickRecord(context, f.source!, f.label);
          if (row == null) return;
          setState(() {
            _values[f.key] = f.source!.id(row);
            _labels[f.key] = f.source!.label(row);
          });
        });
      case FieldType.picks:
        final chosen = _values[f.key] as Map<String, String>;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _tapField(f, chosen.isEmpty ? null : '${chosen.length} selected', Icons.add, () async {
            final row = await pickRecord(context, f.source!, f.label);
            if (row != null) setState(() => chosen[f.source!.id(row)] = f.source!.label(row));
          }),
          Wrap(spacing: 8, children: [for (final e in chosen.entries) InputChip(label: Text(e.value), onDeleted: () => setState(() => chosen.remove(e.key)))]),
        ]);
      case FieldType.items:
        final items = _values[f.key] as List<Json>;
        void step(Json item, int by) => setState(() => item['quantity'] = ((item['quantity'] as int) + by).clamp(1, 100000));
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final item in items)
            AppCard(
              child: Row(children: [
                Expanded(child: Text(_labels['${item['productId']}'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600))),
                IconButton(onPressed: () => step(item, -1), icon: const Icon(Icons.remove_circle_outline)),
                Text('${item['quantity']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                IconButton(onPressed: () => step(item, 1), icon: const Icon(Icons.add_circle_outline)),
                IconButton(onPressed: () => setState(() => items.remove(item)), icon: const Icon(Icons.delete_outline, color: AppColors.red)),
              ]),
            ),
          OutlinedButton.icon(
            onPressed: () async {
              final row = await pickRecord(context, f.source!, 'Product');
              if (row == null) return;
              final id = f.source!.id(row);
              setState(() {
                _labels[id] = f.source!.label(row);
                if (!items.any((i) => i['productId'] == id)) items.add({'productId': id, 'quantity': 1});
              });
            },
            icon: const Icon(Icons.add),
            label: const Text('Add product'),
          ),
        ]);
      case FieldType.image || FieldType.file:
        final picked = _values[f.key] as Picked?;
        return _tapField(f, picked?.name, Icons.attach_file, () async {
          final XFile? x = f.type == FieldType.image ? await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85) : await openFile();
          if (x == null) return;
          final bytes = await x.readAsBytes();
          if (mounted) setState(() => _values[f.key] = Picked(x.name, bytes));
        });
    }
  }
}

/// A searchable bottom sheet to choose one record.
Future<Json?> pickRecord(BuildContext context, PickSource source, String title) => showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _PickSheet(source: source, title: title),
    );

class _PickSheet extends StatefulWidget {
  const _PickSheet({required this.source, required this.title});

  final PickSource source;
  final String title;

  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  List<Json>? _rows;
  String? _error;
  String _search = '';
  bool _loading = true;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await context.api.list(widget.source.path, query: {...widget.source.query, 'limit': 100, 'search': _search});
      // The answer to an earlier search may arrive late.
      if (!mounted || generation != _generation) return;
      setState(() {
        _rows = page.items;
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

  @override
  Widget build(BuildContext context) {
    final rows = _rows?.where((r) => _search.isEmpty || '${widget.source.label(r)} ${widget.source.subtitle?.call(r) ?? ''}'.toLowerCase().contains(_search.toLowerCase())).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SearchField(
              decoration: InputDecoration(hintText: 'Search ${widget.title.toLowerCase()}', prefixIcon: const Icon(Icons.search)),
              onSearch: (text) {
                _search = text;
                _load();
              },
            ),
          ),
          RefreshLine(_loading && rows != null),
          Expanded(
            child: _error != null
                ? SingleChildScrollView(child: EmptyState(_error!, icon: Icons.cloud_off, action: 'Try again', onAction: _load))
                : rows == null || (_loading && rows.isEmpty)
                    ? const SkeletonList(lines: 1)
                    : rows.isEmpty
                        ? const SingleChildScrollView(child: EmptyState('Nothing found'))
                        : ListView.builder(
                            itemCount: rows.length,
                            itemBuilder: (_, i) {
                              final r = rows[i];
                              final label = widget.source.label(r);
                              return ListTile(
                                leading: Avatar(label, size: 38),
                                title: Text(label),
                                subtitle: widget.source.subtitle == null ? null : Text(widget.source.subtitle!(r)),
                                onTap: () => Navigator.pop(context, r),
                              );
                            },
                          ),
          ),
        ]),
      ),
    );
  }
}
