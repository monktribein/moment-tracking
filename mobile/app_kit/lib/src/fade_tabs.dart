import 'package:flutter/material.dart';

/// The pages behind a bottom bar. Each is built the first time it is opened, so signing in does not load
/// them all, and keeps its place afterwards. The opened one fades in; nothing moves on the others.
class FadeTabs extends StatefulWidget {
  const FadeTabs({super.key, required this.index, required this.count, required this.builder});

  final int index;
  final int count;
  final Widget Function(int index) builder;

  @override
  State<FadeTabs> createState() => _FadeTabsState();
}

class _FadeTabsState extends State<FadeTabs> with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 180), value: 1);
  late final _opacity = CurvedAnimation(parent: _fade, curve: Curves.easeOut);
  late final _opened = <int>{widget.index};

  @override
  void didUpdateWidget(FadeTabs old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    _opened.add(widget.index);
    if (!MediaQuery.disableAnimationsOf(context)) _fade.forward(from: 0);
  }

  @override
  void dispose() {
    _opacity.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _opacity,
        child: IndexedStack(
          index: widget.index,
          children: [for (var i = 0; i < widget.count; i++) _opened.contains(i) ? TickerMode(enabled: i == widget.index, child: widget.builder(i)) : const SizedBox.shrink()],
        ),
      );
}
