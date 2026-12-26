import 'dart:math';

import 'package:flutter/material.dart';

/// How high one line of text with letters of [size] is, with the size of letters the person has chosen.
double lineHeight(BuildContext context, double size) => (MediaQuery.textScalerOf(context).scale(size) * 1.43).roundToDouble();

/// The size of the letters at which the longest of [words] fits into [room]: the one the person has chosen, or a
/// smaller one.
TextScaler fitWords(BuildContext context, Iterable<String> words, {required TextStyle style, required double room}) {
  final wanted = MediaQuery.textScalerOf(context), size = style.fontSize!;
  var widest = 0.0;
  for (final word in {...words}) {
    final line = TextPainter(text: TextSpan(text: word, style: DefaultTextStyle.of(context).style.merge(style)), textScaler: wanted, textDirection: TextDirection.ltr)..layout();
    widest = max(widest, line.width);
    line.dispose();
  }
  return widest <= room ? wanted : TextScaler.linear(wanted.scale(size) / size * room / widest);
}

/// A short text on one line. Where there is too little room it is drawn smaller instead of being cut off;
/// the line stays as high as it would be. [style] must say how large the letters are.
class OneLine extends StatelessWidget {
  const OneLine(this.text, {super.key, required this.style, this.alignment = Alignment.centerLeft});

  final String text;
  final TextStyle style;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: lineHeight(context, style.fontSize!),
        child: FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: Text(text, maxLines: 1, style: style)),
      );
}

/// A bottom bar with [names] under its icons. Large letters would break the short words, so they grow only as far
/// as every name still fits.
class TabNames extends StatelessWidget {
  const TabNames(this.names, {super.key, this.style = const TextStyle(fontSize: 12, fontWeight: FontWeight.w600), required this.child});

  final List<String> names;

  /// The boldest letters the bar uses.
  final TextStyle style;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.15,
          child: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: fitWords(context, names, style: style, room: box.maxWidth / names.length - 4)),
              child: child,
            ),
          ),
        ),
      );
}
