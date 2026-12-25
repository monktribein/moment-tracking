import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../auth/session.dart';
import '../config.dart';
import '../theme/eco_theme.dart';
import '../util/format.dart';
import '../widgets/eco_widgets.dart';

/// Small building blocks of the work desk.

/// "2026-12" -> "December 2026".
String monthText(Object? month) {
  final d = DateTime.tryParse('$month-01');
  return d == null ? '${month ?? ''}' : DateFormat('MMMM yyyy').format(d);
}

/// 1250000 -> "₹12.5L": for tiles where the full amount does not fit.
String inrShort(Object? v) {
  final n = v is num ? v : num.tryParse('${v ?? ''}') ?? 0;
  String cut(num x) => x.toStringAsFixed(x >= 100 || x % 1 == 0 ? 0 : 1);
  if (n.abs() >= 10000000) return '₹${cut(n / 10000000)}Cr';
  if (n.abs() >= 100000) return '₹${cut(n / 100000)}L';
  return inr(n.round());
}

/// Joins the parts that have a value with " · ".
String joinParts(List<Object?> parts) => parts.where((p) => p != null && '$p'.trim().isNotEmpty && '$p' != '—').join(' · ');

/// Initials in a tinted square, coloured by the name so people are easy to tell apart.
class DeskAvatar extends StatelessWidget {
  const DeskAvatar(this.name, {super.key, this.icon, this.color, this.size = 44});

  final String name;
  final IconData? icon;
  final Color? color;
  final double size;

  static const _colors = [EcoColors.blueBright, EcoColors.orangeDark, EcoColors.teal, EcoColors.violet, EcoColors.green, EcoColors.amber];

  @override
  Widget build(BuildContext context) {
    final c = color ?? _colors[name.codeUnits.fold<int>(0, (a, b) => a + b) % _colors.length];
    final initials = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(size * 0.3)),
      child: icon != null ? Icon(icon, color: c, size: size * 0.52) : Text(initials.isEmpty ? '?' : initials, style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: size * 0.34)),
    );
  }
}

/// Buttons fixed to the bottom of a screen, above the keyboard.
class DeskBottomBar extends StatelessWidget {
  const DeskBottomBar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: EcoColors.border))),
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: children[i])],
            ]),
          ),
        ),
      );
}

/// Grey cards in the shape of a list while the first page loads.
class DeskSkeleton extends StatelessWidget {
  const DeskSkeleton({super.key, this.rows = 7});

  final int rows;

  @override
  Widget build(BuildContext context) {
    Widget bar(double width, double height) => Container(width: width, height: height, decoration: BoxDecoration(color: const Color(0xFFE9EEF7), borderRadius: BorderRadius.circular(6)));
    return Semantics(
      label: 'Loading',
      child: ListView(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.all(14), children: [
        for (var i = 0; i < rows; i++)
          EcoCard(
            child: Row(children: [
              bar(44, 44),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bar(150, 13), const SizedBox(height: 9), bar(210, 11), const SizedBox(height: 9), bar(70, 16)])),
            ]),
          ),
      ]),
    );
  }
}

/// A card with a heading, an optional link on the right, and content.
class DeskPanel extends StatelessWidget {
  const DeskPanel({super.key, required this.title, required this.child, this.action, this.onAction});

  final String title;
  final Widget child;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => EcoCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
            if (onAction != null)
              InkWell(
                onTap: onAction,
                borderRadius: BorderRadius.circular(8),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4), child: Text(action ?? 'View all', style: const TextStyle(color: EcoColors.blueBright, fontWeight: FontWeight.w700, fontSize: 13))),
              ),
          ]),
          const SizedBox(height: 12),
          child,
        ]),
      );
}

/// Two figures side by side per row.
class DeskStats extends StatelessWidget {
  const DeskStats(this.tiles, {super.key});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final columns = box.maxWidth > 620 ? 4 : 2;
        final width = (box.maxWidth - (columns - 1) * 8) / columns;
        return Wrap(spacing: 8, children: [for (final t in tiles) SizedBox(width: width, height: 74, child: t)]);
      });
}

/// A month-by-month bar chart for one or two series. Each bar shows its value; tap a month to read both.
class DeskBars extends StatefulWidget {
  const DeskBars({super.key, required this.rows, required this.series, this.height = 150});

  final List<Map> rows;
  final List<({String key, String label, Color color})> series;
  final double height;

  @override
  State<DeskBars> createState() => _DeskBarsState();
}

class _DeskBarsState extends State<DeskBars> {
  int? _at;

  /// Rows are months, or days when they carry a date.
  static String _when(Map row) => row['date'] != null ? inDate(row['date']) : monthText(row['month']);

  num _v(Map row, String key) => row[key] is num ? row[key] as num : 0;

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    if (rows.isEmpty) return const _Quiet('No figures yet');
    final top = rows.expand((r) => widget.series.map((s) => _v(r, s.key))).fold<num>(0, max);
    if (top == 0) return const _Quiet('No activity in this time');
    final at = min(_at ?? rows.length - 1, rows.length - 1);
    final barArea = widget.height - 22;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 14, runSpacing: 4, children: [
        Text(_when(rows[at]), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
        for (final s in widget.series)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 9, height: 9, decoration: BoxDecoration(color: s.color, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 5),
            Text('${s.label} ${_v(rows[at], s.key)}', style: const TextStyle(fontSize: 12.5, color: EcoColors.muted, fontWeight: FontWeight.w600)),
          ]),
      ]),
      const SizedBox(height: 12),
      SizedBox(
        height: widget.height,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var i = 0; i < rows.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                label: '${_when(rows[i])}: ${widget.series.map((s) => '${s.label} ${_v(rows[i], s.key)}').join(', ')}',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _at = i),
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                      for (final s in widget.series)
                        Container(
                          width: rows.length > 8 ? 14 : (widget.series.length == 1 ? 22 : 13),
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          height: max(3, barArea * _v(rows[i], s.key) / top).toDouble(),
                          decoration: BoxDecoration(color: s.color.withValues(alpha: i == at ? 1 : 0.38), borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
                        ),
                    ]),
                    const SizedBox(height: 6),
                    SizedBox(height: 16, child: Text(rows[i]['date'] != null ? '${rows[i]['date']}'.split('-').last : monthText(rows[i]['month']).substring(0, 3), style: TextStyle(fontSize: 11, fontWeight: i == at ? FontWeight.w800 : FontWeight.w500, color: i == at ? EcoColors.text : EcoColors.muted))),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    ]);
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Text(text, style: const TextStyle(color: EcoColors.muted)));
}

/// "Units 40 of 100" with a progress bar.
class DeskProgress extends StatelessWidget {
  const DeskProgress({super.key, required this.label, required this.done, required this.target, this.money = false, this.color = EcoColors.blueBright});

  final String label;
  final num done;
  final num target;
  final bool money;
  final Color color;

  @override
  Widget build(BuildContext context) {
    String text(num v) => money ? inrShort(v) : NumberFormat.decimalPattern('en_IN').format(v);
    final share = target > 0 ? done / target : 0.0;
    final reached = target > 0 && done >= target;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(children: [
        Row(children: [
          Expanded(child: Text(label, style: const TextStyle(color: EcoColors.muted, fontSize: 12.5))),
          Text(target > 0 ? '${text(done)} of ${text(target)}' : '${text(done)} · no target', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
        ]),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: share.clamp(0, 1).toDouble(), minHeight: 7, backgroundColor: EcoColors.border, color: reached ? EcoColors.green : color),
        ),
      ]),
    );
  }
}

/// New logins and password resets answer with a one-time password: shown once, copyable.
Future<void> showOneTimePassword(BuildContext context, Object? result) async {
  final password = result is Map ? result['temporaryPassword'] : null;
  if (password is! String || password.isEmpty) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.key_rounded, color: EcoColors.orange),
      title: const Text('Temporary password'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        SelectableText(password, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
        const SizedBox(height: 8),
        const Text('Share it with the person now. It is not shown again.', textAlign: TextAlign.center),
      ]),
      actions: [
        TextButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: password)), icon: const Icon(Icons.copy, size: 18), label: const Text('Copy')),
        FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Done')),
      ],
    ),
  );
}

/// A month picker: a year with its twelve months. Returns "YYYY-MM".
Future<String?> pickMonth(BuildContext context, String? current) {
  final start = DateTime.tryParse('$current-01') ?? DateTime.now();
  var year = start.year;
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              IconButton(tooltip: 'Previous year', onPressed: () => setState(() => year--), icon: const Icon(Icons.chevron_left)),
              Text('$year', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              IconButton(tooltip: 'Next year', onPressed: () => setState(() => year++), icon: const Icon(Icons.chevron_right)),
            ]),
            const SizedBox(height: 8),
            GridView.count(crossAxisCount: 4, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), childAspectRatio: 1.9, mainAxisSpacing: 8, crossAxisSpacing: 8, children: [
              for (var m = 1; m <= 12; m++)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    side: const BorderSide(color: EcoColors.border),
                    backgroundColor: year == start.year && m == start.month ? EcoColors.blue : null,
                    foregroundColor: year == start.year && m == start.month ? Colors.white : EcoColors.text,
                  ),
                  onPressed: () => Navigator.pop(c, '$year-${'$m'.padLeft(2, '0')}'),
                  child: Text(DateFormat('MMM').format(DateTime(2024, m))),
                ),
            ]),
          ]),
        ),
      ),
    ),
  );
}

/// The month being looked at, with arrows to step and a tap to choose.
class MonthBar extends StatelessWidget {
  const MonthBar({super.key, required this.month, required this.onChanged});

  final String month;
  final ValueChanged<String> onChanged;

  void _step(int by) {
    final d = DateTime.parse('$month-01');
    onChanged(DateFormat('yyyy-MM').format(DateTime(d.year, d.month + by)));
  }

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(14, 12, 14, 4),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: EcoColors.border)),
        child: Row(children: [
          IconButton(tooltip: 'Previous month', onPressed: () => _step(-1), icon: const Icon(Icons.chevron_left)),
          Expanded(
            child: InkWell(
              onTap: () async {
                final m = await pickMonth(context, month);
                if (m != null) onChanged(m);
              },
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(monthText(month), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
            ),
          ),
          IconButton(tooltip: 'Next month', onPressed: () => _step(1), icon: const Icon(Icons.chevron_right)),
        ]),
      );
}

/// A private photo (payment proof, expense receipt, warranty card). The server hands out a link that works
/// for a few minutes, so it is asked for only when the photo is shown.
class PrivatePhoto extends ConsumerStatefulWidget {
  const PrivatePhoto({super.key, required this.path, this.query, this.label = 'Photo'});

  final String path;
  final Map<String, dynamic>? query;
  final String label;

  /// A file stored under [fileKey].
  PrivatePhoto.file(String fileKey, {super.key, this.label = 'Photo'})
      : path = '/v1/uploads/url',
        query = {'key': fileKey};

  @override
  ConsumerState<PrivatePhoto> createState() => _PrivatePhotoState();
}

class _PrivatePhotoState extends ConsumerState<PrivatePhoto> {
  late Future<String> _url = _load();

  Future<String> _load() async {
    final r = await ref.read(apiClientProvider).get(widget.path, query: widget.query);
    final url = '${(r as Map?)?['url'] ?? ''}';
    if (url.isEmpty) throw Exception('The photo is not available');
    return url.startsWith('/') ? Uri.parse(EcoConfig.apiUrl).resolve(url).toString() : url;
  }

  void _open(String url) => showDialog<void>(
        context: context,
        barrierColor: Colors.black87,
        builder: (c) => Stack(children: [
          Positioned.fill(child: InteractiveViewer(maxScale: 6, child: Image.network(url, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined, color: Colors.white, size: 48)))),
          SafeArea(child: Align(alignment: Alignment.topRight, child: IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close, color: Colors.white, size: 28)))),
        ]),
      );

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
        future: _url,
        builder: (context, snap) {
          Widget frame(Widget child, {VoidCallback? onTap}) => EcoCard(
                padding: EdgeInsets.zero,
                onTap: onTap,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                    child: Row(children: [
                      const Icon(Icons.image_outlined, size: 18, color: EcoColors.blue),
                      const SizedBox(width: 8),
                      Expanded(child: Text(widget.label, style: const TextStyle(fontWeight: FontWeight.w700))),
                      if (snap.hasData) const Text('Tap to enlarge', style: TextStyle(color: EcoColors.muted, fontSize: 12)),
                    ]),
                  ),
                  SizedBox(height: 180, child: ColoredBox(color: EcoColors.bg, child: child)),
                ]),
              );
          Widget failed(Object? e) => Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.broken_image_outlined, color: EcoColors.muted, size: 32),
                  const SizedBox(height: 6),
                  const Text('Could not load the photo', style: TextStyle(color: EcoColors.muted)),
                  TextButton(onPressed: () => setState(() => _url = _load()), child: const Text('Try again')),
                ]),
              );
          if (snap.connectionState != ConnectionState.done) return frame(const Center(child: CircularProgressIndicator()));
          if (snap.hasError) return frame(failed(snap.error));
          return frame(Image.network(snap.data!, fit: BoxFit.cover, errorBuilder: (_, e, __) => failed(e)), onTap: () => _open(snap.data!));
        },
      );
}
