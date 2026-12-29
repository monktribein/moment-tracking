import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data.dart';
import '../ui.dart';
import 'place_order.dart';

class Header extends StatelessWidget {
  const Header({super.key, required this.name, required this.store, this.role = 'Distributor', this.unread = 0, this.onBell});

  final int unread;
  final VoidCallback? onBell;

  final String name;
  final String role;
  final OrderStore store;

  /// Units on every order that is still alive (not rejected or cancelled).
  int get _units => store.orders.where((o) => !OrderTab.rejected.holds(o)).fold(0, (sum, o) => sum + ((o['totalQuantity'] as num?)?.toInt() ?? 0));

  Widget _count(String label, OrderTab tab) => Expanded(
        child: Column(children: [
          Text(store.loaded ? '${store.orders.where(tab.holds).length}' : '–', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: OneLine(label, alignment: Alignment.center, style: const TextStyle(color: Colors.white70, fontSize: 12))),
        ]),
      );

  @override
  Widget build(BuildContext context) => Stack(children: [
        _card(context),
        if (onBell != null)
          Positioned(
            top: MediaQuery.paddingOf(context).top + 2,
            right: 8,
            child: IconButton(
              tooltip: 'Notifications',
              onPressed: onBell,
              icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_outlined, color: Colors.white)),
            ),
          ),
      ]);

  Widget _card(BuildContext context) => Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 16, 20, 18),
        decoration: const BoxDecoration(gradient: Palette.gradient, borderRadius: BorderRadius.vertical(bottom: Radius.circular(28))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Flexible(child: Text('Eco Sor Distributor', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Palette.gold, fontWeight: FontWeight.w900, letterSpacing: 0.6))),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
              child: Text(role, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
            ),
          ]),
          const SizedBox(height: 4),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(18)),
            child: Row(children: [_count('Placed', OrderTab.all), _count('Pending', OrderTab.pending), _count('Approved', OrderTab.approved), _count('Dispatched', OrderTab.dispatch)]),
          ),
          // The line keeps its place while the orders load.
          Padding(
            padding: const EdgeInsets.only(top: 10, left: 4),
            child: Text(
              !store.loaded ? ' ' : store.orders.isEmpty ? 'No orders placed yet' : '$_units units ordered  ·  last order ${day(store.orders.first['createdAt'])}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
          ),
        ]),
      );
}

class OrderCard extends StatelessWidget {
  const OrderCard({super.key, required this.order, required this.store});

  final Json order;
  final OrderStore store;

  @override
  Widget build(BuildContext context) {
    final items = order['itemCount'] ?? 0;
    return Tile(
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => OrderScreen(store: store, order: order))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('${order['requestNo']}', style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w800, fontSize: 15.5))),
          Pill(orderStatus(orderStage(order))),
        ]),
        const SizedBox(height: 8),
        Text('${day(order['createdAt'])}  ·  $items ${items == 1 ? 'product' : 'products'}  ·  ${order['totalQuantity'] ?? 0} ${order['totalQuantity'] == 1 ? 'unit' : 'units'}', style: const TextStyle(color: Palette.muted, fontSize: 13)),
        if (orderTotal(order) case final total?) Padding(padding: const EdgeInsets.only(top: 4), child: Text(money(total), style: const TextStyle(color: Palette.ink, fontSize: 17, fontWeight: FontWeight.w900))),
        const SizedBox(height: 10),
        Tracker(Track.of(order)),
        const SizedBox(height: 12),
        _PaymentLine(order),
      ]),
    );
  }
}

/// Whether the company has accepted the money for this order.
class _PaymentLine extends StatelessWidget {
  const _PaymentLine(this.order);

  final Json order;

  @override
  Widget build(BuildContext context) {
    final closed = order['status'] == 'rejected' || order['status'] == 'cancelled';
    final (icon, text, color) = switch (order['paymentStatus']) {
      _ when closed && order['paymentStatus'] != 'verified' => (Icons.block, 'This order is closed', Palette.muted),
      'verified' => (Icons.verified, 'Payment verified', Palette.green),
      'rejected' => (Icons.error, 'Payment rejected', Palette.red),
      _ => (Icons.schedule, 'Payment not verified yet', Palette.amber),
    };
    return Row(children: [
      Icon(icon, size: 17, color: color),
      const SizedBox(width: 6),
      Expanded(child: Text(text, style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.w700))),
      const Icon(Icons.chevron_right, color: Palette.muted),
    ]);
  }
}

// ------------------------------------------------------------------ one order

/// Opens the invoice outside the app, where it can be printed or saved as a PDF. Replaced in tests.
typedef PageOpener = Future<bool> Function(Uri page);

Future<bool> _openOutside(Uri page) => launchUrl(page, mode: LaunchMode.externalApplication);

class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key, required this.store, required this.order, this.open = _openOutside});

  final PageOpener open;

  final OrderStore store;
  final Json order;

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  Json? _record;
  bool _opening = false;
  List<Json> _log = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = '${widget.order['id']}';
    if (_error != null) setState(() => _error = null);
    final record = widget.store.order(id);
    final log = widget.store.history(id);
    try {
      await Future.wait([record, log]);
      final (r, l) = (await record, await log);
      if (!mounted) return;
      setState(() {
        _record = r;
        _log = l;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _openInvoice() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _opening = true);
    String? problem;
    try {
      if (!await widget.open(await widget.store.invoice('${widget.order['id']}'))) problem = 'Could not open the invoice.';
    } on ApiException catch (e) {
      problem = e.message;
    } on Exception {
      problem = 'Could not open the invoice.';
    }
    if (problem != null) messenger.showSnackBar(SnackBar(content: Text(problem)));
    if (mounted) setState(() => _opening = false);
  }

  @override
  Widget build(BuildContext context) {
    final record = _record;
    return Scaffold(
      appBar: AppBar(title: Text('${widget.order['requestNo']}')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
          if (record != null && _error != null) StaleNote(_error!, onRetry: _load),
          // The list told most of it already. Only the products and the history are still to come.
          ..._content(record ?? widget.order, whole: record != null),
        ]),
      ),
    );
  }

  /// [whole] is false for what the list of orders knows.
  List<Widget> _content(Json r, {required bool whole}) {
    // An older server's list does not tell how the order was paid.
    final known = whole || r.containsKey('payment');
    final payment = r['payment'] is Map ? Json.from(r['payment'] as Map) : null;
    final bill = Bill.of(r);
    final items = listOf(r['items']);
    return [
      if (widget.store.mayOrder && known) OrderActions(store: widget.store, order: r, ready: whole, onChanged: _load),
      Tile(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Ordered on ${day(r['createdAt'])}', style: const TextStyle(color: Palette.muted, fontSize: 13))),
            Pill(orderStatus(orderStage(r))),
          ]),
          const SizedBox(height: 14),
          _Progress(r),
          if ('${r['rejectionReason'] ?? ''}'.isNotEmpty) _Note('${r['rejectionReason']}'),
          Info('Order total', orderTotal(r) == null ? null : money(orderTotal(r)!)),
          Info('Invoice', r['externalInvoiceRef']),
          Info('Remarks', r['remarks']),
          if (r['hasInvoice'] == true)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(onPressed: _opening ? null : _openInvoice, icon: const Icon(Icons.receipt_long_outlined), label: Text(_opening ? 'Opening…' : 'Open invoice')),
              ),
            ),
        ]),
      ),
      if (r['shipment'] is Map) ...[const Heading('Delivery'), _Shipment(Json.from(r['shipment'] as Map))],
      const Heading('Payment'),
      if (!known) const LinesSkeleton(lines: 3) else Tile(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (bill != null) ...[
            Row(children: [
              Expanded(child: Text(bill.amount == null ? 'Not paid' : money(bill.amount!), style: const TextStyle(color: Palette.ink, fontSize: 24, fontWeight: FontWeight.w900))),
              Pill(payStatus(bill.state)),
            ]),
            const SizedBox(height: 4),
            Text(bill.rejected ? 'The company rejected the payment' : bill.state.hint, style: TextStyle(color: bill.rejected ? Palette.red : Palette.muted, fontSize: 12.5)),
          ] else
            Text(
              r['status'] == 'draft'
                  ? (payment == null ? 'Not paid yet.' : 'Payment of ${money((payment['amount'] as num?) ?? 0)} is saved, but the order is not sent yet.')
                  : payment == null ? 'No payment is due for this order.' : 'This order is closed. Ask the company about your payment of ${money((payment['amount'] as num?) ?? 0)}.',
              style: const TextStyle(color: Palette.muted),
            ),
          if (payment != null) ...[
            const Divider(height: 22, color: Palette.line),
            Info('Method', words(payment['method']).toUpperCase()),
            Info('UTR / Ref.', payment['utrRaw']),
            Info('Paid on', day(payment['paymentDate'])),
            Info('Checked on', dateTime(payment['reviewedAt'])),
            if ('${payment['rejectionReason'] ?? ''}'.isNotEmpty) _Note('${payment['rejectionReason']}'),
          ],
        ]),
      ),
      Heading('Products (${whole ? items.length : r['itemCount'] ?? items.length})'),
      if (!whole) _error != null ? Message(_error!, icon: Icons.cloud_off, onRetry: _load) : LinesSkeleton(lines: ((r['itemCount'] as num?)?.toInt() ?? 1).clamp(1, 6)) else Tile(
        child: Column(children: [
          for (final (i, item) in items.indexed) ...[
            if (i > 0) const Divider(height: 22, color: Palette.line),
            _Item(item),
          ],
          if (items.isNotEmpty) ...[
            const Divider(height: 22, color: Palette.line),
            Row(children: [
              const Expanded(child: Text('Total', style: TextStyle(color: Palette.ink, fontWeight: FontWeight.w800, fontSize: 16))),
              Text(orderTotal(r) == null ? 'Ask the company' : money(orderTotal(r)!), style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w900, fontSize: 17)),
            ]),
          ],
        ]),
      ),
      if (_log.isNotEmpty) ...[
        const Heading('History'),
        Tile(child: Column(children: [for (final entry in _log.reversed) _Entry(entry)])),
      ],
    ];
  }
}

/// Where the goods are: the transport, when they are expected and who received them.
class _Shipment extends StatelessWidget {
  const _Shipment(this.shipment);

  final Json shipment;

  @override
  Widget build(BuildContext context) {
    final (icon, text, color) = switch (shipment['status']) {
      'delivered' => (Icons.task_alt, 'Delivered', Palette.green),
      'dispatched' => (Icons.local_shipping_outlined, 'On the way', Palette.blue),
      'rejected' => (Icons.assignment_return_outlined, 'Delivery failed', Palette.red),
      'cancelled' => (Icons.block, 'Shipment cancelled', Palette.muted),
      _ => (Icons.inventory_2_outlined, 'Being packed', Palette.amber),
    };
    final reason = '${shipment['rejectionReason'] ?? shipment['cancelReason'] ?? ''}';
    return Tile(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w800))),
          Text('${shipment['shipmentNo'] ?? ''}', style: const TextStyle(color: Palette.muted, fontSize: 12.5, fontWeight: FontWeight.w600)),
        ]),
        const SizedBox(height: 6),
        if (shipment['status'] != 'delivered') Info('Expected', day(shipment['expectedDate'])),
        Info('Sent on', dateTime(shipment['dispatchedAt'])),
        Info('Delivered on', dateTime(shipment['deliveredAt'])),
        Info('Received by', shipment['receivedBy']),
        Info('Transporter', shipment['transporter']),
        Info('Vehicle', shipment['vehicleNo']),
        Info('Tracking no.', shipment['trackingNo']),
        if (reason.isNotEmpty) _Note(reason),
      ]),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item(this.item);

  final Json item;

  @override
  Widget build(BuildContext context) {
    final product = item['productSnapshot'] is Map ? Json.from(item['productSnapshot'] as Map) : <String, dynamic>{};
    final detail = [product['model'], product['sku']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · ');
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${product['name'] ?? 'Product'}', style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w700)),
          if (detail.isNotEmpty) Text(detail, style: const TextStyle(color: Palette.muted, fontSize: 12)),
          if (item['unitPrice'] is num) Text('${money(item['unitPrice'] as num)} each', style: const TextStyle(color: Palette.muted, fontSize: 12)),
        ]),
      ),
      const SizedBox(width: 8),
      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text('× ${item['quantity']}', style: const TextStyle(color: Palette.brand, fontWeight: FontWeight.w900, fontSize: 16)),
        if (item['lineAmount'] is num) Text(money(item['lineAmount'] as num), style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w700, fontSize: 13)),
      ]),
    ]);
  }
}

/// Placed → payment verified → approved → sent → delivered.
class _Progress extends StatelessWidget {
  const _Progress(this.order);

  final Json order;

  @override
  Widget build(BuildContext context) {
    final status = order['status'];
    final shipped = order['shipment'] is Map ? (order['shipment'] as Map)['status'] : null;
    final stopped = status == 'rejected' || status == 'cancelled';
    final steps = [
      ('Placed', status != 'draft'),
      ('Payment', order['paymentStatus'] == 'verified'),
      ('Approved', status == 'approved' || status == 'processed'),
      ('Sent', status == 'processed' || status == 'delivered' || shipped == 'dispatched' || shipped == 'delivered'),
      ('Delivered', status == 'delivered' || shipped == 'delivered'),
    ];
    return Row(children: [
      for (final (label, done) in steps)
        Expanded(
          child: Column(children: [
            Container(height: 5, margin: const EdgeInsets.symmetric(horizontal: 2), decoration: BoxDecoration(color: done ? (stopped ? Palette.muted : Palette.brand) : Palette.line, borderRadius: BorderRadius.circular(8))),
            const SizedBox(height: 6),
            Icon(done ? Icons.check_circle : Icons.circle_outlined, size: 18, color: done ? (stopped ? Palette.muted : Palette.brand) : Palette.muted.withValues(alpha: 0.4)),
            const SizedBox(height: 2),
            FittedBox(child: Text(label, style: TextStyle(fontSize: 11, color: done ? Palette.ink : Palette.muted, fontWeight: FontWeight.w600))),
          ]),
        ),
    ]);
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 12, bottom: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Palette.red.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
        child: Text('Reason: $text', style: const TextStyle(color: Palette.red, fontSize: 13, fontWeight: FontWeight.w600)),
      );
}

class _Entry extends StatelessWidget {
  const _Entry(this.entry);

  final Json entry;

  @override
  Widget build(BuildContext context) {
    final (label, color) = orderStatus(entry['toStatus']);
    final reason = '${entry['reason'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 3), child: Icon(Icons.circle, size: 11, color: color)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(entry['toStatus'] == 'under_review' ? 'Under review' : label, style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w700, fontSize: 13.5)),
            Text(dateTime(entry['at']), style: const TextStyle(color: Palette.muted, fontSize: 12)),
            if (reason.isNotEmpty) Text(reason, style: const TextStyle(color: Palette.muted, fontSize: 12)),
          ]),
        ),
      ]),
    );
  }
}
