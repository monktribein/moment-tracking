import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../roles.dart';
import '../../util/location.dart';
import 'common.dart';

/// The caller's visits for a day (default today), newest first, with "Record visit".
class VisitsScreen extends ConsumerStatefulWidget {
  const VisitsScreen({super.key});

  @override
  ConsumerState<VisitsScreen> createState() => _VisitsScreenState();
}

class _VisitsScreenState extends ConsumerState<VisitsScreen> {
  DateTime? _day;

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is SignedIn ? auth.user : null;
    final canRecord = user != null && user.can('pharma_visits.record') && user.employeeId != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Visits'), actions: [DayButton(day: _day, daysBack: 90, onChanged: (d) => setState(() => _day = d))]),
      floatingActionButton: canRecord
          ? FloatingActionButton.extended(
              heroTag: null,
              backgroundColor: EcoColors.green,
              foregroundColor: Colors.white,
              onPressed: () => context.push('/visits/new'),
              icon: const Icon(Icons.add_location_alt),
              label: const Text('Record visit'),
            )
          : null,
      body: PagedList(
        subject: _day,
        load: (page) {
          final day = _day == null ? todayIst() : apiDay(_day!);
          return PharmaApi(ref.read(apiClientProvider)).visits(from: day, to: day, page: page);
        },
        row: (_, v, __) => VisitTile(visit: v),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
        empty: const EmptyView(text: 'No visits on this day', hint: 'Record each call while you are at the clinic or shop.', icon: Icons.location_off_outlined),
      ),
    );
  }
}

/// One visit in a list.
class VisitTile extends StatelessWidget {
  const VisitTile({super.key, required this.visit, this.showEmployee = true});

  final Map<String, dynamic> visit;
  final bool showEmployee;

  @override
  Widget build(BuildContext context) {
    final v = visit;
    final kind = PartyKind.fromPath(v['partyType'] as String? ?? 'doctor');
    return EcoCard(
      onTap: () => context.push('/visits/${v['id']}'),
      child: CardRow(
        leading: CircleAvatar(backgroundColor: kind.color.withValues(alpha: 0.12), child: Icon(kind.icon, color: kind.color)),
        lines: [
          Text(v['partyName'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Row(children: [PartyChip(v['partyType'] as String?), const SizedBox(width: 6), Text(inTime(v['checkinAt']), style: const TextStyle(color: EcoColors.muted, fontSize: 12))]),
          if (showEmployee || v['jointEmployeeName'] != null)
            Text([if (showEmployee) v['employeeName'], if (v['jointEmployeeName'] != null) 'with ${v['jointEmployeeName']}'].join(' · '), style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
        ],
        end: [DistanceText(v['distanceM'] as num?)],
      ),
    );
  }
}

/// Records a call on the spot: the party, products detailed, samples, joint working and feedback.
/// The GPS position is taken when saving.
class RecordVisitScreen extends ConsumerStatefulWidget {
  const RecordVisitScreen({super.key, this.partyType, this.partyId, this.partyName});

  final String? partyType;
  final String? partyId;
  final String? partyName;

  @override
  ConsumerState<RecordVisitScreen> createState() => _RecordVisitScreenState();
}

class _RecordVisitScreenState extends ConsumerState<RecordVisitScreen> {
  late PartyKind _kind;
  String? _partyId;
  String? _partyName;

  /// The products talked about: their names by id.
  Map<String, String> _products = {};
  final _samples = <({String productId, String name, int quantity})>[];
  ({String id, String name})? _joint;
  DateTime? _followup;
  final _feedback = TextEditingController();
  bool _busy = false;
  String _status = '';

  /// Kept across retries so a save that reached the server once is not recorded twice.
  final String _clientRef = const Uuid().v4();

  EcoUser? get _user {
    final auth = ref.read(authControllerProvider);
    return auth is SignedIn ? auth.user : null;
  }

  List<PartyKind> get _kinds => PartyKind.values.where((k) => _user?.hasModule(k.module) ?? false).toList();

  bool get _productsOn => _user?.hasModule(PharmaModule.products) ?? false;

  @override
  void initState() {
    super.initState();
    _kind = widget.partyType != null ? PartyKind.fromPath(widget.partyType!) : (_kinds.isNotEmpty ? _kinds.first : PartyKind.doctor);
    _partyId = widget.partyId;
    _partyName = widget.partyName;
  }

  @override
  void dispose() {
    _feedback.dispose();
    super.dispose();
  }

  Future<void> _pickParty() async {
    final party = await pickDeskRecord(context, PharmaApi.pick(_kind), _kind.label);
    if (party == null || !mounted) return;
    setState(() {
      _partyId = party['id'] as String;
      _partyName = _kind.nameOf(party);
    });
  }

  Future<void> _pickProducts() async {
    final picked = await pickDeskRecords(context, PharmaApi.products, 'Products', chosen: _products);
    if (picked != null && mounted) setState(() => _products = picked);
  }

  Future<void> _addSample() async {
    final product = await pickDeskRecord(context, PharmaApi.products, 'Product');
    if (product == null || !mounted) return;
    final name = PharmaApi.products.label(product);
    final quantity = await _askQuantity(context, name);
    if (quantity != null && mounted) setState(() => _samples.add((productId: product['id'] as String, name: name, quantity: quantity)));
  }

  Future<void> _pickPartner() async {
    final partner = await pickDeskRecord(context, PharmaApi.partners, 'Who came along');
    if (partner != null && mounted) setState(() => _joint = (id: partner['id'] as String, name: '${partner['name']}'));
  }

  Future<void> _save() async {
    if (_partyId == null) {
      showSnack(context, 'Choose the ${_kind.label.toLowerCase()} you visited.', error: true);
      return;
    }
    setState(() {
      _busy = true;
      _status = 'Getting your location…';
    });
    try {
      final fix = await currentFix(context);
      if (!mounted) return;
      setState(() => _status = 'Saving…');
      final api = PharmaApi(ref.read(apiClientProvider));
      final ok = await runSubmit(
        context,
        () => api.recordVisit({
          'partyType': _kind.type,
          'partyId': _partyId,
          'lat': fix.latitude,
          'lng': fix.longitude,
          'accuracy': fix.accuracy,
          'timestamp': DateTime.now().toUtc().toIso8601String(),
          if (_products.isNotEmpty) 'productIds': _products.keys.toList(),
          if (_samples.isNotEmpty) 'samples': [for (final s in _samples) {'productId': s.productId, 'quantity': s.quantity}],
          if (_joint != null) 'jointEmployeeId': _joint!.id,
          if (_feedback.text.trim().isNotEmpty) 'feedback': _feedback.text.trim(),
          if (_followup != null) 'nextFollowupDate': apiDay(_followup!),
          'clientRef': _clientRef,
        }),
        success: 'Visit recorded',
      );
      if (ok && mounted) context.pop(true);
    } catch (e) {
      if (mounted) showSnack(context, e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final preset = widget.partyId != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Record visit')),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        if (!preset && _kinds.length > 1)
          Wrap(spacing: 8, children: [
            for (final k in _kinds)
              ChoiceChip(
                label: Text(k.label),
                selected: _kind == k,
                onSelected: (_) => setState(() {
                  _kind = k;
                  _partyId = null;
                  _partyName = null;
                  if (k != PartyKind.doctor) _samples.clear();
                }),
              ),
          ]),
        const SizedBox(height: 8),
        EcoCard(
          onTap: preset ? null : _pickParty,
          child: Row(children: [
            CircleAvatar(backgroundColor: _kind.color.withValues(alpha: 0.12), child: Icon(_kind.icon, color: _kind.color)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_kind.label, style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
                Text(_partyName ?? 'Tap to choose', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: _partyName == null ? EcoColors.blue : EcoColors.text)),
              ]),
            ),
            if (!preset) const Icon(Icons.chevron_right),
          ]),
        ),
        if (_productsOn) ...[
          SectionTitle('Products detailed', action: TextButton(onPressed: _pickProducts, child: const Text('Choose'))),
          if (_products.isEmpty) const Text('None chosen', style: TextStyle(color: EcoColors.muted)),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final p in _products.entries) InputChip(label: Text(p.value), onDeleted: () => setState(() => _products.remove(p.key))),
          ]),
          if (_kind == PartyKind.doctor) ...[
            SectionTitle('Samples given', action: TextButton(onPressed: _addSample, child: const Text('Add'))),
            if (_samples.isEmpty) const Text('None', style: TextStyle(color: EcoColors.muted)),
            for (var i = 0; i < _samples.length; i++)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.medication_outlined),
                title: Text(_samples[i].name),
                subtitle: Text('Quantity ${_samples[i].quantity}'),
                trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _samples.removeAt(i))),
              ),
          ],
        ],
        const SizedBox(height: 12),
        TapField(
          decoration: const InputDecoration(labelText: 'Joint working with'),
          text: _joint?.name,
          onTap: _pickPartner,
          onClear: () => setState(() => _joint = null),
        ),
        const SizedBox(height: 12),
        TextField(controller: _feedback, maxLines: 3, maxLength: 2000, decoration: const InputDecoration(labelText: 'Feedback', hintText: 'What was discussed. No patient details.')),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_outlined),
          title: Text(_followup == null ? 'Next follow-up (optional)' : 'Follow-up on ${inDate(apiDay(_followup!))}'),
          trailing: _followup == null ? null : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _followup = null)),
          onTap: () async {
            final d = await showDatePicker(context: context, initialDate: DateTime.now().add(const Duration(days: 7)), firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 180)));
            if (d != null) setState(() => _followup = d);
          },
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: EcoColors.green, minimumSize: const Size.fromHeight(52)),
          onPressed: _busy ? null : _save,
          icon: const Icon(Icons.my_location),
          label: Text(_busy ? _status : 'Save visit here (GPS)'),
        ),
        const SizedBox(height: 6),
        const Text('Your location is taken once, when you save. Record the visit while you are at the clinic or shop.', textAlign: TextAlign.center, style: TextStyle(color: EcoColors.muted, fontSize: 12)),
      ]),
    );
  }
}

/// How many samples of [product] were given; null when cancelled.
Future<int?> _askQuantity(BuildContext context, String product) {
  final quantity = TextEditingController(text: '1');
  String? error;
  return showDialog<int>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => AlertDialog(
        title: const Text('Sample given'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(product, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          TextField(controller: quantity, autofocus: true, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Quantity', errorText: error)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final n = int.tryParse(quantity.text.trim()) ?? 0;
              if (n < 1 || n > 10000) return setLocal(() => error = 'From 1 to 10,000');
              Navigator.pop(c, n);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    ),
  );
}

/// A recorded visit: where, when, products, samples, joint working and feedback.
class VisitDetailScreen extends ConsumerWidget {
  const VisitDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = PharmaApi(ref.read(apiClientProvider));
    return Scaffold(
      appBar: AppBar(title: const Text('Visit')),
      body: Loader<Map<String, dynamic>>(
        load: () => api.visit(id),
        skeleton: ecoPage,
        builder: (context, v, _) {
          final products = ((v['products'] as List?) ?? []).map((e) => (e as Map)['name']).join(', ');
          final samples = ((v['samples'] as List?) ?? []).map((e) => '${(e as Map)['productName']} × ${e['quantity']}').join(', ');
          return ListView(padding: const EdgeInsets.all(14), children: [
            EcoCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(v['partyName'] as String? ?? '', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
                  PartyChip(v['partyType'] as String?),
                ]),
                const Divider(height: 22),
                InfoRow('When', '${inDate(v['visitDate'])}  ${inTime(v['checkinAt'])}', icon: Icons.schedule),
                InfoRow('Employee', v['employeeName'] as String?, icon: Icons.person_outline),
                InfoRow('Joint working', v['jointEmployeeName'] as String?, icon: Icons.group_outlined),
                InfoRow('GPS', '${(v['lat'] as num).toStringAsFixed(5)}, ${(v['lng'] as num).toStringAsFixed(5)}${v['accuracy'] != null ? '  ±${(v['accuracy'] as num).round()} m' : ''}', icon: Icons.my_location),
                Padding(padding: const EdgeInsets.only(left: 26, bottom: 6), child: DistanceText(v['distanceM'] as num?)),
                InfoRow('Products', products, icon: Icons.medication_outlined),
                InfoRow('Samples', samples, icon: Icons.card_giftcard_outlined),
                InfoRow('Follow-up', v['nextFollowupDate'] != null ? inDate(v['nextFollowupDate']) : null, icon: Icons.event_outlined),
                InfoRow('Feedback', v['feedback'] as String?, icon: Icons.notes),
              ]),
            ),
          ]);
        },
      ),
    );
  }
}
