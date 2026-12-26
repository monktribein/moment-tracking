import 'package:flutter/material.dart';

/// On a tablet, or a phone held sideways, the app stands in the middle at a width that is easy to read
/// instead of being stretched over the whole screen. On an upright phone it changes nothing.
/// Goes into `MaterialApp.builder`.
class CentredApp extends StatelessWidget {
  const CentredApp({super.key, required this.child, this.maxWidth = 840});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.size.width <= maxWidth) return child;
    // The room at the sides already keeps the app clear of a camera cut-out there.
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Center(
        child: SizedBox(
          width: maxWidth,
          child: MediaQuery(
            data: media.copyWith(size: Size(maxWidth, media.size.height), padding: media.padding.copyWith(left: 0, right: 0), viewPadding: media.viewPadding.copyWith(left: 0, right: 0)),
            child: child,
          ),
        ),
      ),
    );
  }
}
