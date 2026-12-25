import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Small shared pieces of the newer screens: loading, empty and error states, figures and tags.

/// Loads once, shows the result, and offers "Try again" and pull to refresh.
class AppLoader<T> extends StatefulWidget {
  const AppLoader({super.key, required this.load, required this.builder, this.isEmpty, this.empty});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;
  final bool Function(T data)? isEmpty;
  final Widget? empty;

  @override
  State<AppLoader<T>> createState() => AppLoaderState<T>();
}

class AppLoaderState<T> extends State<AppLoader<T>> {
  T? _data;
  bool _has = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => reload());
  }

  Future<void> reload() async {
    if (!mounted) return;
    if (_error != null) setState(() => _error = null);
    try {
      final data = await widget.load();
      if (mounted) {
        setState(() {
          _data = data;
          _has = true;
          _error = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      if (_has) {
        appSnack(context, '$e', error: true);
      } else {
        setState(() => _error = '$e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return AppNotice(icon: Icons.cloud_off_outlined, title: 'Could not load this', text: _error!, action: OutlinedButton(onPressed: reload, child: const Text('Try again')));
    if (!_has) return const _Skeleton();
    final data = _data as T;
    if (widget.empty != null && (widget.isEmpty?.call(data) ?? false)) {
      return RefreshIndicator(onRefresh: reload, child: LayoutBuilder(builder: (context, c) => SingleChildScrollView(physics: const AlwaysScrollableScrollPhysics(), child: ConstrainedBox(constraints: BoxConstraints(minHeight: c.maxHeight), child: Center(child: widget.empty)))));
    }
    return RefreshIndicator(onRefresh: reload, child: widget.builder(context, data, reload));
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Loading',
        child: ListView(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.all(14), children: [
          for (var i = 0; i < 6; i++)
            Container(
              height: 74,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
              child: Row(children: [
                const CircleAvatar(radius: 20, backgroundColor: AppColors.border),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(height: 11, width: 150, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(6))),
                    const SizedBox(height: 9),
                    Container(height: 9, width: 100, decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(6))),
                  ]),
                ),
              ]),
            ),
        ]),
      );
}

class AppNotice extends StatelessWidget {
  const AppNotice({super.key, required this.icon, required this.title, this.text = '', this.action});

  final IconData icon;
  final String title;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircleAvatar(radius: 34, backgroundColor: AppColors.primaryLight, child: Icon(icon, size: 32, color: AppColors.primary)),
            const SizedBox(height: 14),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: AppColors.text)),
            if (text.isNotEmpty) ...[const SizedBox(height: 6), Text(text, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted, height: 1.4))],
            if (action != null) ...[const SizedBox(height: 14), action!],
          ]),
        ),
      );
}

class AppStat extends StatelessWidget {
  const AppStat(this.label, this.value, this.icon, this.color, {super.key, this.onTap});

  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(11),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(height: 7),
              FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: AppColors.text))),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
            ]),
          ),
        ),
      );
}

class AppStatRow extends StatelessWidget {
  const AppStatRow(this.stats, {super.key});

  final List<AppStat> stats;

  @override
  Widget build(BuildContext context) => Row(children: [
        for (final (i, s) in stats.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: s)],
      ]);
}

class AppTag extends StatelessWidget {
  const AppTag(this.label, this.color, {super.key});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
        child: Text(label, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w800)),
      );
}

void appSnack(BuildContext context, String message, {bool error = false}) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message), backgroundColor: error ? AppColors.danger : null));

/// Asks before something that matters; true only for the action button.
Future<bool> appConfirm(BuildContext context, {required String title, required String message, required String action, bool danger = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(c, true),
            // The app theme makes buttons full width; not in a dialog.
            style: ElevatedButton.styleFrom(minimumSize: const Size(0, 42), backgroundColor: danger ? AppColors.danger : AppColors.primary, foregroundColor: Colors.white),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
