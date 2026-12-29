import 'dart:math';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../theme/eco_theme.dart';
import '../util/format.dart';

/// "⚡ECO SOR" word mark (logo text in Eco Sor colours).
class EcoLogo extends StatelessWidget {
  const EcoLogo({super.key, this.size = 28, this.onDark = false});

  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '⚡',
            style: TextStyle(color: EcoColors.orange, fontSize: size * 0.9),
          ),
          TextSpan(
            text: 'ECO ',
            style: TextStyle(color: onDark ? Colors.white : EcoColors.blue),
          ),
          const TextSpan(
            text: 'SOR',
            style: TextStyle(color: EcoColors.orange),
          ),
        ],
      ),
      style: TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w900,
        fontStyle: FontStyle.italic,
        letterSpacing: 0.5,
      ),
    );
  }
}

/// The blue greeting header of the home screens: "Good Morning, <name>".
class GreetingHeader extends StatelessWidget {
  const GreetingHeader({
    super.key,
    required this.name,
    required this.subtitle,
    this.waiting = false,
    this.trailing,
  });

  final String name;
  final String subtitle;

  /// The figures in [subtitle] are still loading: it keeps its place but does not show.
  final bool waiting;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [EcoColors.blue, EcoColors.blueBright],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(22)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: Colors.white,
            child: Text(
              initials.isEmpty ? '?' : initials,
              style: const TextStyle(
                color: EcoColors.blue,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${greeting()},',
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
                Text(
                  name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Visibility.maintain(
                  visible: !waiting,
                  child: Text(
                    subtitle,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// A coloured home-screen tile: icon in a tinted square and a label, like the design's grid.
class IconTile extends StatelessWidget {
  const IconTile({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final int? badge;

  static const _letters = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: EcoColors.text);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: color.withValues(alpha: 0.18)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: color, size: 26),
                  ),
                  if ((badge ?? 0) > 0)
                    Positioned(
                      right: -6,
                      top: -6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: EcoColors.red,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$badge',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: _letters,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The [IconTile]s of a home screen side by side: [columns] on a phone, more where there is room. All are as
/// high as the largest letters need, so no line is cut off. Where the longest word does not fit into a tile,
/// the labels of all tiles are drawn smaller, so that no word is broken in the middle.
class TileGrid extends StatelessWidget {
  const TileGrid(this.tiles, {super.key, this.columns = 3});

  final List<Widget> tiles;
  final int columns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        const gap = 12.0;
        final across = max(columns, box.maxWidth ~/ 170);
        final width = (box.maxWidth - gap * (across - 1)) / across;
        // The tile's own padding and border take 14, and a little is left over for rounding.
        final scaler = fitWords(context, [for (final t in tiles) if (t is IconTile) ...t.label.split(' ')], style: IconTile._letters, room: width - 15);
        // Icon, gaps and two lines of the label.
        final height = 76 + scaler.scale(IconTile._letters.fontSize!) * 1.5 * 2;
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: scaler),
          child: Wrap(spacing: gap, runSpacing: gap, children: [for (final t in tiles) SizedBox(width: width, height: height, child: t)]),
        );
      });
}

/// The content of a card: a picture, lines, and at the right end a status or an amount. With large letters the
/// end goes under the lines, so that their words keep the room they need.
class CardRow extends StatelessWidget {
  const CardRow({super.key, this.leading, required this.lines, required this.end, this.atTop = false});

  final Widget? leading;
  final List<Widget> lines;

  /// Below each other at the right, or side by side under the lines.
  final List<Widget> end;

  /// The picture and the end stand beside the first line, not in the middle.
  final bool atTop;

  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(10) > 12;
    return Row(crossAxisAlignment: large || atTop ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
      if (leading != null) ...[leading!, const SizedBox(width: 10)],
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ...lines,
          if (large) Padding(padding: const EdgeInsets.only(top: 6), child: Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: end)),
        ]),
      ),
      if (!large) ...[
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var i = 0; i < end.length; i++) ...[if (i > 0) const SizedBox(height: 4), end[i]],
        ]),
      ],
    ]);
  }
}

/// The height of a [StatTile] in a row of them: it grows with the letters.
double statHeight(BuildContext context) => 32 + MediaQuery.textScalerOf(context).scale(28) * 1.5;

/// A small figure card (e.g. "Assigned 12").
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.onTap,
  });

  final String label;

  /// Null while it is loading.
  final String? value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    return EcoCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OneLine(label, style: const TextStyle(color: EcoColors.muted, fontSize: 11)),
                if (value == null)
                  const LinePlace(18, width: 34)
                else
                  OneLine(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: EcoColors.text)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// White rounded card with an optional tap.
class EcoCard extends StatelessWidget {
  const EcoCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(14),
    this.color,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: color,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Coloured status chip: green done, orange pending/in review, blue new, red rejected.
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key, this.label});

  final String? status;
  final String? label;

  static Color colorOf(String? s) {
    switch (s) {
      case 'approved':
      case 'verified':
      case 'completed':
      case 'resolved':
      case 'done':
      case 'reimbursed':
      case 'processed':
      case 'eligible':
      case 'under_warranty':
      case 'checked_out':
      case 'present':
      case 'active':
      case 'finalized':
      case 'converted':
      case 'delivered':
        return EcoColors.green;
      case 'pending':
      case 'under_review':
      case 'bill_to_check':
      case 'not_checked_yet':
      case 'in_progress':
      case 'checked_in':
      case 'report_submitted':
      case 'half_day':
        return EcoColors.orange;
      case 'rejected':
      case 'correction_required':
      case 'not_eligible':
      case 'out_of_warranty':
      case 'reopened':
      case 'absent':
      case 'cancelled':
      case 'overdue':
      case 'duplicate':
        return EcoColors.red;
      case 'closed':
      case 'draft':
      case 'rescheduled':
      case 'inactive':
        return EcoColors.muted;
      default:
        return EcoColors
            .blueBright; // new, open, submitted, scheduled, assigned
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = colorOf(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label ?? words(status),
        style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: 12),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: EcoColors.text,
            ),
          ),
        ),
        if (action != null) action!,
      ],
    ),
  );
}

class EmptyView extends StatelessWidget {
  const EmptyView({
    super.key,
    required this.text,
    this.icon = Icons.inbox_outlined,
    this.hint,
  });

  final String text;
  final String? hint;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 52, color: EcoColors.muted.withValues(alpha: 0.6)),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
          if (hint != null) ...[
            const SizedBox(height: 4),
            Text(
              hint!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: EcoColors.muted),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Error with a retry button; says clearly when the phone is offline or the server is slow.
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final e = error;
    final slow = e is ApiException && e.timedOut;
    final offline = e is ApiException && e.offline;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              slow ? Icons.hourglass_bottom_rounded : (offline ? Icons.wifi_off_rounded : Icons.error_outline),
              size: 52,
              color: offline ? EcoColors.amber : EcoColors.red,
            ),
            const SizedBox(height: 10),
            Text(
              slow ? 'The server is slow' : (offline ? 'No internet connection' : 'Something went wrong'),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            const SizedBox(height: 4),
            Text(
              error.toString(),
              textAlign: TextAlign.center,
              style: const TextStyle(color: EcoColors.muted),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// What to tell someone whose save did not go through. Nothing they typed is lost, and pressing the button again
/// does not save it twice.
String saveProblem(Object error) {
  if (error is! ApiException) return error.toString().replaceFirst('Exception: ', '');
  if (error.timedOut) return 'No answer from the server. Your entry is kept: press the button again in a minute.';
  return error.offline ? 'No internet. Your entry is kept: press the button again when you are online.' : error.message;
}

/// Runs [work], showing errors as a snack bar; returns true on success.
Future<bool> runSubmit(BuildContext context, Future<void> Function() work, {String? success}) async {
  try {
    await work();
    if (success != null && context.mounted) showSnack(context, success);
    return true;
  } catch (e) {
    if (context.mounted) showSnack(context, saveProblem(e), error: true);
    return false;
  }
}

/// A vertical timeline (status history).
class TimelineList extends StatelessWidget {
  const TimelineList({super.key, required this.items});

  /// Each item: title, subtitle, done (bool), warn (bool).
  final List<({String title, String subtitle, bool done, bool warn})> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < items.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Icon(
                      items[i].warn
                          ? Icons.error
                          : (items[i].done
                                ? Icons.check_circle
                                : Icons.radio_button_unchecked),
                      color: items[i].warn
                          ? EcoColors.red
                          : (items[i].done ? EcoColors.green : EcoColors.muted),
                      size: 22,
                    ),
                    if (i < items.length - 1)
                      Expanded(
                        child: Container(width: 2, color: EcoColors.border),
                      ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          items[i].title,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: items[i].done || items[i].warn
                                ? EcoColors.text
                                : EcoColors.muted,
                          ),
                        ),
                        if (items[i].subtitle.isNotEmpty)
                          Text(
                            items[i].subtitle,
                            style: const TextStyle(
                              color: EcoColors.muted,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A label/value row for detail screens.
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.icon});

  final String label;
  final String? value;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 18, color: EcoColors.blue),
          const SizedBox(width: 8),
        ],
        SizedBox(
          width: 120,
          child: Text(label, style: const TextStyle(color: EcoColors.muted)),
        ),
        Expanded(
          child: Text(
            (value == null || value!.isEmpty) ? '—' : value!,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

void showSnack(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? EcoColors.red : EcoColors.green,
        behavior: SnackBarBehavior.floating,
      ),
    );
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirm = 'Confirm',
  bool danger = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: danger ? EcoColors.red : EcoColors.blue,
          ),
          onPressed: () => Navigator.pop(c, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// 1-5 stars. With [onChanged] each star can be tapped to set the rating; without it, it only shows one.
class StarRating extends StatelessWidget {
  const StarRating({super.key, required this.value, this.onChanged, this.size = 22});

  final int value;
  final ValueChanged<int>? onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    const on = Color(0xFFF59E0B);
    const off = Color(0xFFCBD5E1);
    return Semantics(
      label: '$value out of 5 stars',
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var n = 1; n <= 5; n++)
          onChanged == null
              ? Icon(n <= value ? Icons.star_rounded : Icons.star_outline_rounded, size: size, color: n <= value ? on : off)
              : IconButton(
                  onPressed: () => onChanged!(n),
                  tooltip: '$n star${n > 1 ? 's' : ''}',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  icon: Icon(n <= value ? Icons.star_rounded : Icons.star_outline_rounded, size: size, color: n <= value ? on : off),
                ),
      ]),
    );
  }
}

/// A tab whose name gets smaller instead of being cut off (small phone, large letters).
Tab fitTab(String name) => Tab(child: FittedBox(fit: BoxFit.scaleDown, child: Text(name)));

/// One step of a [StatusTracker].
typedef TrackerStep = ({String label, IconData icon});

/// A horizontal progress tracker (Raised → Assigned → Reached → Resolved).
/// Steps before [current] are done (green), [current] is highlighted, the rest are grey.
/// With [warn] the current step shows in red (for example a reopened request).
class StatusTracker extends StatelessWidget {
  const StatusTracker({super.key, required this.steps, required this.current, this.warn = false});

  final List<TrackerStep> steps;

  /// Index of the step in progress; `steps.length` means every step is done.
  final int current;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    Color colorOf(int i) => i < current ? EcoColors.green : (i == current ? (warn ? EcoColors.red : EcoColors.orange) : EcoColors.border);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < steps.length; i++) ...[
        Expanded(
          child: Column(children: [
            Row(children: [
              Expanded(child: Container(height: 3, color: i == 0 ? Colors.transparent : (i <= current ? EcoColors.green : EcoColors.border))),
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i <= current && i < steps.length ? colorOf(i).withValues(alpha: i == current ? 0.16 : 1) : Colors.white,
                  border: Border.all(color: colorOf(i), width: 2),
                ),
                child: Icon(i < current ? Icons.check : steps[i].icon, size: 18, color: i < current ? Colors.white : (i == current ? colorOf(i) : EcoColors.muted)),
              ),
              Expanded(child: Container(height: 3, color: i == steps.length - 1 ? Colors.transparent : (i < current ? EcoColors.green : EcoColors.border))),
            ]),
            const SizedBox(height: 6),
            // Five names stand side by side: much larger letters would break them in the middle of a word.
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.15,
              child: Text(
                steps[i].label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: TextStyle(fontSize: 11, height: 1.2, fontWeight: i == current ? FontWeight.w800 : FontWeight.w600, color: i <= current ? EcoColors.text : EcoColors.muted),
              ),
            ),
          ]),
        ),
      ],
    ]);
  }
}


/// A row of small figures (for example claim totals by status).
class SummaryStrip extends StatelessWidget {
  const SummaryStrip({super.key, required this.items});

  final List<({String label, String value, Color color})> items;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(color: items[i].color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              OneLine(items[i].label, style: TextStyle(color: items[i].color, fontSize: 11.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              OneLine(items[i].value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: EcoColors.text)),
            ]),
          ),
        ),
      ],
    ]);
  }
}
