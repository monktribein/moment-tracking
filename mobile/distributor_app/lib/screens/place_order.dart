import 'dart:math';
import 'dart:typed_data';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data.dart';
import '../ui.dart';
import 'products.dart';

/// Placing an order: choose products, then send the payment details with a photo of the receipt.
/// The order is a draft on the server until the payment is sent, so nothing typed is lost.

/// Whether this login may place orders; the server decides with `purchases.create`.
bool mayPlaceOrders(Json? user) => user?['permissions'] is List && (user!['permissions'] as List).contains('purchases.create');

const payMethods = [('upi', 'UPI'), ('neft', 'NEFT'), ('rtgs', 'RTGS'), ('imps', 'IMPS'), ('bank_transfer', 'Bank transfer'), ('cheque', 'Cheque'), ('cash', 'Cash')];

/// The writes behind an order.
extension PlaceOrders on OrderStore {
  /// A new draft. The same [key] never makes a second order when a request is sent again.
  Future<Json> createOrder(Json body, String key) async {
    final data = dataOf(await api.post('/v1/purchase-requests', body, {'Idempotency-Key': key}));
    return data['request'] is Map ? Json.from(data['request'] as Map) : data;
  }

  Future<Json> editOrder(String id, Json body) async => dataOf(await api.patch('/v1/purchase-requests/$id/draft', body));

  Future<void> sendPayment(String id, Map<String, String> fields, Uint8List photo, String name) => api.upload('/v1/purchase-requests/$id/payment-proof', fields, photo, name);

  /// Hands the order to the company: the first time, or again after a correction.
  Future<void> sendOrder(Json order) => api.post('/v1/purchase-requests/${order['id']}/${order['status'] == 'correction_required' ? 'resubmit' : 'submit'}');

  Future<void> cancelOrder(String id, String reason) => api.post('/v1/purchase-requests/$id/cancel', {if (reason.isNotEmpty) 'reason': reason});
}

void _say(BuildContext context, String text, {bool error = false}) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text), backgroundColor: error ? Palette.red : null, behavior: SnackBarBehavior.floating));

String _units(int n) => '$n ${n == 1 ? 'unit' : 'units'}';

/// Choose products and quantities, for a new order or an [order] that is still open for changes.
class PlaceOrderScreen extends StatefulWidget {
  const PlaceOrderScreen({super.key, required this.store, this.order});

  final OrderStore store;

  /// The full record of the order being changed.
  final Json? order;

  @override
  State<PlaceOrderScreen> createState() => _PlaceOrderScreenState();
}

class _PlaceOrderScreenState extends State<PlaceOrderScreen> {
  final _qty = <String, int>{};
  final _remarks = TextEditingController();
  String _query = '';

  /// Moves when the search is cleared from outside its box.
  int _round = 0;
  bool _onlyChosen = false;
  bool _busy = false;
  late String _key = _newKey();

  OrderStore get store => widget.store;
  bool get _editing => widget.order != null;

  static String _newKey() => 'dst-${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 32)}';

  @override
  void initState() {
    super.initState();
    for (final item in listOf(widget.order?['items'])) {
      _qty['${item['productId']}'] = (item['quantity'] as num?)?.toInt() ?? 1;
    }
    _remarks.text = '${widget.order?['remarks'] ?? ''}';
    if (!store.productsLoaded && !store.productsLoading) WidgetsBinding.instance.addPostFrameCallback((_) => store.loadProducts());
  }

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  /// The price of a product in this order: what was agreed when an order was sent and came back, else today's.
  num? _price(String id) {
    if (widget.order?['status'] == 'correction_required') {
      for (final item in listOf(widget.order?['items'])) {
        if ('${item['productId']}' == id && item['unitPrice'] is num) return item['unitPrice'] as num;
      }
    }
    for (final p in store.products) {
      if ('${p['id']}' == id) return p['price'] as num?;
    }
    return null;
  }

  /// What the chosen products cost, or null while one of them has no price.
  num? _total() {
    num sum = 0;
    for (final e in _qty.entries) {
      final price = _price(e.key);
      if (price == null) return null;
      sum += price * e.value;
    }
    // Paise, without the dust of adding fractions.
    return (sum * 100).round() / 100;
  }

  void _showAll() => setState(() {
        _query = '';
        _onlyChosen = false;
        _round++;
      });

  void _set(String id, int quantity) => setState(() {
        quantity <= 0 ? _qty.remove(id) : _qty[id] = min(quantity, 100000);
        // Another order now, so not a repeat of the one sent before.
        _key = _newKey();
      });

  Future<void> _type(Json product) async {
    final id = '${product['id']}';
    final value = await showDialog<int>(context: context, builder: (_) => _QuantityDialog(name: '${product['name']}', start: _qty[id] ?? 1));
    if (value != null && mounted) _set(id, value);
  }

  Future<void> _next() async {
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    final body = {
      'items': [for (final e in _qty.entries) {'productId': e.key, 'quantity': e.value}],
      if (_remarks.text.trim().isNotEmpty || _editing) 'remarks': _remarks.text.trim(),
    };
    final navigator = Navigator.of(context);
    try {
      if (_editing) {
        await store.editOrder('${widget.order!['id']}', body);
        if (!mounted) return;
        _say(context, 'Products saved');
        navigator.pop(true);
        return;
      }
      final order = await store.createOrder(body, _key);
      if (!mounted) return;
      store.load();
      navigator.pushReplacement(MaterialPageRoute<void>(builder: (_) => PayOrderScreen(store: store, order: order)));
    } on ApiException catch (e) {
      if (!mounted) return;
      _say(context, e.message, error: true);
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final q = _query.toLowerCase();
          final rows = [
            for (final p in store.products)
              if ((!_onlyChosen || _qty.containsKey('${p['id']}')) && productMatches(p, q)) p,
          ];
          final units = _qty.values.fold(0, (a, b) => a + b);
          final total = _total();
          return Scaffold(
            appBar: AppBar(title: Text(_editing ? 'Change products' : 'New order')),
            body: Column(children: [
              if (!_editing) const _Steps(0),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: SearchField(
                  key: ValueKey(_round),
                  onSearch: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(hintText: 'Search name, model or SKU', prefixIcon: Icon(Icons.search), contentPadding: EdgeInsets.symmetric(vertical: 12)),
                ),
              ),
              ChipRow(labels: ['All products', 'Chosen (${_qty.length})'], selected: _onlyChosen ? 1 : 0, onSelected: (i) => setState(() => _onlyChosen = i == 1)),
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                  if (store.productsLoading && !store.productsLoaded)
                    const CardsSkeleton(rows: 7, lines: 1, picture: true)
                  else if (store.productsError != null && !store.productsLoaded)
                    Message(store.productsError!, icon: Icons.cloud_off, onRetry: store.loadProducts)
                  else if (store.products.isEmpty)
                    const Message('Your company has not added its products yet.', icon: Icons.inventory_2_outlined)
                  else if (rows.isEmpty)
                    Message(q.isEmpty ? 'Nothing chosen yet.' : 'No product matches "$_query".', icon: q.isEmpty ? Icons.inventory_2_outlined : Icons.search_off, action: 'Show all products', onAction: _showAll)
                  else
                    for (final p in rows) _ProductLine(product: p, price: _price('${p['id']}'), quantity: _qty['${p['id']}'] ?? 0, onChanged: (n) => _set('${p['id']}', n), onType: () => _type(p)),
                  if (_qty.isNotEmpty) ...[
                    const Heading('Note for the company'),
                    TextField(
                      controller: _remarks,
                      minLines: 2,
                      maxLines: 4,
                      maxLength: 1000,
                      onChanged: (_) => _key = _newKey(),
                      decoration: const InputDecoration(hintText: 'For example: deliver before Friday (optional)', counterText: ''),
                    ),
                  ],
                ]),
              ),
            ]),
            bottomNavigationBar: _BottomBar(
              title: _qty.isEmpty ? 'Choose at least one product' : '${_qty.length} ${_qty.length == 1 ? 'product' : 'products'} · ${_units(units)}${total == null ? '' : ' · ${money(total)}'}',
              label: _editing ? 'Save products' : 'Continue to payment',
              busy: _busy,
              onPressed: _qty.isEmpty ? null : _next,
            ),
          );
        },
      );
}

class _QuantityDialog extends StatefulWidget {
  const _QuantityDialog({required this.name, required this.start});

  final String name;
  final int start;

  @override
  State<_QuantityDialog> createState() => _QuantityDialogState();
}

class _QuantityDialogState extends State<_QuantityDialog> {
  late final _text = TextEditingController(text: '${widget.start}')..selection = TextSelection(baseOffset: 0, extentOffset: '${widget.start}'.length);
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    final n = int.tryParse(_text.text.trim());
    if (n == null || n < 0 || n > 100000) {
      setState(() => _error = 'Enter a whole number');
      return;
    }
    Navigator.pop(context, n);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        content: TextField(controller: _text, autofocus: true, keyboardType: TextInputType.number, onSubmitted: (_) => _done(), decoration: InputDecoration(labelText: 'Quantity', errorText: _error)),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')), TextButton(onPressed: _done, child: const Text('Set'))],
      );
}

class _ProductLine extends StatelessWidget {
  const _ProductLine({required this.product, required this.price, required this.quantity, required this.onChanged, required this.onType});

  final Json product;
  final num? price;
  final int quantity;
  final ValueChanged<int> onChanged;

  /// Type the number instead of tapping it up.
  final VoidCallback onType;

  @override
  Widget build(BuildContext context) {
    final detail = [product['model'], product['sku']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · ');
    return Tile(
      padding: const EdgeInsets.all(12),
      onTap: () => showProduct(context, product),
      child: Row(children: [
        ProductImage(product, size: 52),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${product['name'] ?? 'Product'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w800, height: 1.2)),
            if (detail.isNotEmpty) Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Palette.muted, fontSize: 12)),
            if (price case final price?) Text(money(price), style: const TextStyle(color: Palette.brand, fontWeight: FontWeight.w800, fontSize: 13.5)),
          ]),
        ),
        const SizedBox(width: 8),
        if (quantity == 0)
          OutlinedButton(
            onPressed: () => onChanged(1),
            style: OutlinedButton.styleFrom(foregroundColor: Palette.brand, side: const BorderSide(color: Palette.brand), padding: const EdgeInsets.symmetric(horizontal: 16), minimumSize: const Size(0, 40)),
            child: const Text('Add', style: TextStyle(fontWeight: FontWeight.w800)),
          )
        else
          Container(
            decoration: BoxDecoration(color: const Color(0xFFD7EFEB), borderRadius: BorderRadius.circular(12)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: 'One less', visualDensity: VisualDensity.compact, onPressed: () => onChanged(quantity - 1), icon: const Icon(Icons.remove, size: 19, color: Palette.deep)),
              InkWell(
                onTap: onType,
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10), child: Text('$quantity', style: const TextStyle(color: Palette.deep, fontWeight: FontWeight.w900, fontSize: 16))),
              ),
              IconButton(tooltip: 'One more', visualDensity: VisualDensity.compact, onPressed: () => onChanged(quantity + 1), icon: const Icon(Icons.add, size: 19, color: Palette.deep)),
            ]),
          ),
      ]),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.title, required this.label, required this.busy, required this.onPressed, this.error});

  final String title;
  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  /// What stopped it, shown right above the button.
  final String? error;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        elevation: 8,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(error ?? title, textAlign: TextAlign.center, style: TextStyle(color: error == null ? Palette.muted : Palette.red, fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 8),
              FilledButton(onPressed: busy ? null : onPressed, child: busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(label)),
            ]),
          ),
        ),
      );
}

/// Where the distributor is: products, then payment.
class _Steps extends StatelessWidget {
  const _Steps(this.at);

  final int at;

  @override
  Widget build(BuildContext context) {
    Widget step(int i, String label) => Row(children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: i <= at ? Palette.brand : Palette.line,
            child: i < at ? const Icon(Icons.check, size: 15, color: Colors.white) : Text('${i + 1}', style: TextStyle(color: i <= at ? Colors.white : Palette.muted, fontSize: 12, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(color: i <= at ? Palette.ink : Palette.muted, fontWeight: FontWeight.w700, fontSize: 13)),
        ]);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 6),
      child: Row(children: [
        step(0, 'Products'),
        Expanded(child: Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 10), color: at > 0 ? Palette.brand : Palette.line)),
        step(1, 'Payment'),
      ]),
    );
  }
}

// ------------------------------------------------------------------ payment

/// The payment of a draft, or a new one after the company sent the order back.
class PayOrderScreen extends StatefulWidget {
  const PayOrderScreen({super.key, required this.store, required this.order});

  final OrderStore store;
  final Json order;

  @override
  State<PayOrderScreen> createState() => _PayOrderScreenState();
}

class _PayOrderScreenState extends State<PayOrderScreen> {
  static const _maxPhoto = 5 * 1024 * 1024;

  final _amount = TextEditingController();
  final _utr = TextEditingController();
  String _method = 'upi';
  DateTime _date = DateTime.now();
  Uint8List? _photo;
  String _photoName = 'receipt.jpg';
  bool _busy = false;
  String? _error;

  /// The payment reached the server, only handing the order over is left.
  bool _paid = false;

  @override
  void dispose() {
    _amount.dispose();
    _utr.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_library_outlined, color: Palette.brand), title: const Text('Choose a screenshot or photo'), onTap: () => Navigator.pop(context, ImageSource.gallery)),
          ListTile(leading: const Icon(Icons.photo_camera_outlined, color: Palette.brand), title: const Text('Take a photo'), onTap: () => Navigator.pop(context, ImageSource.camera)),
        ]),
      ),
    );
    if (source == null) return;
    try {
      final file = await ImagePicker().pickImage(source: source, maxWidth: 1800, maxHeight: 1800, imageQuality: 80);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.length > _maxPhoto) {
        _say(context, 'The photo is larger than 5 MB. Choose a smaller one.', error: true);
        return;
      }
      setState(() {
        _photo = bytes;
        // Named after what the photo really is; a phone's own file name can be anything.
        _photoName = bytes.length > 3 && bytes[0] == 0x89 && bytes[1] == 0x50 ? 'receipt.png' : 'receipt.jpg';
        _error = null;
      });
    } on Exception {
      if (mounted) _say(context, 'Could not open the photo. Try another one.', error: true);
    }
  }

  String? _problem() {
    final amount = double.tryParse(_amount.text.trim().replaceAll(',', ''));
    if (amount == null || amount <= 0) return 'Enter the amount you paid.';
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(_amount.text.trim().replaceAll(',', ''))) return 'The amount can have at most 2 decimals.';
    if (_utr.text.replaceAll(RegExp('[^A-Za-z0-9]'), '').length < 6) return 'Enter the UTR or reference number: at least 6 letters or digits.';
    if (_photo == null) return 'Add a photo or screenshot of the payment.';
    return null;
  }

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    final problem = _paid ? null : _problem();
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final store = widget.store;
    try {
      if (!_paid) {
        final d = _date;
        await store.sendPayment('${widget.order['id']}', {
          'amount': _amount.text.trim().replaceAll(',', ''),
          'method': _method,
          'paymentDate': '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
          'utr': _utr.text.trim(),
        }, _photo!, _photoName);
        _paid = true;
      }
      await store.sendOrder(widget.order);
      if (!mounted) return;
      store.load();
      setState(() => _busy = false);
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.check_circle, color: Palette.green, size: 52),
          title: const Text('Order sent'),
          content: Text('${widget.order['requestNo'] ?? 'Your order'} is with the company. You will be told when the payment is checked and the order is approved.', textAlign: TextAlign.center),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _paid ? 'The payment is saved, but the order was not sent: ${e.message}' : e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final again = widget.order['status'] == 'correction_required';
    final total = orderTotal(widget.order);
    return Scaffold(
      appBar: AppBar(title: Text(again ? 'Send payment again' : 'Payment')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!again) const _Steps(1),
          const SizedBox(height: 6),
          Tile(
            child: Row(children: [
              const Icon(Icons.receipt_long, color: Palette.brand),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  again ? '${widget.order['requestNo']}: enter the corrected payment.' : '${widget.order['requestNo'] ?? 'Your order'} is saved. Send the payment details now, or later from My Orders.',
                  style: const TextStyle(color: Palette.ink, fontSize: 13.5, height: 1.35),
                ),
              ),
            ]),
          ),
          if (total != null)
            Tile(
              child: Row(children: [
                const Expanded(child: Text('Order total', style: TextStyle(color: Palette.muted, fontWeight: FontWeight.w700))),
                Text(money(total), style: const TextStyle(color: Palette.ink, fontSize: 20, fontWeight: FontWeight.w900)),
              ]),
            ),
          AbsorbPointer(
            absorbing: _busy || _paid,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                decoration: const InputDecoration(labelText: 'Amount paid', prefixText: '₹ '),
              ),
              const SizedBox(height: 16),
              const Heading('Paid by'),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final (value, label) in payMethods)
                  ChoiceChip(
                    label: Text(label),
                    selected: _method == value,
                    showCheckmark: false,
                    selectedColor: Palette.brand,
                    backgroundColor: Colors.white,
                    labelStyle: TextStyle(fontFamily: 'Roboto', color: _method == value ? Colors.white : Palette.ink, fontWeight: FontWeight.w700),
                    onSelected: (_) => setState(() => _method = value),
                  ),
              ]),
              const SizedBox(height: 14),
              TextField(controller: _utr, maxLength: 60, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'UTR / reference number', counterText: '')),
              const SizedBox(height: 14),
              InkWell(
                onTap: () async {
                  final now = DateTime.now();
                  final d = await showDatePicker(context: context, initialDate: _date, firstDate: now.subtract(const Duration(days: 365)), lastDate: now);
                  if (d != null) setState(() => _date = d);
                },
                child: InputDecorator(decoration: const InputDecoration(labelText: 'Paid on', suffixIcon: Icon(Icons.calendar_today, size: 19)), child: Text(day(_date.toIso8601String()))),
              ),
              const SizedBox(height: 16),
              const Heading('Payment proof'),
              Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _pick,
                  child: Container(
                    height: 170,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: _photo == null ? Palette.line : Palette.brand, width: 1.5)),
                    child: _photo == null
                        ? const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Icon(Icons.add_a_photo_outlined, size: 34, color: Palette.brand),
                            SizedBox(height: 8),
                            Text('Add a screenshot or photo', style: TextStyle(color: Palette.ink, fontWeight: FontWeight.w700)),
                            Text('JPG or PNG, up to 5 MB', style: TextStyle(color: Palette.muted, fontSize: 12)),
                          ])
                        : Stack(fit: StackFit.expand, children: [
                            ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(_photo!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Center(child: Icon(Icons.image, size: 40, color: Palette.muted)))),
                            const Positioned(right: 10, bottom: 10, child: Pill(('Tap to change', Palette.deep))),
                          ]),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
      bottomNavigationBar: _BottomBar(title: 'The company checks the payment first', label: _paid ? 'Try sending again' : 'Send order', busy: _busy, onPressed: _send, error: _error),
    );
  }
}

// ------------------------------------------------------------------ an order that can still change

/// What the distributor can do with an order before the company decides: pay, change, send or cancel.
class OrderActions extends StatefulWidget {
  const OrderActions({super.key, required this.store, required this.order, this.ready = true, required this.onChanged});

  final OrderStore store;
  final Json order;

  /// The full record is there. Until then the buttons stand in their place but cannot be pressed.
  final bool ready;
  final Future<void> Function() onChanged;

  @override
  State<OrderActions> createState() => _OrderActionsState();
}

class _OrderActionsState extends State<OrderActions> {
  bool _sending = false;
  bool get _busy => _sending || !widget.ready;

  Json get order => widget.order;

  Future<void> _open(Widget screen) async {
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => screen));
    if (done != true) return;
    widget.store.load();
    await widget.onChanged();
  }

  Future<void> _run(Future<void> Function() work, String done) async {
    setState(() => _sending = true);
    try {
      await work();
      widget.store.load();
      await widget.onChanged();
      if (mounted) _say(context, done);
    } on ApiException catch (e) {
      if (mounted) _say(context, e.message, error: true);
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _cancel() async {
    final reason = await showDialog<String>(context: context, builder: (_) => _CancelDialog('${order['requestNo']}'));
    if (reason != null) await _run(() => widget.store.cancelOrder('${order['id']}', reason), 'Order cancelled');
  }

  @override
  Widget build(BuildContext context) {
    final status = order['status'];
    final open = status == 'draft' || status == 'correction_required';
    if (!open && status != 'submitted' && status != 'under_review') return const SizedBox.shrink();
    // The payment is with the company already; only sending the order is left.
    final ready = open && order['payment'] is Map && (order['payment'] as Map)['status'] == 'pending';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (open)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Palette.amber.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              const Icon(Icons.info_outline, color: Palette.amber, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  ready ? 'The payment is saved. Send the order to the company.' : (status == 'draft' ? 'This order is not sent yet. Add the payment to send it.' : 'The company did not accept the payment. Send the corrected details.'),
                  style: const TextStyle(color: Palette.amber, fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
            ]),
          ),
        if (open)
          FilledButton.icon(
            onPressed: _busy
                ? null
                : ready
                    ? () => _run(() => widget.store.sendOrder(order), 'Order sent')
                    : () => _open(PayOrderScreen(store: widget.store, order: order)),
            icon: Icon(ready ? Icons.send : Icons.payments_outlined),
            label: Text(ready ? 'Send order' : (status == 'draft' ? 'Add payment and send' : 'Send payment again')),
          ),
        const SizedBox(height: 4),
        Wrap(alignment: WrapAlignment.center, children: [
          if (open) TextButton.icon(onPressed: _busy ? null : () => _open(PlaceOrderScreen(store: widget.store, order: order)), icon: const Icon(Icons.edit_outlined, size: 19), label: const Text('Change products')),
          TextButton.icon(onPressed: _busy ? null : _cancel, style: TextButton.styleFrom(foregroundColor: Palette.red), icon: const Icon(Icons.close, size: 19), label: const Text('Cancel order')),
        ]),
      ]),
    );
  }
}

class _CancelDialog extends StatefulWidget {
  const _CancelDialog(this.number);

  final String number;

  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Cancel ${widget.number}?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('A cancelled order cannot be opened again. If you already paid, ask the company about the money.'),
          const SizedBox(height: 14),
          TextField(controller: _reason, maxLength: 500, decoration: const InputDecoration(labelText: 'Reason (optional)', counterText: '')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Keep order')),
          TextButton(onPressed: () => Navigator.pop(context, _reason.text.trim()), style: TextButton.styleFrom(foregroundColor: Palette.red), child: const Text('Cancel order')),
        ],
      );
}
