import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const _tabs = [('pending', 'To dispatch'), ('dispatched', 'On the way'), ('rejected', 'Rejected'), ('delivered', 'Delivered')];

const shipmentLabels = {
  'pending': 'Pending dispatch',
  'dispatched': 'Dispatched',
  'delivered': 'Delivered',
  'rejected': 'Rejected',
  'cancelled': 'Cancelled',
};

/// Shipments of approved orders, by stage. The logistics team dispatches and delivers from here.
class ShipmentsScreen extends ConsumerWidget {
  const ShipmentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: _tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Shipments'),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorColor: EcoColors.orange,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [for (final t in _tabs) Tab(text: t.$2)],
          ),
        ),
        body: TabBarView(children: [for (final t in _tabs) _ShipmentList(status: t.$1)]),
      ),
    );
  }
}

class _ShipmentList extends ConsumerWidget {
  const _ShipmentList({required this.status});

  final String status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(apiClientProvider);
    return Loader<Paged>(
      load: () => api.page('/v1/logistics/shipments', query: {'status': status, 'limit': 50}),
      isEmpty: (p) => p.items.isEmpty,
      empty: EmptyView(text: 'Nothing ${status == 'pending' ? 'waiting to be dispatched' : status}', icon: Icons.local_shipping_outlined),
      builder: (context, p, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(14), children: [
          for (final s in p.items) _ShipmentCard(s, onChanged: reload),
        ]),
      ),
    );
  }
}

bool _overdue(Map s) {
  final due = '${s['expectedDate'] ?? ''}';
  return s['status'] == 'dispatched' && due.length >= 10 && due.substring(0, 10).compareTo(todayIst()) < 0;
}

class _ShipmentCard extends StatelessWidget {
  const _ShipmentCard(this.s, {required this.onChanged});

  final Map s;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final overdue = _overdue(s);
    final items = s['itemCount'] ?? 0;
    return EcoCard(
      onTap: () async {
        await context.push('/shipments/${s['id']}');
        await onChanged();
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('${s['shipmentNo']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15))),
          StatusChip('${s['status']}', label: overdue ? 'Overdue' : shipmentLabels['${s['status']}']),
        ]),
        const SizedBox(height: 4),
        Text('${s['distributorName']}${'${s['distributorCity'] ?? ''}'.isEmpty ? '' : ' · ${s['distributorCity']}'}', style: const TextStyle(fontWeight: FontWeight.w700)),
        Text('Order ${s['requestNo']} · $items ${items == 1 ? 'product' : 'products'} · ${s['totalQuantity'] ?? 0} units', style: const TextStyle(color: EcoColors.muted, fontSize: 12.5)),
        if (s['status'] == 'dispatched')
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              [
                if ('${s['transporter'] ?? ''}'.isNotEmpty) '${s['transporter']}',
                if ('${s['trackingNo'] ?? ''}'.isNotEmpty) 'LR ${s['trackingNo']}',
                if (s['expectedDate'] != null) 'Expected ${inDate(s['expectedDate'])}',
              ].join(' · '),
              style: TextStyle(color: overdue ? EcoColors.red : EcoColors.muted, fontSize: 12.5, fontWeight: overdue ? FontWeight.w700 : FontWeight.w500),
            ),
          ),
        if ('${s['assignedName'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('With ${s['assignedName']}', style: const TextStyle(color: EcoColors.muted, fontSize: 12))),
      ]),
    );
  }
}

/// One shipment: where it goes, what is in it, and the actions its stage allows.
class ShipmentDetailScreen extends ConsumerStatefulWidget {
  const ShipmentDetailScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<ShipmentDetailScreen> createState() => _ShipmentDetailScreenState();
}

class _ShipmentDetailScreenState extends ConsumerState<ShipmentDetailScreen> {
  final _loader = GlobalKey<LoaderState<Map<String, dynamic>>>();
  bool _busy = false;

  ApiClient get _api => ref.read(apiClientProvider);
  String get _base => '/v1/logistics/shipments/${widget.id}';

  Future<void> _act(String what, Map<String, dynamic>? body, String done, {bool patch = false}) async {
    setState(() => _busy = true);
    final ok = await runSubmit(context, () async {
      if (patch) {
        await _api.patch('$_base/$what', body: body);
      } else {
        await _api.post('$_base/$what', body: body ?? <String, dynamic>{});
      }
    }, success: done);
    if (mounted) setState(() => _busy = false);
    if (ok) await _loader.currentState?.reload();
  }

  Future<void> _dispatch(Map s, {required bool edit}) async {
    final v = await _form(context, edit ? 'Edit dispatch details' : 'Dispatch', [
      _Field('transporter', 'Transporter', initial: '${s['transporter'] ?? ''}'),
      _Field('vehicleNo', 'Vehicle number', initial: '${s['vehicleNo'] ?? ''}', caps: true),
      _Field('driverName', 'Driver name', initial: '${s['driverName'] ?? ''}'),
      _Field('driverPhone', 'Driver mobile (10 digits)', initial: '${s['driverPhone'] ?? ''}', phone: true),
      _Field('trackingNo', 'LR / AWB / docket number', initial: '${s['trackingNo'] ?? ''}'),
      _Field('expectedDate', 'Expected delivery (YYYY-MM-DD)', initial: '${s['expectedDate'] ?? ''}'.split('T').first),
      _Field('note', 'Note', initial: '', lines: 2),
    ], confirm: edit ? 'Save' : 'Dispatch');
    if (v != null) await _act('dispatch', v, edit ? 'Dispatch details saved' : 'Marked as dispatched', patch: edit);
  }

  Future<void> _deliver() async {
    final v = await _form(context, 'Mark as delivered', [_Field('receivedBy', 'Received by *', required: true), _Field('note', 'Note', lines: 2)], confirm: 'Delivered');
    if (v != null) await _act('deliver', v, 'Marked as delivered');
  }

  Future<void> _reject() async {
    final v = await _form(context, 'Reject shipment', [_Field('reason', 'Reason *', required: true, lines: 2)], confirm: 'Reject');
    if (v != null) await _act('reject', v, 'Shipment rejected');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Shipment')),
      body: Loader<Map<String, dynamic>>(
        key: _loader,
        load: () async => ((await _api.get(_base)) as Map).cast<String, dynamic>(),
        builder: (context, s, reload) {
          final status = '${s['status']}';
          final items = (s['items'] as List? ?? []).cast<Map>();
          final logs = (s['logs'] as List? ?? []).cast<Map>();
          final mobile = '${s['distributorMobile'] ?? ''}';
          final overdue = _overdue(s);
          return ListView(padding: const EdgeInsets.all(14), children: [
            EcoCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${s['shipmentNo']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
                  StatusChip(status, label: overdue ? 'Overdue' : shipmentLabels[status]),
                ]),
                const SizedBox(height: 6),
                Text('Order ${s['requestNo']}', style: const TextStyle(color: EcoColors.muted)),
                const SizedBox(height: 14),
                StatusTracker(
                  current: switch (status) { 'pending' => 0, 'dispatched' => 1, 'delivered' => 3, _ => 0 },
                  warn: status == 'rejected' || status == 'cancelled',
                  steps: const [(label: 'To dispatch', icon: Icons.inventory_2), (label: 'On the way', icon: Icons.local_shipping), (label: 'Delivered', icon: Icons.verified)],
                ),
              ]),
            ),
            const SectionTitle('Deliver to'),
            EcoCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${s['distributorName']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                if ('${s['distributorContact'] ?? ''}'.isNotEmpty) Text('${s['distributorContact']}', style: const TextStyle(color: EcoColors.muted)),
                const SizedBox(height: 6),
                Text([s['distributorAddress'], s['distributorCity'], s['distributorState'], s['distributorPin']].where((x) => '${x ?? ''}'.isNotEmpty).join(', ')),
                if (mobile.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(onPressed: () => openPhone(mobile), icon: const Icon(Icons.call, size: 18), label: Text(mobile)),
                  ),
              ]),
            ),
            SectionTitle('Products (${items.length})'),
            EcoCard(
              child: Column(children: [
                for (final i in items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(children: [
                      Expanded(child: Text('${(i['productSnapshot'] as Map?)?['name'] ?? i['productName'] ?? 'Product'}', style: const TextStyle(fontWeight: FontWeight.w600))),
                      Text('× ${i['quantity']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    ]),
                  ),
              ]),
            ),
            if (status != 'pending' && ('${s['transporter'] ?? ''}${s['vehicleNo'] ?? ''}${s['trackingNo'] ?? ''}'.isNotEmpty || s['expectedDate'] != null)) ...[
              const SectionTitle('Dispatch details'),
              EcoCard(
                child: Column(children: [
                  if ('${s['transporter'] ?? ''}'.isNotEmpty) InfoRow('Transporter', '${s['transporter']}', icon: Icons.business),
                  if ('${s['vehicleNo'] ?? ''}'.isNotEmpty) InfoRow('Vehicle', '${s['vehicleNo']}', icon: Icons.local_shipping_outlined),
                  if ('${s['driverName'] ?? ''}'.isNotEmpty) InfoRow('Driver', '${s['driverName']}${'${s['driverPhone'] ?? ''}'.isEmpty ? '' : ' · ${s['driverPhone']}'}', icon: Icons.person_outline),
                  if ('${s['trackingNo'] ?? ''}'.isNotEmpty) InfoRow('LR / AWB', '${s['trackingNo']}', icon: Icons.confirmation_number_outlined),
                  if (s['expectedDate'] != null) InfoRow('Expected', inDate(s['expectedDate']), icon: Icons.event),
                ]),
              ),
            ],
            if (status == 'delivered')
              EcoCard(color: const Color(0xFFEAF8EF), child: Text('Delivered ${inDateTime(s['deliveredAt'])}${'${s['receivedBy'] ?? ''}'.isEmpty ? '' : ' · received by ${s['receivedBy']}'}', style: const TextStyle(color: EcoColors.green, fontWeight: FontWeight.w700))),
            if (status == 'rejected' && '${s['rejectReason'] ?? ''}'.isNotEmpty)
              EcoCard(color: const Color(0xFFFEEFEF), child: Text('Rejected: ${s['rejectReason']}', style: const TextStyle(color: EcoColors.red, fontWeight: FontWeight.w700))),
            const SizedBox(height: 6),
            if (status == 'pending') ...[
              ElevatedButton.icon(onPressed: _busy ? null : () => _dispatch(s, edit: false), icon: const Icon(Icons.local_shipping), label: const Text('Dispatch')),
              const SizedBox(height: 8),
            ],
            if (status == 'dispatched') ...[
              ElevatedButton.icon(onPressed: _busy ? null : _deliver, icon: const Icon(Icons.verified), label: const Text('Mark as delivered')),
              const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: _busy ? null : () => _dispatch(s, edit: true), icon: const Icon(Icons.edit), label: const Text('Edit dispatch details')),
              const SizedBox(height: 8),
            ],
            if (status == 'rejected') ...[
              ElevatedButton.icon(onPressed: _busy ? null : () => _act('redispatch', null, 'Sent back to dispatch'), icon: const Icon(Icons.replay), label: const Text('Send again')),
              const SizedBox(height: 8),
            ],
            if (status == 'pending' || status == 'dispatched')
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: EcoColors.red, side: const BorderSide(color: EcoColors.red)),
                onPressed: _busy ? null : _reject,
                icon: const Icon(Icons.block),
                label: const Text('Reject'),
              ),
            if (logs.isNotEmpty) ...[
              const SectionTitle('History'),
              EcoCard(
                child: TimelineList(items: [
                  for (final l in logs)
                    (
                      title: '${shipmentLabels['${l['toStatus']}'] ?? words(l['action'])}${'${l['actorName'] ?? ''}'.isEmpty ? '' : ' · ${l['actorName']}'}',
                      subtitle: '${inDateTime(l['at'])}${'${l['note'] ?? ''}'.isEmpty ? '' : ' · ${l['note']}'}',
                      done: true,
                      warn: l['toStatus'] == 'rejected' || l['toStatus'] == 'cancelled',
                    ),
                ]),
              ),
            ],
          ]);
        },
      ),
    );
  }
}

class _Field {
  const _Field(this.key, this.label, {this.initial = '', this.required = false, this.lines = 1, this.caps = false, this.phone = false});

  final String key;
  final String label;
  final String initial;
  final bool required;
  final int lines;
  final bool caps;
  final bool phone;
}

/// A small form in a dialog. Empty optional fields are left out of the result.
Future<Map<String, dynamic>?> _form(BuildContext context, String title, List<_Field> fields, {required String confirm}) {
  final controllers = {for (final f in fields) f.key: TextEditingController(text: f.initial)};
  final formKey = GlobalKey<FormState>();
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Form(
          key: formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final f in fields)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextFormField(
                  controller: controllers[f.key],
                  maxLines: f.lines,
                  textCapitalization: f.caps ? TextCapitalization.characters : TextCapitalization.none,
                  keyboardType: f.phone ? TextInputType.phone : TextInputType.text,
                  decoration: InputDecoration(labelText: f.label),
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (f.required && t.isEmpty) return 'Required';
                    if (f.phone && t.isNotEmpty && !RegExp(r'^[6-9]\d{9}$').hasMatch(t)) return 'Enter a 10-digit mobile number';
                    if (f.key == 'expectedDate' && t.isNotEmpty && !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(t)) return 'Use YYYY-MM-DD';
                    return null;
                  },
                ),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (!formKey.currentState!.validate()) return;
            Navigator.pop(c, {for (final e in controllers.entries) if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim()});
          },
          child: Text(confirm),
        ),
      ],
    ),
  );
}
