import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/theme.dart';

/// Gives every screen the session and API without a state-management package.
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.session, required super.child});

  final Session session;

  static Session of(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.session;

  @override
  bool updateShouldNotify(AppScope old) => old.session != session;
}

extension AppContext on BuildContext {
  Session get session => AppScope.of(this);
  Api get api => AppScope.of(this).api;
}

Future<T?> push<T>(BuildContext context, Widget screen) => Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => screen));

void toast(BuildContext context, String text, {bool error = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(SnackBar(content: Text(text), backgroundColor: error ? AppColors.red : AppColors.ink));
}

Future<bool> confirm(BuildContext context, String title, String message, {String ok = 'Confirm', bool danger = false}) async {
  return await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), style: FilledButton.styleFrom(minimumSize: const Size(0, 40), backgroundColor: danger ? AppColors.red : null), child: Text(ok)),
          ],
        ),
      ) ??
      false;
}

/// New accounts and password resets return a one-time password: show it once, copyable.
Future<void> showTemporaryPassword(BuildContext context, Object? result) async {
  final password = result is Map ? result['temporaryPassword'] : null;
  if (password is! String || password.isEmpty) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.key, color: AppColors.primary),
      title: const Text('Temporary password'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        SelectableText(password, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 1)),
        const SizedBox(height: 8),
        const Text('Share it with the person now. It will not be shown again.', textAlign: TextAlign.center),
      ]),
      actions: [
        TextButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: password)), icon: const Icon(Icons.copy, size: 18), label: const Text('Copy')),
        FilledButton(onPressed: () => Navigator.pop(c), style: FilledButton.styleFrom(minimumSize: const Size(0, 40)), child: const Text('Done')),
      ],
    ),
  );
}

Future<void> openLink(BuildContext context, String url) async {
  try {
    if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) return;
  } catch (_) {}
  if (context.mounted) toast(context, 'Could not open it', error: true);
}

Future<void> call(BuildContext context, String phone) => openLink(context, 'tel:$phone');

class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(14), this.margin = const EdgeInsets.only(bottom: 10), this.color});

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final EdgeInsets margin;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: margin,
        child: Material(
          color: color ?? Colors.white,
          borderRadius: BorderRadius.circular(18),
          elevation: 0.6,
          shadowColor: const Color(0x22312E81),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
        ),
      );
}

class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key});

  final Object? status;

  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.11), borderRadius: BorderRadius.circular(30)),
      child: Text(words(status), style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w800)),
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.icon, this.color = AppColors.primary, this.size = 44});

  final String name;
  final IconData? icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(size * 0.32)),
        child: icon != null ? Icon(icon, color: color, size: size * 0.5) : Text(initials(name), style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: size * 0.33)),
      );
}

class StatCard extends StatelessWidget {
  const StatCard({super.key, required this.label, required this.value, required this.icon, required this.color, this.onTap});

  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => AppCard(
        margin: EdgeInsets.zero,
        onTap: onTap,
        padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Row(children: [Avatar('', icon: icon, color: color, size: 34), const Spacer(), if (onTap != null) const Icon(Icons.chevron_right, size: 18, color: AppColors.muted)]),
          FittedBox(child: Text(value, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: AppColors.ink))),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600)),
        ]),
      );
}

class StatGrid extends StatelessWidget {
  const StatGrid(this.cards, {super.key});

  final List<StatCard> cards;

  @override
  Widget build(BuildContext context) => GridView.count(
        crossAxisCount: MediaQuery.sizeOf(context).width > 600 ? 4 : 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.38,
        padding: EdgeInsets.zero,
        children: cards,
      );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.text, {super.key, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 0, 8),
        child: Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink))),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ]),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.text, {super.key, this.icon = Icons.inbox_outlined, this.action, this.onAction});

  final String text;
  final IconData icon;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Avatar('', icon: icon, size: 72),
          const SizedBox(height: 14),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600)),
          if (action != null) ...[const SizedBox(height: 14), OutlinedButton(onPressed: onAction, child: Text(action!))],
        ]),
      );
}

/// Loads once, with spinner, error + retry and pull to refresh.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;

  @override
  State<Loader<T>> createState() => LoaderState<T>();
}

class LoaderState<T> extends State<Loader<T>> {
  T? _data;
  Object? _error;
  bool _loading = true;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    final generation = ++_generation;
    try {
      final data = await widget.load();
      if (!mounted || generation != _generation) return;
      setState(() {
        _data = data;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = e;
        _loading = false;
      });
      if (_data != null) toast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_data == null) {
      return RefreshIndicator(
        onRefresh: reload,
        child: ListView(children: [
          EmptyState('${_error ?? 'Nothing to show'}', icon: Icons.cloud_off, action: 'Try again', onAction: () {
            setState(() => _loading = true);
            reload();
          }),
        ]),
      );
    }
    return RefreshIndicator(onRefresh: reload, child: widget.builder(context, _data as T, reload));
  }
}
