import 'package:flutter/material.dart';

/// A thin line under the app bar (`AppBar(bottom: RefreshLine(loading))`) while a page that already shows
/// something is loaded again. It keeps its two pixels when idle, so nothing moves.
class RefreshLine extends StatelessWidget implements PreferredSizeWidget {
  const RefreshLine(this.active, {super.key, this.color});

  final bool active;

  /// For an app bar on which the app's main colour does not show.
  final Color? color;

  @override
  Size get preferredSize => const Size.fromHeight(2);

  @override
  Widget build(BuildContext context) => SizedBox(height: 2, child: active ? LinearProgressIndicator(minHeight: 2, color: color, backgroundColor: color == null ? null : Colors.transparent) : null);
}
