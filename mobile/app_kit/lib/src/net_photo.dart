import 'package:flutter/material.dart';

import 'skeleton.dart';

/// A picture to look at closely: as large as its place allows, and two fingers make it larger. While it
/// loads, a ring shows how much has arrived.
class ZoomPhoto extends StatelessWidget {
  const ZoomPhoto(this.url, {super.key, this.color = Colors.white, this.maxScale = 6});

  final String url;

  /// Of the ring, and of the icon that stands in when the picture cannot be loaded.
  final Color color;
  final double maxScale;

  @override
  Widget build(BuildContext context) => InteractiveViewer(
        maxScale: maxScale,
        child: Image.network(
          url,
          fit: BoxFit.contain,
          loadingBuilder: (_, child, progress) {
            if (progress == null) return child;
            final size = progress.expectedTotalBytes;
            return Center(child: CircularProgressIndicator(color: color, value: size == null ? null : progress.cumulativeBytesLoaded / size));
          },
          errorBuilder: (_, _, _) => Center(child: Icon(Icons.broken_image_outlined, color: color, size: 48)),
        ),
      );
}

/// A small picture from the internet in a box that has its final size from the start: a grey shape while
/// it loads, a soft fade when it is there, an icon when it cannot be loaded. It is unpacked in about the
/// size it is shown in, so a list of large photos does not fill the phone's memory.
class NetPhoto extends StatelessWidget {
  const NetPhoto(this.url, {super.key, required this.width, required this.height, this.fit = BoxFit.cover, this.radius = 0, this.missing, this.label});

  final String url;
  final double width;
  final double height;
  final BoxFit fit;
  final double radius;

  /// Stands in when the picture cannot be loaded.
  final Widget? missing;

  /// What a screen reader says for the picture.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final longest = width > height ? width : height;
    // A wide photo in a square box is cut at the sides: with some room to spare its height is still sharp.
    final pixels = (longest * MediaQuery.devicePixelRatioOf(context) * 1.6).round();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: Image.network(
          url,
          width: width,
          height: height,
          fit: fit,
          cacheWidth: pixels > 0 ? pixels : null,
          semanticLabel: label,
          excludeFromSemantics: label == null,
          errorBuilder: (_, _, _) => missing ?? ColoredBox(color: const Color(0xFFF1F5F9), child: Center(child: Icon(Icons.broken_image_outlined, size: (width < height ? width : height) * 0.4, color: const Color(0xFF94A3B8)))),
          frameBuilder: (context, child, frame, atOnce) {
            if (atOnce) return child;
            return Stack(fit: StackFit.expand, children: [
              if (frame == null) SkeletonBox(width: width, height: height, radius: 0),
              AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: const Duration(milliseconds: 200), child: child),
            ]);
          },
        ),
      ),
    );
  }
}
