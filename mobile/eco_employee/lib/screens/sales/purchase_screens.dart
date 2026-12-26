import 'dart:convert';
import 'dart:io';

import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const paymentMethods = {
  'upi': 'UPI',
  'neft': 'NEFT',
  'rtgs': 'RTGS',
  'imps': 'IMPS',
  'bank_transfer': 'Bank transfer',
  'cheque': 'Cheque',
  'cash': 'Cash deposit',
};

/// My purchase requests.
class RequestsScreen extends ConsumerWidget {
  const RequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('My orders')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        backgroundColor: EcoColors.orange,
        foregroundColor: Colors.white,
        onPressed: () => context.push('/requests/new'),
        icon: const Icon(Icons.add_shopping_cart),
        label: const Text('New order'),
      ),
      body: PagedList(
        load: (page) => ref.read(apiClientProvider).page('/v1/purchase-requests', query: {'page': page, 'limit': 50}),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
        empty: const EmptyView(text: 'No purchase requests yet', hint: 'Tap "New order" to order for one of your distributors.', icon: Icons.shopping_cart_outlined),
        row: (context, r, _) => _OrderCard(r),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard(this.r);

  final Map<String, dynamic> r;

  @override
  Widget build(BuildContext context) {
    return EcoCard(
      onTap: () => context.push('/requests/${r['id']}'),
      child: CardRow(
        lines: [
          Text('${r['requestNo']}', style: const TextStyle(fontWeight: FontWeight.w800)),
          Text('${r['distributorName']}', style: const TextStyle(fontWeight: FontWeight.w600)),
          Text('${inDateTime(r['createdAt'])} · ${r['totalQuantity'] ?? 0} units', style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
        ],
        end: [
          StatusChip('${r['status']}'),
          Text('Payment: ${words(r['paymentStatus'])}', style: const TextStyle(fontSize: 11, color: EcoColors.muted)),
        ],
      ),
    );
  }
}

class _Line {
  _Line(this.product, this.qty);
  final Map<String, dynamic> product;
  int qty;
}

/// New purchase request (or a correction): distributor → products → payment & proof → submit.
/// Each step that already reached the server is repeated on retry only when it was changed since, and the
/// same Idempotency-Key is sent, so a retry after "no internet" never creates a second request.
class NewRequestScreen extends ConsumerStatefulWidget {
  const NewRequestScreen({super.key, this.distributor, this.correctId});

  /// Whom the order is for, when the page before knows it: at least `id` and `firmName`.
  final Map<String, dynamic>? distributor;
  final String? correctId;

  @override
  ConsumerState<NewRequestScreen> createState() => _NewRequestScreenState();
}

class _NewRequestScreenState extends ConsumerState<NewRequestScreen> {
  final _key = SubmitKey();
  late int _step = widget.distributor == null && !_correcting ? 0 : 1;
  late Map<String, dynamic>? _distributor = widget.distributor;
  final List<_Line> _lines = [];
  final _amount = TextEditingController();
  final _utr = TextEditingController();
  final _remarks = TextEditingController();
  String _method = 'upi';
  DateTime _paidOn = DateTime.now();
  File? _proof;
  String? _createdId;

  /// The products and remarks, and the payment, as the server has them.
  String? _sentOrder;
  String? _sentPayment;
  bool _busy = false;
  late bool _loading = _correcting;
  Object? _loadError;
  String? _rejection;

  ApiClient get _api => ref.read(apiClientProvider);
  bool get _correcting => widget.correctId != null;

  @override
  void initState() {
    super.initState();
    if (_correcting) _loadOrder();
  }

  @override
  void dispose() {
    for (final c in [_amount, _utr, _remarks]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The order that was sent back for a correction.
  Future<void> _loadOrder() async {
    try {
      final r = ((await _api.get('/v1/purchase-requests/${widget.correctId}')) as Map).cast<String, dynamic>();
      if (!mounted) return;
      _createdId = r['id'] as String;
      _distributor = {'id': r['distributorId'], 'firmName': r['distributorName']};
      _rejection = (r['payment'] as Map?)?['rejectionReason'] as String?;
      _remarks.text = (r['remarks'] ?? '').toString();
      for (final i in (r['items'] as List)) {
        final p = i['productSnapshot'] as Map? ?? const {};
        _lines.add(_Line({'id': i['productId'], 'name': p['name'] ?? 'Product', 'model': p['model'], 'sku': p['sku']}, (i['quantity'] as num).toInt()));
      }
    } catch (e) {
      _loadError = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  int get _units => _lines.fold(0, (s, l) => s + l.qty);

  Future<void> _pickDistributor() async {
    final d = await pickDeskRecord(
      context,
      DeskPick('/v1/distributors', query: const {'active': 'true', 'sort': 'firmName', 'order': 'asc'}, label: (x) => '${x['firmName']}', subtitle: (x) => '${x['city'] ?? ''}'),
      'Distributor',
    );
    if (d == null || !mounted || d['id'] == _distributor?['id']) return;
    setState(() {
      _distributor = d;
      // What was sent before was for someone else: this is another order.
      _key.reset();
      _createdId = _sentOrder = _sentPayment = null;
    });
  }

  Future<void> _addProduct() async {
    final p = await pickDeskRecord(
      context,
      DeskPick('/v1/products', query: const {'active': 'true', 'sort': 'name', 'order': 'asc'}, label: (x) => '${x['name']}', subtitle: (x) => [x['model'], x['sku']].whereType<Object>().join(' · ')),
      'Product',
      except: {for (final l in _lines) l.product['id']},
    );
    if (p != null && mounted) setState(() => _lines.add(_Line(p, 1)));
  }

  String? _paymentProblem() {
    final amount = double.tryParse(_amount.text.trim());
    if (amount == null ||
        amount <= 0 ||
        !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(_amount.text.trim())) {
      return 'Enter the amount paid';
    }
    if (_utr.text.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').length < 6) {
      return 'Enter the transaction ID / UTR (6+ letters or digits)';
    }
    if (_proof == null) {
      return 'Attach the payment proof photo';
    }
    return null;
  }

  Future<void> _submit() async {
    final problem = _paymentProblem();
    if (problem != null) {
      showSnack(context, problem, error: true);
      return;
    }
    setState(() => _busy = true);
    final remarks = _remarks.text.trim();
    final order = {
      'items': [for (final l in _lines) {'productId': l.product['id'], 'quantity': l.qty}],
      'remarks': remarks,
    };
    final payment = {'amount': _amount.text.trim(), 'method': _method, 'paymentDate': apiDay(_paidOn), 'utr': _utr.text.trim()};
    final orderNow = jsonEncode(order), paymentNow = '$payment ${_proof!.path}';
    String? doneId;
    await runSubmit(context, () async {
      if (_createdId == null) {
        final r = (await _api.post(
          '/v1/purchase-requests',
          headers: {'Idempotency-Key': _key.value},
          body: {'distributorId': _distributor!['id'], 'items': order['items'], 'source': 'android', if (remarks.isNotEmpty) 'remarks': remarks},
        )) as Map;
        _createdId = (r['request'] as Map)['id'] as String;
        // An earlier try did reach the server, perhaps with other products.
        if (r['replayed'] != true) _sentOrder = orderNow;
      }
      if (_sentOrder != orderNow) {
        await _api.patch('/v1/purchase-requests/$_createdId/draft', body: order);
        _sentOrder = orderNow;
      }
      if (_sentPayment != paymentNow) {
        await _api.upload('/v1/purchase-requests/$_createdId/payment-proof', _proof!, fields: payment);
        _sentPayment = paymentNow;
      }
      try {
        // Submit is a no-op when repeated; resubmit is not, so its retry is recognised here.
        await _api.post(
          '/v1/purchase-requests/$_createdId/${_correcting ? 'resubmit' : 'submit'}',
          headers: {'Idempotency-Key': _key.value},
        );
      } on ApiException catch (e) {
        final alreadyResubmitted =
            _correcting &&
            e.status == 409 &&
            e.message.contains('is under review and cannot be resubmitted');
        if (!alreadyResubmitted) rethrow;
      }
      doneId = _createdId;
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (doneId != null) context.pushReplacement('/requests/$doneId/done');
  }

  bool get _canGoBackStep {
    if (_step == 2) return true;
    if (_step == 1 && !_correcting && widget.distributor == null) return true;
    return false;
  }

  void _onBack() {
    if (_busy) return;
    if (_step == 2) {
      setState(() => _step = 1);
    } else if (_step == 1 && !_correcting && widget.distributor == null) {
      setState(() => _step = 0);
    } else {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _loadError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Correct request')),
        body:
            _loading
                ? const FormSkeleton()
                : InTheMiddle(
                  ErrorView(
                    error: _loadError!,
                    onRetry: () {
                      setState(() {
                        _loading = true;
                        _loadError = null;
                      });
                      _loadOrder();
                    },
                  ),
                ),
      );
    }
    return PopScope(
      canPop: !_canGoBackStep,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _onBack();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_correcting ? 'Correct request' : 'Order request'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: _onBack,
          ),
        ),
        body: Stepper(
          currentStep: _step,
          onStepTapped:
              (s) => setState(() => _step = s.clamp(_correcting ? 1 : 0, 2)),
          controlsBuilder: (context, details) => const SizedBox.shrink(),
          steps: [
            Step(
              title: const Text('Distributor'),
              subtitle: Text(
                _distributor == null
                    ? 'Choose'
                    : '${_distributor!['firmName']}',
              ),
              isActive: _step >= 0,
              state:
                  _distributor != null ? StepState.complete : StepState.indexed,
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: _correcting ? null : _pickDistributor,
                    icon: const Icon(Icons.storefront),
                    label: Text(
                      _distributor == null
                          ? 'Choose distributor'
                          : '${_distributor!['firmName']}',
                    ),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    onPressed:
                        _distributor == null
                            ? null
                            : () => setState(() => _step = 1),
                    child: const Text('Next'),
                  ),
                ],
              ),
            ),
            Step(
              title: const Text('Products'),
              subtitle: Text('${_lines.length} products · $_units units'),
              isActive: _step >= 1,
              state: _lines.isNotEmpty ? StepState.complete : StepState.indexed,
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final l in _lines)
                    EcoCard(
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${l.product['name']}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  [l.product['model'], l.product['sku']]
                                      .whereType<Object>()
                                      .join(' · '),
                                  style: const TextStyle(
                                    color: EcoColors.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed:
                                () => setState(() {
                                  if (l.qty > 1) {
                                    l.qty--;
                                  } else {
                                    _lines.remove(l);
                                  }
                                }),
                            icon: Icon(
                              l.qty > 1
                                  ? Icons.remove_circle_outline
                                  : Icons.delete_outline,
                            ),
                          ),
                          Text(
                            '${l.qty}',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          IconButton(
                            onPressed: () => setState(() => l.qty++),
                            icon: const Icon(
                              Icons.add_circle,
                              color: EcoColors.blue,
                            ),
                          ),
                        ],
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: _addProduct,
                    icon: const Icon(Icons.add),
                    label: const Text('Add product'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _remarks,
                    maxLength: 1000,
                    decoration: const InputDecoration(
                      labelText: 'Remarks (optional)',
                    ),
                  ),
                  ElevatedButton(
                    onPressed:
                        _lines.isEmpty ? null : () => setState(() => _step = 2),
                    child: const Text('Next'),
                  ),
                ],
              ),
            ),
            Step(
              title: const Text('Payment & proof'),
              isActive: _step >= 2,
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_rejection != null)
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: EcoColors.red.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Previous payment rejected: $_rejection',
                        style: const TextStyle(color: EcoColors.red),
                      ),
                    ),
                  TextField(
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Amount paid (₹)',
                      prefixText: '₹ ',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _method,
                    decoration: const InputDecoration(labelText: 'Method'),
                    items: [
                      for (final e in paymentMethods.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => setState(() => _method = v ?? _method),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.calendar_today,
                      color: EcoColors.blue,
                    ),
                    title: const Text('Payment date'),
                    subtitle: Text(inDate(apiDay(_paidOn))),
                    onTap: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _paidOn,
                        firstDate: DateTime.now().subtract(
                          const Duration(days: 60),
                        ),
                        lastDate: DateTime.now(),
                      );
                      if (d != null) setState(() => _paidOn = d);
                    },
                  ),
                  TextField(
                    controller: _utr,
                    maxLength: 60,
                    decoration: const InputDecoration(
                      labelText: 'Transaction ID / UTR',
                    ),
                  ),
                  const Text(
                    'Payment proof (JPG/PNG, up to 5 MB, kept private)',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  PhotoStrip(
                    files: _proof == null ? [] : [_proof!],
                    max: 1,
                    label: 'Proof',
                    onChanged:
                        (f) => setState(
                          () => _proof = f.isEmpty ? null : f.first,
                        ),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton(
                    onPressed: _busy ? null : _submit,
                    child: Text(
                      _busy
                          ? 'Sending…'
                          : (_correcting
                              ? 'Resubmit request'
                              : 'Submit request'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Confirmation with the request ID.
class RequestDoneScreen extends ConsumerWidget {
  const RequestDoneScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(apiClientProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Request submitted'), automaticallyImplyLeading: false),
      // The request is sent, also when its number cannot be loaded now.
      body: Loader<Map>(
        load: () async => (await api.get('/v1/purchase-requests/$id').catchError((_) => const {})) as Map,
        skeleton: _body(context, null),
        builder: (context, r, _) => _body(context, r),
      ),
    );
  }

  /// [r] is null while it is loading.
  Widget _body(BuildContext context, Map? r) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      const Icon(Icons.check_circle, color: EcoColors.green, size: 80),
      const SizedBox(height: 12),
      const Text('Purchase request submitted', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Text('${r?['requestNo'] ?? ''}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: EcoColors.blue)),
      const SizedBox(height: 8),
      const Text('The payment is verified with the bank before the order is approved.', textAlign: TextAlign.center, style: TextStyle(color: EcoColors.muted)),
      const SizedBox(height: 24),
      ElevatedButton(onPressed: () => context.pushReplacement('/requests/$id'), child: const Text('View request')),
      const SizedBox(height: 8),
      OutlinedButton(onPressed: () => context.go('/'), child: const Text('Back to home')),
    ],
  );
}

/// Request detail with payment and status timeline; correction when the payment was rejected.
class RequestDetailScreen extends ConsumerWidget {
  const RequestDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(apiClientProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Request detail')),
      body: Loader<List<dynamic>>(
        skeleton: ecoPage,
        load: () => Future.wait([api.get('/v1/purchase-requests/$id'), api.get('/v1/purchase-requests/$id/history')]),
        builder: (context, d, reload) {
          final r = (d[0] as Map).cast<String, dynamic>();
          final log = ((d[1] as Map)['statusLog'] as List? ?? []).cast<Map>();
          final p = r['payment'] as Map?;
          final status = '${r['status']}';
          return ListView(
            padding: const EdgeInsets.all(14),
            children: [
              EcoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${r['requestNo']}',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        StatusChip(status),
                      ],
                    ),
                    Text(
                      '${r['distributorName']}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      '${inDateTime(r['createdAt'])}${r['version'] == null ? '' : ' · version ${r['version']}'}',
                      style: const TextStyle(
                        color: EcoColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (status == 'correction_required') ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: EcoColors.red.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Correction required${p?['rejectionReason'] != null ? ': ${p!['rejectionReason']}' : ''}',
                    style: const TextStyle(
                      color: EcoColors.red,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  onPressed: () => context.push('/requests/$id/correct'),
                  icon: const Icon(Icons.edit),
                  label: const Text('Correct & resubmit'),
                ),
              ],
              const SectionTitle('Track order'),
              EcoCard(
                child: TimelineList(
                  items: [
                    for (final l in log)
                      (
                        title: words(l['toStatus']),
                        subtitle:
                            '${inDateTime(l['at'])}${l['reason'] != null ? ' · ${l['reason']}' : ''}',
                        done: true,
                        warn: [
                          'rejected',
                          'correction_required',
                          'cancelled',
                        ].contains(l['toStatus']),
                      ),
                    if (![
                      'processed',
                      'rejected',
                      'cancelled',
                    ].contains(status))
                      (
                        title: status == 'approved' ? 'Processed' : 'Approved',
                        subtitle: 'Waiting',
                        done: false,
                        warn: false,
                      ),
                  ],
                ),
              ),
              const SectionTitle('Items'),
              for (final i in (r['items'] as List? ?? []))
                EcoCard(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                  title: Text('${(i['productSnapshot'] as Map?)?['name']}'),
                  subtitle: Text(
                    [
                      (i['productSnapshot'] as Map?)?['model'],
                      (i['productSnapshot'] as Map?)?['sku'],
                    ].whereType<Object>().join(' · '),
                  ),
                  trailing: Text(
                    '× ${i['quantity']}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  ),
                ),
              const SectionTitle('Payment'),
              EcoCard(
                child:
                    p == null
                        ? const Text('No payment submitted yet.')
                        : Column(
                          children: [
                            InfoRow('Amount', inr(p['amount'])),
                            InfoRow(
                              'Method',
                              paymentMethods[p['method']] ?? words(p['method']),
                            ),
                            InfoRow('Paid on', inDate(p['paymentDate'])),
                            InfoRow('UTR', '${p['utrRaw']}'),
                            Row(
                              children: [
                                const SizedBox(
                                  width: 120,
                                  child: Text(
                                    'Status',
                                    style: TextStyle(color: EcoColors.muted),
                                  ),
                                ),
                                StatusChip('${p['status']}'),
                              ],
                            ),
                          ],
                        ),
              ),
            ],
          );
        },
      ),
    );
  }
}
