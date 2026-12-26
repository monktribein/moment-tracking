import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';
import 'notifications.dart';
import 'orders.dart';
import 'place_order.dart';
import 'products.dart';

/// The home page: payment / approved / delivered at a glance, the products, and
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

  /// Moves when the search is cleared from outside its box.
  int _round = 0;
  int _unread = 0;

  /// Payments the company is still checking, counted by the server over every order.
  int _checking = 0;

  @override
  void initState() {
    super.initState();
    _loadUnread();
    _loadChecking();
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

  Future<void> _loadChecking() async {
    try {
      final n = dataOf(await store.api.get('/v1/dashboard/distributor'))['paymentsAwaitingVerification'];
      if (mounted && n is num) setState(() => _checking = n.toInt());
    } on Object {
      // The card about it is simply not shown.
    }
  }

  Future<void> _newOrder() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlaceOrderScreen(store: store)));
    if (mounted) await _loadChecking();
  }

  Future<void> _openBell() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NotificationsScreen(api: store.api)));
    await _loadUnread();
  }

  OrderStore get store => widget.store;

  String get _empty => switch (_tab) {
        OrderTab.all => 'You have no orders yet.',
        OrderTab.delivered => 'No order is delivered yet.\nOrders on the way are under Dispatch.',
        _ => 'No ${_tab.label.toLowerCase()} orders.',
      };

  Future<void> _refresh() => Future.wait([store.load(), store.loadProducts(), _loadUnread(), _loadChecking()]);

  void _showAll() => setState(() {
        _tab = OrderTab.all;
        _search = '';
        _round++;
      });

  Widget _stat(String label, IconData icon, Color color, int? count, VoidCallback onTap) => Expanded(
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
                Text(store.loaded && count != null ? '$count' : '–', style: const TextStyle(color: Palette.ink, fontSize: 24, fontWeight: FontWeight.w900)),
                OneLine(label, style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        ),
      );

  Widget _status() {
    final tracks = [for (final o in store.orders) Track.of(o)];
    final payment = tracks.where((t) => t.payment && !t.closed).length;
    final approved = tracks.where((t) => t.approved).length;
    final delivered = store.orders.where(OrderTab.delivered.holds).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(children: [
        _stat('Payment', Icons.payments_rounded, Palette.amber, payment, widget.onOpenPayments),
        const SizedBox(width: 10),
        _stat('Approved', Icons.thumb_up_alt_rounded, Palette.blue, approved, () => setState(() => _tab = OrderTab.approved)),
        const SizedBox(width: 10),
        _stat('Delivered', Icons.task_alt_rounded, Palette.green, store.deliveriesLoaded || delivered > 0 ? delivered : null, () => setState(() => _tab = OrderTab.delivered)),
      ]),
    );
  }

  /// What waits for the distributor, and what waits at the company.
  Widget _attention() {
    final back = store.orders.where((o) => o['status'] == 'correction_required').toList();
    final drafts = store.orders.where((o) => o['status'] == 'draft').toList();
    Widget line(IconData icon, Color color, String text, VoidCallback onTap) => Tile(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: onTap,
          child: Row(children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w700, fontSize: 13.5))),
            const Icon(Icons.chevron_right, color: Palette.muted),
          ]),
        );
    // One order opens straight away; several are listed under Pending.
    void show(List<Json> orders) => orders.length == 1
        ? Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => OrderScreen(store: store, order: orders.first)))
        : setState(() => _tab = OrderTab.pending);
    if (back.isEmpty && drafts.isEmpty && _checking == 0) return const SizedBox.shrink();
    String orders(int n) => n == 1 ? '1 order' : '$n orders';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(children: [
        if (back.isNotEmpty) line(Icons.error_outline, Palette.red, '${orders(back.length)} sent back: correct the payment', () => show(back)),
        if (drafts.isNotEmpty) line(Icons.edit_note, Palette.amber, '${orders(drafts.length)} saved but not sent', () => show(drafts)),
        if (_checking > 0) line(Icons.hourglass_top, Palette.blue, '${_checking == 1 ? '1 payment is' : '$_checking payments are'} being checked by the company', widget.onOpenPayments),
      ]),
    );
  }

  /// The picture, then up to three lines of text, which are taller on a phone with large letters.
  double get _productsHeight => 118 + MediaQuery.textScalerOf(context).scale(50);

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
        Skeleton(
          child: SizedBox(
            height: _productsHeight,
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              children: [
                for (var i = 0; i < 6; i++)
                  Container(
                    width: 138,
                    margin: const EdgeInsets.only(right: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                    child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SkeletonBox(width: 70, height: 70, radius: 12), SizedBox(height: 12), SkeletonBox(width: 104, height: 12), SizedBox(height: 8), SkeletonBox(width: 72, height: 10)]),
                  ),
              ],
            ),
          ),
        )
      else if (store.productsError != null && !store.productsLoaded)
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(store.productsError!, style: const TextStyle(color: Palette.red, fontSize: 13)))
      else if (rows.isEmpty)
        const Padding(padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12), child: Text('No products available.', style: TextStyle(color: Palette.muted)))
      else
        SizedBox(
          height: _productsHeight,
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

  List<Widget> _orders(List<Json> rows, String q) {
    if (!store.loaded) return [store.error != null ? Message(store.error!, icon: Icons.cloud_off, onRetry: store.load) : const CardsSkeleton(lines: 4)];
    final delivered = _tab == OrderTab.delivered;
    if (rows.isEmpty && q.isEmpty && delivered && store.deliveriesLoading) return const [CardsSkeleton(rows: 2, lines: 4)];
    if (rows.isEmpty && q.isEmpty && delivered && store.deliveriesError != null) return [Message(store.deliveriesError!, icon: Icons.cloud_off, onRetry: store.loadDeliveries)];
    final first = store.orders.isEmpty && store.mayOrder;
    return [
      if (store.error != null) StaleNote(store.error!, onRetry: store.load),
      if (rows.isEmpty)
        Message(
          q.isNotEmpty ? 'No order matches "$_search".' : _empty,
          icon: q.isNotEmpty ? Icons.search_off : delivered ? Icons.local_shipping_outlined : Icons.inbox_outlined,
          action: first ? 'Place your first order' : 'Show all orders',
          onAction: first ? _newOrder : store.orders.isEmpty ? null : _showAll,
        ),
      for (final order in rows) OrderCard(order: order, store: store),
      if (delivered && store.deliveriesPartial && !store.deliveriesLoading)
        const Padding(padding: EdgeInsets.only(top: 6), child: Text('Delivery is checked for your newest ${OrderStore.billLimit} open orders. Open an older order to see its delivery.', textAlign: TextAlign.center, style: TextStyle(color: Palette.muted, fontSize: 12.5))),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final q = _search.toLowerCase();
          final rows = store.orders.where(_tab.holds).where((o) => q.isEmpty || '${o['requestNo']}'.toLowerCase().contains(q)).toList();
          return Scaffold(
            floatingActionButton: store.mayOrder ? FloatingActionButton.extended(heroTag: null, onPressed: _newOrder, backgroundColor: Palette.brand, foregroundColor: Colors.white, icon: const Icon(Icons.add_shopping_cart), label: const Text('New order', style: TextStyle(fontWeight: FontWeight.w800))) : null,
            body: RefreshIndicator(
              onRefresh: _refresh,
              edgeOffset: 120,
              child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: EdgeInsets.only(bottom: store.mayOrder ? 92 : 24), children: [
                Header(name: '${store.orders.isEmpty ? widget.name : store.orders.first['distributorName'] ?? widget.name}', store: store, role: widget.role, unread: _unread, onBell: _openBell),
                _status(),
                // It appears when the orders are there, and moves the rest down gently.
                AnimatedSize(duration: const Duration(milliseconds: 200), alignment: Alignment.topCenter, curve: Curves.easeOut, child: _attention()),
                _products(),
                const Padding(padding: EdgeInsets.fromLTRB(18, 10, 18, 0), child: Text('My Orders', style: TextStyle(color: Palette.ink, fontWeight: FontWeight.w800, fontSize: 16))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: SearchField(
                    key: ValueKey(_round),
                    initial: _search,
                    onSearch: (v) => setState(() => _search = v),
                    decoration: const InputDecoration(hintText: 'Search by order number', prefixIcon: Icon(Icons.search), contentPadding: EdgeInsets.symmetric(vertical: 12)),
                  ),
                ),
                const SizedBox(height: 4),
                ChipRow(
                  labels: [for (final t in OrderTab.values) t.label],
                  selected: _tab.index,
                  onSelected: (i) => setState(() => _tab = OrderTab.values[i]),
                ),
                const SizedBox(height: 6),
                // Each card stands in the list by itself, so only those near the screen are built.
                for (final card in _orders(rows, q)) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: card),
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
