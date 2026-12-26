import 'package:flutter/material.dart';

import 'letters.dart';

/// Grey shapes in the place and size of what is still loading, so the screen does not jump when it
/// arrives. They appear after a moment (a fast answer shows no flicker) and breathe softly, except on a
/// phone that asks for less motion.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, required this.child, this.label = 'Loading'});

  final Widget child;

  /// What a screen reader says; the shapes themselves say nothing.
  final String label;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _breath = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final _opacity = Tween(begin: 1.0, end: 0.5).animate(CurvedAnimation(parent: _breath, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _breath.value = 0;
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: widget.label,
        excludeSemantics: true,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 350),
          curve: const Interval(0.4, 1),
          builder: (context, shown, child) => Opacity(opacity: shown, child: child),
          child: FadeTransition(opacity: _opacity, child: widget.child),
        ),
      );
}

/// One grey shape.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 12, this.radius = 6, this.color = const Color(0xFFE2E8F0)});

  const SkeletonBox.circle(double size, {super.key, this.color = const Color(0xFFE2E8F0)})
      : width = size,
        height = size,
        radius = size / 2;

  /// Null takes the whole width.
  final double? width;
  final double height;
  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(width: width, height: height, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius)));
}

/// The place of one line of text that is still loading: as high as the text will be, also with large letters.
class LinePlace extends StatelessWidget {
  const LinePlace(this.size, {super.key, required this.width});

  /// The size of its letters.
  final double size;
  final double width;

  @override
  Widget build(BuildContext context) {
    final height = lineHeight(context, size);
    return SizedBox(
      height: height,
      child: Align(alignment: Alignment.centerLeft, widthFactor: 1, child: Skeleton(child: SkeletonBox(width: width, height: height * .56))),
    );
  }
}

/// Text of uneven length looks like text; the same row always gets the same width.
class _Line extends StatelessWidget {
  const _Line(this.index, {this.height = 12});

  static const _shares = [0.72, 0.54, 0.83, 0.61, 0.46, 0.77, 0.58];

  final int index;
  final double height;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(widthFactor: _shares[index % _shares.length], child: SkeletonBox(height: height));
}

/// Cards in a list: a picture or icon, a title and a second line.
class SkeletonList extends StatelessWidget {
  const SkeletonList({
    super.key,
    this.rows = 6,
    this.picture = true,
    this.lines = 1,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 16),
    this.gap = 10,
    this.radius = 14,
    this.inList = false,
  });

  final int rows;

  /// A round shape at the start of each row.
  final bool picture;

  /// Lines under the title.
  final int lines;
  final EdgeInsets padding;
  final double gap;
  final double radius;

  /// Inside another list: takes only the height of its rows. Otherwise it fills the screen and is cut off there.
  final bool inList;

  @override
  Widget build(BuildContext context) {
    final cards = [
      for (var i = 0; i < rows; i++)
        Container(
          margin: EdgeInsets.only(bottom: gap),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(radius)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (picture) ...[const SkeletonBox.circle(42), const SizedBox(width: 12)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const SizedBox(height: 3),
                _Line(i, height: 13),
                for (var l = 0; l < lines; l++) ...[const SizedBox(height: 10), _Line(i + 3 + l, height: 10)],
                const SizedBox(height: 3),
              ]),
            ),
          ]),
        ),
    ];
    return Skeleton(
      child: inList
          ? Padding(padding: padding, child: Column(children: cards))
          : ListView(physics: const NeverScrollableScrollPhysics(), padding: padding, children: cards),
    );
  }
}

/// Tiles side by side: number cards, products.
class SkeletonGrid extends StatelessWidget {
  const SkeletonGrid({super.key, this.count = 4, this.columns = 2, this.aspectRatio = 1.4, this.height, this.gap = 10, this.radius = 14, this.padding = EdgeInsets.zero});

  final int count;
  final int columns;

  /// Width of a tile divided by its height.
  final double aspectRatio;

  /// The height of a tile, where it does not follow from its width.
  final double? height;
  final double gap;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Skeleton(
        child: GridView(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: columns, childAspectRatio: aspectRatio, mainAxisExtent: height, mainAxisSpacing: gap, crossAxisSpacing: gap),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: padding,
          children: [
            for (var i = 0; i < count; i++)
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(radius)),
                // A stack: on a small tile the shapes come closer instead of not fitting.
                child: Stack(children: [
                  const SkeletonBox(width: 32, height: 32, radius: 10),
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [_Line(i, height: 14), const SizedBox(height: 8), _Line(i + 3, height: 10)]),
                  ),
                ]),
              ),
          ],
        ),
      );
}

/// A page about one thing: a large heading block and lines under it.
class SkeletonPage extends StatelessWidget {
  const SkeletonPage({super.key, this.blocks = 2, this.lines = 5, this.radius = 16, this.padding = const EdgeInsets.all(16)});

  final int blocks;
  final int lines;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Skeleton(
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: padding,
          children: [
            for (var b = 0; b < blocks; b++)
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(radius)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const SkeletonBox(width: 170, height: 16),
                  for (var i = 0; i < lines; i++) ...[const SizedBox(height: 14), _Line(b * 2 + i, height: 11)],
                ]),
              ),
          ],
        ),
      );
}
