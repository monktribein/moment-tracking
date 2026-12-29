import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';
import 'orders.dart';

/// Has the company received and accepted the money? Paid, New and Due.
class PaymentsScreen extends StatefulWidget {
  const PaymentsScreen({super.key, required this.store});

  final OrderStore store;

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen> {
  PayState? _state;

  OrderStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => store.loadBills());
  }

  Widget _summary(PayState state, IconData icon) {
    final bills = store.bills.where((b) => b.state == state).toList();
    final (label, color) = payStatus(state);
    final total = bills.fold<double>(0, (sum, b) => sum + (b.amount ?? 0));
    // What is due has an amount only when every one of these orders has a total.
    final owed = bills.fold<double?>(0, (sum, b) => sum == null || orderTotal(b.order) == null ? null : sum + orderTotal(b.order)!);
    final counted = state == PayState.due && (owed == null || bills.isEmpty);
    final orders = bills.length == 1 ? 'order' : 'orders';
    final big = !store.billsLoaded ? '–' : counted ? '${bills.length}' : money(state == PayState.due ? owed! : total);
    final small = !store.billsLoaded ? ' ' : counted ? orders : '${bills.length} $orders';
    return Expanded(
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() => _state = state),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: _state == state ? color : Palette.line, width: _state == state ? 1.6 : 1)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 5),
                Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontWeight: FontWeight.w800))),
              ]),
              const SizedBox(height: 8),
              FittedBox(child: Text(big, maxLines: 1, softWrap: false, style: const TextStyle(color: Palette.ink, fontSize: 20, fontWeight: FontWeight.w900))),
              Text(small, style: const TextStyle(color: Palette.muted, fontSize: 11.5)),
            ]),
          ),
        ),
      ),
    );
  }

  static const _monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  static String _monthOf(Bill b) {
    final m = RegExp(r'^(\d{4})-(\d{2})').firstMatch('${b.order['createdAt'] ?? ''}');
    if (m == null) return 'Earlier';
    return '${_monthNames[int.parse(m.group(2)!) - 1]} ${m.group(1)}';
  }

  /// The bills under a heading for each month, with what was paid that month (like a khata).
  List<Widget> _ledger(List<Bill> rows) {
    final out = <Widget>[];
    String? month;
    for (final bill in rows) {
      final m = _monthOf(bill);
      if (m != month) {
        month = m;
        final paid = store.bills.where((b) => _monthOf(b) == m && b.state == PayState.paid).fold<double>(0, (s, b) => s + (b.amount ?? 0));
        out.add(Padding(
          padding: const EdgeInsets.fromLTRB(2, 8, 2, 8),
          child: Row(children: [
            Expanded(child: Text(m, style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w800, fontSize: 15))),
            if (paid > 0) Text('${money(paid)} paid', style: const TextStyle(color: Palette.green, fontWeight: FontWeight.w800, fontSize: 13)),
          ]),
        ));
      }
      out.add(_BillCard(bill: bill, store: store));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final error = store.error ?? store.billsError;
          final waiting = !store.billsLoaded && error == null;
          final rows = store.bills.where((b) => _state == null || b.state == _state).toList();
          return Scaffold(
            appBar: AppBar(title: const Text('Payments')),
            body: Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                // A long sum is made smaller to fit; the three cards stay equally tall.
                child: IntrinsicHeight(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _summary(PayState.paid, Icons.verified),
                    const SizedBox(width: 10),
                    _summary(PayState.fresh, Icons.hourglass_top),
                    const SizedBox(width: 10),
                    _summary(PayState.due, Icons.error_outline),
                  ]),
                ),
              ),
              const SizedBox(height: 6),
              ChipRow(
                labels: ['All', for (final s in PayState.values) s.label],
                selected: _state == null ? 0 : _state!.index + 1,
                onSelected: (i) => setState(() => _state = i == 0 ? null : PayState.values[i - 1]),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: store.load,
                  child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 6, 16, 24), children: [
                    if (waiting)
                      const CardsSkeleton(rows: 4, lines: 3)
                    else if (error != null && !store.billsLoaded)
                      Message(error, icon: Icons.cloud_off, onRetry: store.load)
                    else ...[
                      if (error != null) StaleNote(error, onRetry: store.load),
                      if (rows.isEmpty)
                        Message(
                          _state == null ? 'No payments yet.\nThe payment of each order you place shows here.' : 'Nothing under ${_state!.label}.',
                          icon: Icons.account_balance_wallet_outlined,
                          action: 'Show all payments',
                          onAction: _state == null || store.bills.isEmpty ? null : () => setState(() => _state = null),
                        ),
                      ..._ledger(rows),
                    ],
                    if (store.billsPartial && store.billsLoaded)
                      const Text('Showing payments of your newest ${OrderStore.billLimit} orders.', textAlign: TextAlign.center, style: TextStyle(color: Palette.muted, fontSize: 12)),
                  ]),
                ),
              ),
            ]),
          );
        },
      );
}

class _BillCard extends StatelessWidget {
  const _BillCard({required this.bill, required this.store});

  final Bill bill;
  final OrderStore store;

  @override
  Widget build(BuildContext context) {
    final payment = bill.payment;
    final method = words(payment?['method']).toUpperCase();
    return Tile(
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => OrderScreen(store: store, order: bill.order))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('${bill.order['requestNo']}', style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w800, fontSize: 15))),
          Pill(payStatus(bill.state)),
        ]),
        const SizedBox(height: 8),
        Text(bill.amount == null ? 'Not paid' : money(bill.amount!), style: const TextStyle(color: Palette.ink, fontSize: 21, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text(
          payment == null ? 'Ordered on ${day(bill.order['createdAt'])}' : '$method  ·  ${payment['utrRaw'] ?? ''}  ·  ${day(payment['paymentDate'])}',
          style: const TextStyle(color: Palette.muted, fontSize: 12.5),
        ),
        if (orderTotal(bill.order) case final total?) Text('Order total ${money(total)}', style: const TextStyle(color: Palette.muted, fontSize: 12.5)),
        const SizedBox(height: 8),
        Text(bill.rejected ? 'The company rejected the payment' : bill.state.hint, style: TextStyle(color: payStatus(bill.state).$2, fontSize: 12.5, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}
