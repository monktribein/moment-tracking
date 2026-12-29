import 'dart:async';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/resource.dart';
import '../ui/widgets.dart';
import 'business.dart';
import 'field.dart';

const _path = '/v1/notifications';

/// Moves when a push message arrives or one is opened, so the bell counts again.
final notificationsChanged = ValueNotifier<int>(0);

/// The bell on the home screen, with how many notifications are unread. It asks again every minute while
/// the app is in use, when the app comes back to the front and when the list is closed.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key});

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> with WidgetsBindingObserver {
  int _unread = 0;
  bool _inUse = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    notificationsChanged.addListener(_count);
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_inUse) _count();
    });
    _count();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    notificationsChanged.removeListener(_count);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final back = !_inUse && state == AppLifecycleState.resumed;
    _inUse = state == AppLifecycleState.resumed;
    if (back) _count();
  }

  /// Quiet when it fails: the last count stays.
  Future<void> _count() async {
    try {
      final page = await context.api.list(_path, query: {'limit': 1});
      final unread = (page.extra['unread'] as num?)?.toInt() ?? 0;
      if (mounted) setState(() => _unread = unread);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: _unread == 0 ? 'Notifications' : 'Notifications, $_unread unread',
        onPressed: () async {
          await push<void>(context, const NotificationsScreen());
          if (mounted) await _count();
        },
        icon: Badge(
          isLabelVisible: _unread > 0,
          backgroundColor: AppColors.red,
          label: Text(_unread > 99 ? '99+' : '$_unread'),
          child: const Icon(Icons.notifications_outlined, color: Colors.white, size: 27),
        ),
      );
}

/// The record a notification is about; null when this app has no screen for it.
Widget? notificationScreen(Session session, Json n) {
  final data = n['data'];
  if (data is! Map || '${data['entityId'] ?? ''}'.isEmpty) return null;
  final id = '${data['entityId']}';
  return switch (data['entity']) {
    'lead' when session.has('field_tracking') => _Record(leadsResource(), id),
    'complaint' when session.has('service') => _Record(complaintsResource(), id),
    'customer_product' when session.has('service') => ResourceScreen(warrantyResource(list: n['event'] == 'warranty_bill_submitted' ? 'bill_review' : null)),
    _ => null,
  };
}

/// A push message was opened: its notification is read. Quiet when that fails, it then stays unread.
Future<void> markNotificationRead(Api api, Object? id) async {
  if ('${id ?? ''}'.isEmpty) return;
  try {
    await api.post('$_path/$id/read');
    notificationsChanged.value++;
  } catch (_) {}
}

/// What happened in the company, newest first: new leads, complaints, warranty bills and more.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  static const _limit = 30;

  final _scroll = ScrollController();
  final _items = <Json>[];
  int _total = 0;
  int _page = 0;
  bool _loading = true;
  bool _more = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _loadMore();
    });
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final page = await context.api.list(_path, query: {'page': 1, 'limit': _limit});
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _total = page.total;
        _page = 1;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_items.isEmpty) {
        setState(() => _error = '$e');
      } else {
        toast(context, '$e', error: true);
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadMore() async {
    if (_loading || _more || _items.length >= _total) return;
    setState(() => _more = true);
    try {
      final page = await context.api.list(_path, query: {'page': _page + 1, 'limit': _limit});
      if (!mounted) return;
      setState(() {
        // One that arrived meanwhile pushes the others down a page: nothing is shown twice.
        final known = {for (final n in _items) n['id']};
        _items.addAll(page.items.where((n) => !known.contains(n['id'])));
        _total = page.items.isEmpty ? _items.length : page.total;
        _page++;
      });
    } catch (_) {}
    if (mounted) setState(() => _more = false);
  }

  /// Shown as read at once, and as new again if the server did not take it.
  Future<void> _markRead(List<Json> items, String path) async {
    void mark(bool read) => setState(() {
          for (final n in items) {
            n['isRead'] = read;
          }
        });
    mark(true);
    try {
      await context.api.post(path);
    } catch (e) {
      if (!mounted) return;
      mark(false);
      toast(context, '$e', error: true);
    }
  }

  void _open(Json n) {
    if (n['isRead'] != true) unawaited(_markRead([n], '$_path/${n['id']}/read'));
    final screen = notificationScreen(context.session, n);
    if (screen != null) push<void>(context, screen);
  }

  IconData _icon(Json n) {
    final event = '${n['event'] ?? ''}';
    if (event.startsWith('warranty')) return Icons.shield_outlined;
    if (event.startsWith('lead')) return Icons.assignment_outlined;
    if (event.startsWith('leave')) return Icons.beach_access_outlined;
    final entity = n['data'] is Map ? n['data']['entity'] : null;
    return switch (entity) {
      'complaint' => Icons.build_circle_outlined,
      'lead' => Icons.assignment_outlined,
      'customer_product' => Icons.shield_outlined,
      _ => Icons.notifications_outlined,
    };
  }

  @override
  Widget build(BuildContext context) {
    final fresh = [for (final n in _items) if (n['isRead'] != true) n];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [if (fresh.isNotEmpty) TextButton(onPressed: () => _markRead(fresh, '$_path/read-all'), child: const Text('Mark all read'))],
        bottom: RefreshLine(_loading && _items.isNotEmpty),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading && _items.isEmpty
            ? const SkeletonList(rows: 8, lines: 2, radius: 18)
            : _items.isEmpty
                ? ListView(children: [
                    _error != null
                        ? EmptyState(_error!, icon: Icons.cloud_off, action: 'Try again', onAction: _load)
                        : const EmptyState('No notifications yet', icon: Icons.notifications_none),
                  ])
                : ListView.builder(
                    controller: _scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    itemCount: _items.length + (_more ? 1 : 0),
                    itemBuilder: (_, i) => i >= _items.length ? const SkeletonList(rows: 1, lines: 2, radius: 18, inList: true, padding: EdgeInsets.zero) : _tile(_items[i]),
                  ),
      ),
    );
  }

  Widget _tile(Json n) {
    final fresh = n['isRead'] != true;
    final body = '${n['body'] ?? ''}';
    return AppCard(
      onTap: () => _open(n),
      color: fresh ? Color.alphaBlend(AppColors.primary.withValues(alpha: 0.08), Colors.white) : null,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Avatar('', icon: _icon(n), size: 40),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${n['title'] ?? ''}', style: TextStyle(fontWeight: fresh ? FontWeight.w800 : FontWeight.w600, fontSize: 14.5)),
            if (body.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(body, style: const TextStyle(color: AppColors.muted, fontSize: 13))),
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(dateTime(n['createdAt']), style: const TextStyle(color: AppColors.muted, fontSize: 11.5))),
          ]),
        ),
        if (fresh) const Padding(padding: EdgeInsets.only(left: 8, top: 4), child: CircleAvatar(radius: 4.5, backgroundColor: AppColors.primary)),
      ]),
    );
  }
}

/// A record known only by its id: loaded first, so its name and buttons are right from the start.
class _Record extends StatefulWidget {
  const _Record(this.resource, this.id);

  final Resource resource;
  final String id;

  @override
  State<_Record> createState() => _RecordState();
}

class _RecordState extends State<_Record> {
  Json? _row;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final row = await widget.resource.detail!(context.api, {'id': widget.id, '_id': widget.id});
      if (mounted) setState(() => _row = row);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_row != null) return RecordScreen(resource: widget.resource, row: _row!);
    return Scaffold(
      appBar: AppBar(title: Text(widget.resource.title)),
      body: _error == null ? const SkeletonList(rows: 4, lines: 2, radius: 18) : ListView(children: [EmptyState(_error!, icon: Icons.cloud_off, action: 'Try again', onAction: _load)]),
    );
  }
}
