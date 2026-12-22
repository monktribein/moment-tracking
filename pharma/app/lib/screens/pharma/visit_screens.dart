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
  final _loader = GlobalKey<LoaderState<Paged>>();
  DateTime _day = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is SignedIn ? auth.user : null;
    final api = PharmaApi(ref.read(apiClientProvider));
    final day = apiDay(_day);
    final canRecord = user != null && user.can('pharma_visits.record') && user.employeeId != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Visits'),
        actions: [
          TextButton.icon(
            onPressed: () async {
              final d = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime.now().subtract(const Duration(days: 90)), lastDate: DateTime.now());
              if (d != null) {
                setState(() => _day = d);
                _loader.currentState?.reload();
              }
            },
            icon: const Icon(Icons.calendar_today, size: 18),
            label: Text(day == todayIst() ? 'Today' : inDate(day)),
          ),
        ],
      ),
      floatingActionButton: canRecord
          ? FloatingActionButton.extended(
              backgroundColor: EcoColors.green,
              foregroundColor: Colors.white,
              onPressed: () async {
                await context.push('/visits/new');
                _loader.currentState?.reload();
              },
              icon: const Icon(Icons.add_location_alt),
              label: const Text('Record visit'),
            )
          : null,
      body: Loader<Paged>(
        key: _loader,
        load: () => api.visits(from: day, to: day),
        isEmpty: (p) => p.items.isEmpty,
        empty: const EmptyView(text: 'No visits on this day', hint: 'Record each call while you are at the clinic or shop.', icon: Icons.location_off_outlined),
        builder: (context, p, reload) => ListView.builder(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 90),
          itemCount: p.items.length,
          itemBuilder: (context, i) => VisitTile(visit: p.items[i]),
        ),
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
      child: Row(children: [
        CircleAvatar(backgroundColor: kind.color.withValues(alpha: 0.12), child: Icon(kind.icon, color: kind.color)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(v['partyName'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Row(children: [PartyChip(v['partyType'] as String?), const SizedBox(width: 6), Text(inTime(v['checkinAt']), style: const TextStyle(color: EcoColors.muted, fontSize: 12))]),
            if (showEmployee || v['jointEmployeeName'] != null)
              Text([if (showEmployee) v['employeeName'], if (v['jointEmployeeName'] != null) 'with ${v['jointEmployeeName']}'].join(' · '), style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
          ]),
        ),
        DistanceText(v['distanceM'] as num?),
      ]),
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
  final Set<String> _productIds = {};
  final List<({String productId, int quantity})> _samples = [];
  String? _jointId;
  DateTime? _followup;
  final _feedback = TextEditingController();
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _partners = [];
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
    _loadLists();
  }

  @override
  void dispose() {
    _feedback.dispose();
    super.dispose();
  }

  Future<void> _loadLists() async {
    final api = PharmaApi(ref.read(apiClientProvider));
    try {
      final products = _productsOn ? await api.products() : <Map<String, dynamic>>[];
      final partners = await api.jointPartners();
      if (mounted) {
        setState(() {
          _products = products;
          _partners = partners;
        });
      }
    } catch (_) {
      // The lists are optional extras; the visit can be saved without them.
    }
  }

  String _productName(String id) {
    final p = _products.firstWhere((x) => x['id'] == id, orElse: () => const {});
    return [p['name'], p['strength']].where((v) => v != null && '$v'.isNotEmpty).join(' ');
  }

  Future<void> _pickParty() async {
    final api = PharmaApi(ref.read(apiClientProvider));
    final rows = (await api.parties(_kind, limit: 100)).items;
    if (!mounted) return;
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _PartyPicker(kind: _kind, rows: rows),
    );
    if (picked != null) {
      setState(() {
        _partyId = picked['id'] as String;
        _partyName = _kind.nameOf(picked);
      });
    }
  }

  Future<void> _addSample() async {
    if (_products.isEmpty) return;
    String productId = _products.first['id'] as String;
    final qty = TextEditingController(text: '1');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => AlertDialog(
          title: const Text('Sample given'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              value: productId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Product'),
              items: [for (final p in _products) DropdownMenuItem(value: p['id'] as String, child: Text(_productName(p['id'] as String), overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setLocal(() => productId = v ?? productId),
            ),
            const SizedBox(height: 10),
            TextField(controller: qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Quantity')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    final n = int.tryParse(qty.text.trim()) ?? 0;
    qty.dispose();
    if (ok == true && n > 0 && n <= 10000) setState(() => _samples.add((productId: productId, quantity: n)));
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
          if (_productIds.isNotEmpty) 'productIds': _productIds.toList(),
          if (_samples.isNotEmpty) 'samples': [for (final s in _samples) {'productId': s.productId, 'quantity': s.quantity}],
          if (_jointId != null) 'jointEmployeeId': _jointId,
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
          SectionTitle('Products detailed',
              action: TextButton(
                onPressed: _products.isEmpty
                    ? null
                    : () async {
                        final picked = await pickMany(context, title: 'Products discussed', rows: _products, label: (r) => _productName(r['id'] as String), subtitle: (r) => (r['composition'] as String?) ?? '', selected: _productIds);
                        if (picked != null) {
                          setState(() {
                            _productIds
                              ..clear()
                              ..addAll(picked);
                          });
                        }
                      },
                child: const Text('Choose'),
              )),
          if (_productIds.isEmpty) const Text('None chosen', style: TextStyle(color: EcoColors.muted)),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final id in _productIds) InputChip(label: Text(_productName(id)), onDeleted: () => setState(() => _productIds.remove(id))),
          ]),
          if (_kind == PartyKind.doctor) ...[
            SectionTitle('Samples given', action: TextButton(onPressed: _products.isEmpty ? null : _addSample, child: const Text('Add'))),
            if (_samples.isEmpty) const Text('None', style: TextStyle(color: EcoColors.muted)),
            for (var i = 0; i < _samples.length; i++)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.medication_outlined),
                title: Text(_productName(_samples[i].productId)),
                subtitle: Text('Quantity ${_samples[i].quantity}'),
                trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _samples.removeAt(i))),
              ),
          ],
        ],
        const SizedBox(height: 12),
        DropdownButtonFormField<String?>(
          value: _jointId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Joint working with (a manager on this call)'),
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('Nobody')),
            for (final p in _partners) DropdownMenuItem<String?>(value: p['id'] as String, child: Text('${p['name']}${p['role'] != null ? ' (${'${p['role']}'.toUpperCase()})' : ''}')),
          ],
          onChanged: (v) => setState(() => _jointId = v),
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

class _PartyPicker extends StatefulWidget {
  const _PartyPicker({required this.kind, required this.rows});

  final PartyKind kind;
  final List<Map<String, dynamic>> rows;

  @override
  State<_PartyPicker> createState() => _PartyPickerState();
}

class _PartyPickerState extends State<_PartyPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final rows = widget.rows.where((r) => q.isEmpty || widget.kind.nameOf(r).toLowerCase().contains(q) || widget.kind.subtitleOf(r).toLowerCase().contains(q)).toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.8,
        child: Column(children: [
          ListTile(title: Text('Choose a ${widget.kind.label.toLowerCase()}', style: const TextStyle(fontWeight: FontWeight.w800))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search'), onChanged: (v) => setState(() => _q = v.trim())),
          ),
          Expanded(
            child: rows.isEmpty
                ? EmptyView(text: 'No ${widget.kind.plural.toLowerCase()} in your list', icon: widget.kind.icon)
                : ListView.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, i) => ListTile(
                      leading: Icon(widget.kind.icon, color: widget.kind.color),
                      title: Text(widget.kind.nameOf(rows[i])),
                      subtitle: widget.kind.subtitleOf(rows[i]).isEmpty ? null : Text(widget.kind.subtitleOf(rows[i])),
                      onTap: () => Navigator.pop(context, rows[i]),
                    ),
                  ),
          ),
        ]),
      ),
    );
  }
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
        builder: (context, v, reload) {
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
