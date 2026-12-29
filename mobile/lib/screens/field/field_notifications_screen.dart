import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../api/api_service.dart';
import '../../models/app_notification.dart';
import '../../services/notification_service.dart';
import '../../theme/app_theme.dart';
import 'lead_details_sheet.dart';

/// Acts on a notification's destination: opens the lead's existing details
/// sheet, or switches to the Shift tab. Never opens the wrong lead: a missing
/// id or a lead that is gone (or no longer the agent's) shows a message.
Future<void> openNotificationTarget(
  BuildContext context,
  ApiService api,
  NotificationTarget target,
) async {
  switch (target.destination) {
    case NotificationDestination.none:
      return;
    case NotificationDestination.shift:
      NotificationService.instance.shellTabRequest.value = 0;
      return;
    case NotificationDestination.lead:
      final messenger = ScaffoldMessenger.maybeOf(context);
      void say(String text) =>
          messenger?.showSnackBar(SnackBar(content: Text(text)));
      final id = target.leadId;
      if (id == null || id.isEmpty) {
        say('This notification does not say which lead it is about.');
        return;
      }
      try {
        final lead = await api.fieldGetLead(id);
        if (!context.mounted) return;
        showLeadDetails(
          context,
          lead,
          onChanged: () => NotificationService.instance.leadsChanged.value++,
        );
      } on ApiException catch (e) {
        say(
          e.statusCode == 404
              ? 'This lead is no longer available.'
              : 'Could not open the lead: ${e.message}',
        );
      } catch (_) {
        say('Could not open the lead. Please try again.');
      }
  }
}

/// A tap on a push notification (the phone's notification tray or the
/// in-app banner): marks it read on the server when it carries its id, then
/// goes where it points.
Future<void> openPushTap(
  BuildContext context,
  ApiService api,
  Map<String, dynamic> data,
) async {
  final notificationId = data['notificationId']?.toString() ?? '';
  if (notificationId.isNotEmpty) {
    try {
      await api.fieldMarkNotificationRead(notificationId);
    } catch (_) {
      // Stays unread; the history shows it as such.
    }
    NotificationService.instance.notifyInboxChanged();
  }
  if (!context.mounted) return;
  await openNotificationTarget(
    context,
    api,
    NotificationTarget.from(
      event: data['event']?.toString() ?? '',
      data: data,
    ),
  );
}

enum _Filter { all, unread, read }

class FieldNotificationsScreen extends StatefulWidget {
  const FieldNotificationsScreen({super.key});

  @override
  State<FieldNotificationsScreen> createState() =>
      _FieldNotificationsScreenState();
}

class _FieldNotificationsScreenState extends State<FieldNotificationsScreen> {
  static const _pageSize = 20;

  final ScrollController _scroll = ScrollController();
  final List<AppNotification> _items = [];
  _Filter _filter = _Filter.all;
  int _page = 0;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _generation = 0;

  bool get _hasMore => _items.length < _total;

  List<AppNotification> get _visible =>
      _filter == _Filter.read ? _items.where((n) => n.isRead).toList() : _items;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    NotificationService.instance.inboxVersion.addListener(_onInboxChanged);
    _load();
  }

  @override
  void dispose() {
    NotificationService.instance.inboxVersion.removeListener(_onInboxChanged);
    _scroll.dispose();
    super.dispose();
  }

  /// A push arrived or the app came back: reload quietly (no spinner).
  void _onInboxChanged() => _load(silent: true);

  void _onScroll() {
    if (_scroll.hasClients &&
        _scroll.position.pixels >= _scroll.position.maxScrollExtent - 240) {
      _loadMore();
    }
  }

  Future<void> _load({bool silent = false}) async {
    final generation = ++_generation;
    if (!silent) setState(() => _loading = true);
    try {
      final page = await context.read<ApiService>().fieldGetNotifications(
        page: 1,
        limit: _pageSize,
        unreadOnly: _filter == _Filter.unread,
      );
      if (!mounted || generation != _generation) return;
      NotificationService.instance.setUnread(page.unread);
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _page = 1;
        _total = page.total;
        _loading = false;
        _error = null;
      });
      _fillReadTab();
    } catch (e) {
      if (!mounted || generation != _generation) return;
      // A reload that fails keeps what is already on screen.
      final empty = _items.isEmpty;
      setState(() {
        _loading = false;
        if (empty) _error = _describe(e);
      });
      if (!silent && !empty) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_describe(e))));
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || _error != null) return;
    final generation = _generation;
    setState(() => _loadingMore = true);
    try {
      final page = await context.read<ApiService>().fieldGetNotifications(
        page: _page + 1,
        limit: _pageSize,
        unreadOnly: _filter == _Filter.unread,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        final known = _items.map((n) => n.id).toSet();
        _items.addAll(page.items.where((n) => !known.contains(n.id)));
        _page = page.page;
        _total = page.total;
        _loadingMore = false;
      });
      _fillReadTab();
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  /// The server cannot filter "read", so that tab filters what was loaded;
  /// keep loading pages (a few at most) until it has something to show.
  void _fillReadTab() {
    if (_filter == _Filter.read &&
        _hasMore &&
        _visible.length < _pageSize &&
        _page < 10) {
      _loadMore();
    }
  }

  String _describe(Object e) =>
      e is ApiException ? e.message : 'Could not load notifications.';

  void _setFilter(_Filter filter) {
    if (_filter == filter) return;
    setState(() {
      _filter = filter;
      _items.clear();
      _total = 0;
      _error = null;
    });
    _load();
  }

  Future<void> _open(AppNotification n) async {
    final api = context.read<ApiService>();
    if (!n.isRead) _markRead(api, n);
    await openNotificationTarget(context, api, n.target);
  }

  /// Shows it as read at once and tells the server; unread again when the server did not take it.
  Future<void> _markRead(ApiService api, AppNotification n) async {
    final badge = NotificationService.instance;
    final i = _items.indexWhere((x) => x.id == n.id);
    final list = _generation;
    setState(() {
      if (i >= 0) {
        if (_filter == _Filter.unread) {
          _items.removeAt(i);
          _total = _total > 0 ? _total - 1 : 0;
        } else {
          _items[i] = _items[i].copyWith(isRead: true);
        }
      }
    });
    badge.setUnread(badge.unread.value - 1);
    try {
      await api.fieldMarkNotificationRead(n.id);
    } catch (_) {
      badge.setUnread(badge.unread.value + 1);
      // A list loaded meanwhile already shows what the server says.
      if (!mounted || i < 0 || list != _generation) return;
      setState(() {
        final now = _items.indexWhere((x) => x.id == n.id);
        if (now >= 0) {
          _items[now] = n;
        } else {
          _items.insert(i.clamp(0, _items.length), n);
          _total++;
        }
      });
      return;
    }
    badge.refreshUnread();
  }

  Future<void> _markAllRead() async {
    final badge = NotificationService.instance;
    final before = List.of(_items);
    final unread = badge.unread.value;
    final list = _generation;
    setState(() {
      for (var i = 0; i < _items.length; i++) {
        _items[i] = _items[i].copyWith(isRead: true);
      }
    });
    badge.setUnread(0);
    try {
      await context.read<ApiService>().fieldMarkAllNotificationsRead();
      if (mounted) await _load(silent: true);
    } catch (e) {
      badge.setUnread(unread);
      if (!mounted) return;
      if (list == _generation) {
        setState(() {
          _items
            ..clear()
            ..addAll(before);
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not mark all as read: ${_describe(e)}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          ValueListenableBuilder<int>(
            valueListenable: NotificationService.instance.unread,
            builder: (context, unread, _) => IconButton(
              icon: const Icon(Icons.done_all),
              tooltip: 'Mark all as read',
              onPressed: unread > 0 ? _markAllRead : null,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh Notifications',
            onPressed: _load,
          ),
        ],
        bottom: RefreshLine(_loading && _items.isNotEmpty),
      ),
      body: Column(
        children: [
          _buildFilters(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _load(silent: true),
              child: _buildBody(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilters() {
    Widget chip(_Filter filter, String label) {
      final selected = _filter == filter;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: FilterChip(
          label: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? Colors.white : AppColors.muted,
            ),
          ),
          selected: selected,
          showCheckmark: false,
          selectedColor: AppColors.primary,
          backgroundColor: Colors.white,
          side: BorderSide(
            color: selected ? AppColors.primary : AppColors.border,
          ),
          onSelected: (_) => _setFilter(filter),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ValueListenableBuilder<int>(
          valueListenable: NotificationService.instance.unread,
          builder: (context, unread, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              chip(_Filter.all, 'All'),
              chip(_Filter.unread, unread > 0 ? 'Unread ($unread)' : 'Unread'),
              chip(_Filter.read, 'Read'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _items.isEmpty) return const SkeletonList(rows: 7, gap: 8);
    if (_error != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(32),
        children: [
          const SizedBox(height: 80),
          const Icon(Icons.cloud_off, size: 48, color: AppColors.faint),
          const SizedBox(height: 12),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 16),
          Center(
            child: OutlinedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
            ),
          ),
        ],
      );
    }
    final visible = _visible;
    if (visible.isEmpty) {
      final text = switch (_filter) {
        _Filter.unread => 'You are all caught up. No unread notifications.',
        _Filter.read => 'No read notifications yet.',
        _Filter.all => 'No notifications yet. New leads and updates appear here.',
      };
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(32),
        children: [
          const SizedBox(height: 80),
          const Icon(
            Icons.notifications_none,
            size: 56,
            color: AppColors.faint,
          ),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.muted, fontSize: 14),
          ),
        ],
      );
    }
    return ListView.separated(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: visible.length + (_loadingMore ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        if (i >= visible.length) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        return _NotificationTile(item: visible[i], onTap: _open);
      },
    );
  }
}

class _NotificationTile extends StatelessWidget {
  final AppNotification item;
  final Future<void> Function(AppNotification) onTap;

  const _NotificationTile({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final style = _styleFor(item.event);
    final unread = !item.isRead;
    return Material(
      color: unread ? AppColors.primaryLight : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => onTap(item),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: unread ? AppColors.primary.withAlpha(60) : AppColors.border,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: style.background,
                child: Icon(style.icon, size: 20, color: style.color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title.isEmpty ? 'Notification' : item.title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: unread ? FontWeight.w800 : FontWeight.w600,
                        color: AppColors.text,
                      ),
                    ),
                    if (item.body.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        item.body,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                    if (item.createdAt != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        formatLeadDate(item.createdAt!),
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.faint,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (unread)
                Container(
                  key: const ValueKey('unread-dot'),
                  width: 10,
                  height: 10,
                  margin: const EdgeInsets.only(left: 8, top: 4),
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EventStyle {
  final IconData icon;
  final Color color;
  final Color background;
  const _EventStyle(this.icon, this.color, this.background);
}

/// Icon and colour per backend event; anything unknown gets a plain bell.
_EventStyle _styleFor(String event) {
  switch (event) {
    case 'lead_assigned':
      return const _EventStyle(
        Icons.assignment_ind,
        AppColors.primary,
        AppColors.primaryLight,
      );
    case 'lead_reassigned':
    case 'lead_updated':
      return const _EventStyle(
        Icons.swap_horiz,
        AppColors.info,
        AppColors.infoLight,
      );
    case 'lead_reopened':
      return const _EventStyle(
        Icons.restart_alt,
        AppColors.warning,
        AppColors.warningLight,
      );
    case 'attendance_reminder':
      return const _EventStyle(
        Icons.alarm,
        AppColors.warning,
        AppColors.warningLight,
      );
    case 'admin_announcement':
      return const _EventStyle(
        Icons.campaign,
        AppColors.info,
        AppColors.infoLight,
      );
    case 'lead_approved':
    case 'leave_approved':
      return const _EventStyle(
        Icons.check_circle,
        AppColors.success,
        AppColors.successLight,
      );
    case 'lead_rejected':
    case 'leave_rejected':
      return const _EventStyle(
        Icons.cancel,
        AppColors.danger,
        AppColors.dangerLight,
      );
    default:
      return const _EventStyle(
        Icons.notifications,
        AppColors.muted,
        Color(0xFFF1F5F9),
      );
  }
}
