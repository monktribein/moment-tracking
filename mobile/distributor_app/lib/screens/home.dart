import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';
import 'notifications.dart';
import 'orders.dart';
import 'products.dart';

/// The home page: payment / approved / done at a glance, the products, and
/// the orders with their tracking.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.store, required this.name, required this.role, required this.onOpenPayments, required this.arrived});

  final OrderStore store;
  final String name;
  final String role;
  final VoidCallback onOpenPayments;

  /// Fires when a push message arrives: the bell counts again.
  final Listenable arrived;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  OrderTab _tab = OrderTab.all;
  String _search = '';
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    _loadUnread();
    widget.arrived.addListener(_loadUnread);
  }

  @override
  void dispose() {
    widget.arrived.removeListener(_loadUnread);
    super.dispose();
  }

  Future<void> _loadUnread() async {
    try {
      final body = await store.api.get('/v1/notifications', {'limit': '1', 'unread': 'true'});
      final n = body is Map ? body['unread'] : null;
      if (mounted && n is num) setState(() => _unread = n.toInt());
    } on Object {
      // The bell simply shows no count.
    }
  }

  Future<void> _openBell() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NotificationsScreen(api: store.api)));
    await _loadUnread();
  }

  OrderStore get store => widget.store;

  String get _empty => switch (_tab) {
        OrderTab.all => 'You have no orders yet.',
        OrderTab.delivered => 'Delivery is not recorded in the system yet.\nOrders that have been sent are under Dispatch.',
        _ => 'No ${_tab.label.toLowerCase()} orders.',
      };

  Future<void> _refresh() => Future.wait([store.load(), store.loadProducts(), _loadUnread()]);

  Widget _stat(String label, IconData icon, Color color, int count, VoidCallback onTap) => Expanded(
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: Palette.line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
                  child: Icon(icon, size: 19, color: color),
                ),
                const SizedBox(height: 10),
                Text(store.loaded ? '$count' : '–', style: const TextStyle(color: Palette.ink, fontSize: 24, fontWeight: FontWeight.w900)),
                Text(label, style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        ),
      );

  Widget _status() {
    final tracks = [for (final o in store.orders) Track.of(o)];
    final payment = tracks.where((t) => t.payment && !t.closed).length;
    final approved = tracks.where((t) => t.approved).length;
    final done = tracks.where((t) => t.done).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(children: [
        _stat('Payment', Icons.payments_rounded, Palette.amber, payment, widget.onOpenPayments),
        const SizedBox(width: 10),
        _stat('Approved', Icons.thumb_up_alt_rounded, Palette.blue, approved, () => setState(() => _tab = OrderTab.approved)),
        const SizedBox(width: 10),
        _stat('Done', Icons.task_alt_rounded, Palette.green, done, () => setState(() => _tab = OrderTab.dispatch)),
      ]),
    );
  }

  Widget _products() {
    final rows = store.products.take(10).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 8, 0),
        child: Row(children: [
          const Expanded(child: Text('Products', style: TextStyle(color: Palette.ink, fontWeight: FontWeight.w800, fontSize: 16))),
          if (store.products.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ProductsScreen(store: store))),
              child: Text('View all (${store.products.length})'),
            ),
        ]),
      ),
      if (store.productsLoading && !store.productsLoaded)
        const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
      else if (store.productsError != null && !store.productsLoaded)
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(store.productsError!, style: const TextStyle(color: Palette.red, fontSize: 13)))
      else if (rows.isEmpty)
        const Padding(padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12), child: Text('No products available.', style: TextStyle(color: Palette.muted)))
      else
        SizedBox(
          height: 168,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, i) => _ProductCard(rows[i]),
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final q = _search.trim().toLowerCase();
          final rows = store.orders.where(_tab.holds).where((o) => q.isEmpty || '${o['requestNo']}'.toLowerCase().contains(q)).toList();
          return Scaffold(
            body: RefreshIndicator(
              onRefresh: _refresh,
              edgeOffset: 120,
              child: ListView(padding: EdgeInsets.zero, children: [
                Header(name: '${store.orders.isEmpty ? widget.name : store.orders.first['distributorName'] ?? widget.name}', store: store, role: widget.role, unread: _unread, onBell: _openBell),
                _status(),
                _products(),
                const Padding(padding: EdgeInsets.fromLTRB(18, 10, 18, 0), child: Text('My Orders', style: TextStyle(color: Palette.ink, fontWeight: FontWeight.w800, fontSize: 16))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: TextField(
                    onChanged: (v) => setState(() => _search = v),
                    decoration: const InputDecoration(hintText: 'Search by order number', prefixIcon: Icon(Icons.search), contentPadding: EdgeInsets.symmetric(vertical: 12)),
                  ),
                ),
                const SizedBox(height: 4),
                ChipRow(
                  labels: [for (final t in OrderTab.values) t.label],
                  selected: _tab.index,
                  onSelected: (i) => setState(() => _tab = OrderTab.values[i]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                  child: Column(children: [
                    if (store.loading && !store.loaded)
                      const Padding(padding: EdgeInsets.only(top: 60), child: Center(child: CircularProgressIndicator()))
                    else if (store.error != null)
                      Message(store.error!, icon: Icons.cloud_off, onRetry: store.load)
                    else if (rows.isEmpty)
                      Message(q.isNotEmpty ? 'No order matches "${_search.trim()}".' : _empty, icon: q.isNotEmpty ? Icons.search_off : _tab == OrderTab.delivered ? Icons.local_shipping_outlined : Icons.inbox_outlined)
                    else
                      for (final order in rows) OrderCard(order: order, store: store),
                  ]),
                ),
              ]),
            ),
          );
        },
      );
}

class _ProductCard extends StatelessWidget {
  const _ProductCard(this.product);

  final Json product;

  @override
  Widget build(BuildContext context) {
    final detail = [product['model'], product['sku']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · ');
    return SizedBox(
      width: 138,
      child: Material(
        color: Colors.white,
        elevation: 0.6,
        shadowColor: const Color(0x22134E4A),
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showProduct(context, product),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ProductImage(product, size: 70),
              const SizedBox(height: 8),
              Text('${product['name'] ?? 'Product'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w800, fontSize: 13, height: 1.2)),
              if (detail.isNotEmpty) Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Palette.muted, fontSize: 11.5)),
            ]),
          ),
        ),
      ),
    );
  }
}
