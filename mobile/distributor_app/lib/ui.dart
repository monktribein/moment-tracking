import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'data.dart';

abstract final class Palette {
  static const brand = Color(0xFF0F766E);
  static const deep = Color(0xFF134E4A);
  static const gold = Color(0xFFF59E0B);
  static const ink = Color(0xFF102A2A);
  static const muted = Color(0xFF64807E);
  static const page = Color(0xFFF3F7F6);
  static const line = Color(0xFFE2ECEA);
  static const green = Color(0xFF15803D);
  static const amber = Color(0xFFB45309);
  static const red = Color(0xFFDC2626);
  static const blue = Color(0xFF2563EB);
  static const gradient = LinearGradient(colors: [deep, brand], begin: Alignment.topLeft, end: Alignment.bottomRight);
}

ThemeData appTheme() {
  const radius = BorderRadius.all(Radius.circular(14));
  const border = OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: Palette.line));
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Roboto',
    colorScheme: ColorScheme.fromSeed(seedColor: Palette.brand, primary: Palette.brand, surface: Colors.white),
    scaffoldBackgroundColor: Palette.page,
    appBarTheme: const AppBarTheme(
      backgroundColor: Palette.page,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(fontFamily: 'Roboto', color: Palette.ink, fontSize: 22, fontWeight: FontWeight.w800),
    ),
    inputDecorationTheme: const InputDecorationTheme(filled: true, fillColor: Colors.white, border: border, enabledBorder: border),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: const RoundedRectangleBorder(borderRadius: radius), textStyle: const TextStyle(fontFamily: 'Roboto', fontWeight: FontWeight.w700, fontSize: 15))),
    navigationBarTheme: const NavigationBarThemeData(backgroundColor: Colors.white, indicatorColor: Color(0xFFD7EFEB)),
  );
}

// ------------------------------------------------------------------ text

final _date = DateFormat('dd MMM yyyy');
final _dateTime = DateFormat('dd MMM yyyy, h:mm a');
final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final _moneyExact = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

String _formatted(Object? value, DateFormat format) {
  final parsed = DateTime.tryParse('${value ?? ''}');
  return parsed == null ? '—' : format.format(parsed.toLocal());
}

String day(Object? value) => _formatted(value, _date);
String dateTime(Object? value) => _formatted(value, _dateTime);
String money(num value) => (value % 1 == 0 ? _money : _moneyExact).format(value);

String words(Object? value) {
  final text = '${value ?? ''}'.replaceAll('_', ' ').trim();
  return text.isEmpty ? '' : '${text[0].toUpperCase()}${text.substring(1)}';
}

/// What a distributor reads for an order's state.
(String, Color) orderStatus(Object? status) => switch (status) {
      'draft' => ('Draft', Palette.muted),
      'submitted' || 'under_review' => ('Pending', Palette.amber),
      'correction_required' => ('Action needed', Palette.red),
      'approved' => ('Approved', Palette.blue),
      'processed' => ('Dispatched', Palette.blue),
      'delivered' => ('Delivered', Palette.green),
      'rejected' => ('Rejected', Palette.red),
      'cancelled' => ('Cancelled', Palette.muted),
      _ => (words(status), Palette.muted),
    };

(String, Color) payStatus(PayState state) => switch (state) {
      PayState.paid => ('Paid', Palette.green),
      PayState.fresh => ('New', Palette.blue),
      PayState.due => ('Due', Palette.red),
    };

// ------------------------------------------------------------------ widgets

class Pill extends StatelessWidget {
  const Pill(this.value, {super.key});

  final (String, Color) value;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: value.$2.withValues(alpha: 0.11), borderRadius: BorderRadius.circular(30)),
        child: Text(value.$1, style: TextStyle(color: value.$2, fontSize: 11.5, fontWeight: FontWeight.w800)),
      );
}

class Tile extends StatelessWidget {
  const Tile({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(16)});

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: Colors.white,
          elevation: 0.6,
          shadowColor: const Color(0x22134E4A),
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
        ),
      );
}

/// Label on the left, value on the right; hidden when there is no value.
class Info extends StatelessWidget {
  const Info(this.label, this.value, {super.key});

  final String label;
  final Object? value;

  @override
  Widget build(BuildContext context) {
    final text = '${value ?? ''}'.trim();
    if (text.isEmpty || text == '—') return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 112, child: Text(label, style: const TextStyle(color: Palette.muted, fontSize: 13))),
        Expanded(child: Text(text, textAlign: TextAlign.right, style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w600, fontSize: 13.5))),
      ]),
    );
  }
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
        child: Text(text, style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w800, fontSize: 15)),
      );
}

/// Empty list with the next step from there, or a failure with a way to try again.
class Message extends StatelessWidget {
  const Message(this.text, {super.key, this.icon = Icons.inbox_outlined, this.onRetry, this.action = '', this.onAction});

  final String text;
  final IconData icon;
  final VoidCallback? onRetry;

  /// What can be done about an empty list; shown when [onAction] is given.
  final String action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(32, 64, 32, 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 54, color: Palette.muted.withValues(alpha: 0.55)),
          const SizedBox(height: 14),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Palette.muted, height: 1.4)),
          if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('Try again')),
          if (onAction != null) Padding(padding: const EdgeInsets.only(top: 14), child: OutlinedButton(onPressed: onAction, child: Text(action))),
        ]),
      );
}

/// Above a list that could not be brought up to date: what it shows may be old.
class StaleNote extends StatelessWidget {
  const StaleNote(this.reason, {super.key, required this.onRetry});

  final String reason;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        decoration: BoxDecoration(color: Palette.amber.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          const Icon(Icons.cloud_off, color: Palette.amber, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text('Not up to date. $reason', style: const TextStyle(color: Palette.amber, fontWeight: FontWeight.w700, fontSize: 13))),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ]),
      );
}

/// A tile whose lines are still loading, as tall as a tile with as many [Info] lines.
class LinesSkeleton extends StatelessWidget {
  const LinesSkeleton({super.key, this.lines = 4});

  final int lines;

  @override
  Widget build(BuildContext context) => Tile(
        child: Skeleton(
          child: Column(children: [
            for (var i = 0; i < lines; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const SkeletonBox(width: 86, height: 11), SkeletonBox(width: const [132.0, 96.0, 148.0, 112.0][i % 4], height: 11)]),
              ),
          ]),
        ),
      );
}

/// Cards of a list that is still loading, inside a page that scrolls.
class CardsSkeleton extends StatelessWidget {
  const CardsSkeleton({super.key, this.rows = 3, this.lines = 2, this.picture = false});

  final int rows;
  final int lines;
  final bool picture;

  @override
  Widget build(BuildContext context) => SkeletonList(rows: rows, lines: lines, picture: picture, inList: true, padding: EdgeInsets.zero, gap: 12, radius: 18);
}

/// The app's name while the saved sign-in is checked.
class Splash extends StatelessWidget {
  const Splash({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: DecoratedBox(
          decoration: BoxDecoration(gradient: Palette.gradient),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              CircleAvatar(radius: 36, backgroundColor: Palette.gold, child: Icon(Icons.storefront, color: Palette.deep, size: 38)),
              SizedBox(height: 14),
              Text('Eco Sor Distributor', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
              SizedBox(height: 32),
              CircularProgressIndicator(color: Colors.white),
            ]),
          ),
        ),
      );
}

/// A horizontal row of choices.
class ChipRow extends StatelessWidget {
  const ChipRow({super.key, required this.labels, required this.selected, required this.onSelected});

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => Container(
        height: 52,
        width: double.infinity,
        alignment: Alignment.centerLeft,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            for (var i = 0; i < labels.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(labels[i]),
                  selected: i == selected,
                  showCheckmark: false,
                  selectedColor: Palette.brand,
                  backgroundColor: Colors.white,
                  side: BorderSide(color: i == selected ? Palette.brand : Palette.line),
                  shape: const StadiumBorder(),
                  labelStyle: TextStyle(fontFamily: 'Roboto', color: i == selected ? Colors.white : Palette.ink, fontWeight: FontWeight.w700),
                  onSelected: (_) => onSelected(i),
                ),
              ),
          ]),
        ),
      );
}

// ------------------------------------------------------------------ tracking

/// Payment → Approved → Done, drawn as three connected steps.
class Tracker extends StatelessWidget {
  const Tracker(this.track, {super.key});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final steps = [('Payment', Icons.payments_rounded, track.payment), ('Approved', Icons.thumb_up_alt_rounded, track.approved), ('Done', Icons.task_alt_rounded, track.done)];
    final active = track.closed ? Palette.muted : Palette.brand;
    Widget line(bool filled) => Expanded(
          child: Container(height: 3, margin: const EdgeInsets.only(top: 14, left: 4, right: 4), decoration: BoxDecoration(color: filled ? active : Palette.line, borderRadius: BorderRadius.circular(4))),
        );
    Widget step((String, IconData, bool) s) => SizedBox(
          width: 62,
          child: Column(children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(shape: BoxShape.circle, color: s.$3 ? active : Colors.white, border: Border.all(color: s.$3 ? active : Palette.line, width: 2)),
              child: Icon(s.$3 ? Icons.check_rounded : s.$2, size: 16, color: s.$3 ? Colors.white : Palette.muted.withValues(alpha: 0.6)),
            ),
            const SizedBox(height: 4),
            OneLine(s.$1, alignment: Alignment.center, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: s.$3 ? Palette.ink : Palette.muted)),
          ]),
        );
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [step(steps[0]), line(track.approved), step(steps[1]), line(track.done), step(steps[2])]);
  }
}
