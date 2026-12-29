import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';

/// Order and payment updates for this distributor, newest first.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, required this.api});

  final Api api;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<Json> _items = [];
  bool _loading = true;
  bool _loaded = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final body = await widget.api.get('/v1/notifications', {'limit': '100'});
      if (!mounted) return;
      setState(() {
        _items = listOf(body is Map ? body['data'] : null);
        _loaded = true;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open(Json n) async {
    if (n['isRead'] == true) return;
    setState(() => n['isRead'] = true);
    try {
      await widget.api.post('/v1/notifications/${n['id']}/read');
    } on ApiException {
      if (mounted) setState(() => n['isRead'] = false);
    }
  }

  /// Shown as read at once, and as new again if the server did not take it.
  Future<void> _readAll() async {
    final fresh = [for (final n in _items) if (n['isRead'] != true) n];
    void mark(bool read) => setState(() {
          for (final n in fresh) {
            n['isRead'] = read;
          }
        });
    mark(true);
    try {
      await widget.api.post('/v1/notifications/read-all');
    } on ApiException catch (e) {
      if (!mounted) return;
      mark(false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  IconData _icon(Json n) {
    final e = '${n['event'] ?? ''}${n['title'] ?? ''}'.toLowerCase();
    if (e.contains('complaint')) return Icons.build_rounded;
    if (e.contains('invoice')) return Icons.receipt_long_rounded;
    if (e.contains('pay')) return Icons.payments_rounded;
    if (e.contains('shipment_')) return Icons.cancel_rounded;
    if (e.contains('dispatch') || e.contains('ship') || e.contains('deliver')) return Icons.local_shipping_rounded;
    if (e.contains('approv')) return Icons.thumb_up_alt_rounded;
    if (e.contains('reject') || e.contains('cancel')) return Icons.cancel_rounded;
    return Icons.notifications_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final unread = _items.where((n) => n['isRead'] != true).length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [if (unread > 0) TextButton(onPressed: _readAll, child: const Text('Mark all read'))],
        bottom: RefreshLine(_loading && _loaded),
      ),
      body: !_loaded
          ? _error != null
              ? Center(child: Message(_error!, icon: Icons.cloud_off, onRetry: _load))
              : const SkeletonList(rows: 9, lines: 2, padding: EdgeInsets.all(16), radius: 16)
          : RefreshIndicator(
            onRefresh: _load,
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              // The first place is for what is to be said about the list itself.
              itemCount: _items.length + 1,
              separatorBuilder: (_, i) => SizedBox(height: i == 0 ? 0 : 10),
              itemBuilder: (context, i) {
                if (i == 0) {
                  if (_error != null) return StaleNote(_error!, onRetry: _load);
                  return _items.isEmpty ? const Message('No notifications yet.\nOrder, payment and complaint updates will show here.', icon: Icons.notifications_none) : const SizedBox.shrink();
                }
                final n = _items[i - 1];
                final fresh = n['isRead'] != true;
                return Material(
                  color: fresh ? const Color(0xFFE8F5F3) : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _open(n),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: Palette.line)),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        CircleAvatar(radius: 19, backgroundColor: Palette.brand.withValues(alpha: 0.12), child: Icon(_icon(n), color: Palette.brand, size: 20)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Expanded(child: Text('${n['title'] ?? 'Update'}', style: TextStyle(color: Palette.ink, fontWeight: fresh ? FontWeight.w900 : FontWeight.w700))),
                              if (fresh) Container(width: 9, height: 9, decoration: const BoxDecoration(color: Palette.red, shape: BoxShape.circle)),
                            ]),
                            if ('${n['body'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text('${n['body']}', style: const TextStyle(color: Palette.muted, height: 1.35))),
                            Padding(padding: const EdgeInsets.only(top: 6), child: Text(dateTime(n['createdAt']), style: const TextStyle(color: Palette.muted, fontSize: 12))),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                );
              },
            ),
          ),
    );
  }
}
