import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../roles.dart';
import 'common.dart';

export 'common.dart' show PartyKind;

/// Doctors, chemists or stockists in the caller's list, with search and "Add".
class PartiesScreen extends ConsumerStatefulWidget {
  const PartiesScreen({super.key, required this.kind});

  final PartyKind kind;

  @override
  ConsumerState<PartiesScreen> createState() => _PartiesScreenState();
}

class _PartiesScreenState extends ConsumerState<PartiesScreen> {
  final _loader = GlobalKey<LoaderState<Paged>>();
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final auth = ref.watch(authControllerProvider);
    final user = auth is SignedIn ? auth.user : null;
    final api = PharmaApi(ref.read(apiClientProvider));
    final canAdd = user != null && user.can('${kind.permission}.manage');
    final canVisit = user != null && user.hasModule(PharmaModule.visits) && user.can('pharma_visits.record');
    return Scaffold(
      appBar: AppBar(title: Text(kind.plural)),
      floatingActionButton: canAdd
          ? FloatingActionButton.extended(
              onPressed: () async {
                await context.push('/party/${kind.path}/new');
                _loader.currentState?.reload();
              },
              icon: const Icon(Icons.add),
              label: Text('Add ${kind.label.toLowerCase()}'),
            )
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: TextField(
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Search ${kind.plural.toLowerCase()}'),
            textInputAction: TextInputAction.search,
            onSubmitted: (v) {
              setState(() => _search = v.trim());
              _loader.currentState?.reload();
            },
          ),
        ),
        Expanded(
          child: Loader<Paged>(
            key: _loader,
            load: () => api.parties(kind, search: _search, limit: 100),
            isEmpty: (p) => p.items.isEmpty,
            empty: EmptyView(text: 'No ${kind.plural.toLowerCase()} yet', hint: canAdd ? 'Add the first one with the button below.' : 'Your manager adds them from the dashboard.', icon: kind.icon),
            builder: (context, p, reload) => ListView.builder(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 90),
              itemCount: p.items.length,
              itemBuilder: (context, i) {
                final r = p.items[i];
                return EcoCard(
                  onTap: () async {
                    await context.push('/party/${kind.path}/${r['id']}');
                    reload();
                  },
                  child: Row(children: [
                    CircleAvatar(backgroundColor: kind.color.withValues(alpha: 0.12), child: Icon(kind.icon, color: kind.color)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(kind.nameOf(r), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                        if (kind.subtitleOf(r).isNotEmpty) Text(kind.subtitleOf(r), style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
                      ]),
                    ),
                    if (canVisit)
                      IconButton(
                        tooltip: 'Record visit',
                        icon: const Icon(Icons.add_location_alt_outlined, color: EcoColors.green),
                        onPressed: () => context.push(Uri(path: '/visits/new', queryParameters: {'type': kind.type, 'party': r['id'] as String, 'name': kind.nameOf(r)}).toString()),
                      ),
                  ]),
                );
              },
            ),
          ),
        ),
      ]),
    );
  }
}

/// One doctor, chemist or stockist: details, contact, recent visits and "Record visit".
class PartyDetailScreen extends ConsumerWidget {
  const PartyDetailScreen({super.key, required this.kind, required this.id});

  final PartyKind kind;
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is SignedIn ? auth.user : null;
    final api = PharmaApi(ref.read(apiClientProvider));
    final visitsOn = user != null && user.hasModule(PharmaModule.visits);
    final canVisit = visitsOn && user.can('pharma_visits.record');
    final canEdit = user != null && user.can('${kind.permission}.manage');

    Future<Map<String, dynamic>> load() async {
      final row = await api.party(kind, id);
      final visits = visitsOn
          ? (await api.visits(doctorId: kind == PartyKind.doctor ? id : null, chemistId: kind == PartyKind.chemist ? id : null, stockistId: kind == PartyKind.stockist ? id : null)).items
          : <Map<String, dynamic>>[];
      return {'row': row, 'visits': visits};
    }

    return Scaffold(
      appBar: AppBar(title: Text(kind.label)),
      body: Loader<Map<String, dynamic>>(
        load: load,
        builder: (context, d, reload) {
          final r = (d['row'] as Map).cast<String, dynamic>();
          final visits = (d['visits'] as List).cast<Map<String, dynamic>>();
          final mobile = r['mobile'] as String?;
          final address = [r['address'], r['city'], r['state'], r['pin']].where((v) => v != null && '$v'.isNotEmpty).join(', ');
          return ListView(padding: const EdgeInsets.all(14), children: [
            EcoCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  CircleAvatar(radius: 26, backgroundColor: kind.color.withValues(alpha: 0.12), child: Icon(kind.icon, color: kind.color)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(kind.nameOf(r), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                      if (kind.subtitleOf(r).isNotEmpty) Text(kind.subtitleOf(r), style: const TextStyle(color: EcoColors.muted)),
                    ]),
                  ),
                  if (canEdit)
                    IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () async {
                        await context.push('/party/${kind.path}/$id/edit');
                        reload();
                      },
                    ),
                ]),
                const Divider(height: 22),
                if (kind == PartyKind.doctor) ...[
                  InfoRow('Qualification', r['qualification'] as String?),
                  InfoRow('Class', r['category'] as String?),
                  InfoRow('Visits / month', '${r['visitsPerMonth'] ?? '—'}'),
                  InfoRow('Best time', r['preferredTime'] as String?),
                ],
                if (kind == PartyKind.chemist) ...[
                  InfoRow('Supplied by', r['stockistName'] as String?),
                  InfoRow('Drug licence', r['drugLicenceNo'] as String?),
                ],
                if (kind == PartyKind.stockist) ...[
                  InfoRow('Contact', r['contactPerson'] as String?),
                  InfoRow('GSTIN', r['gstin'] as String?),
                ],
                InfoRow('Mobile', mobile),
                InfoRow('Address', address),
                InfoRow('Assigned to', r['assignedEmployeeName'] as String?),
                InfoRow('Location', r['lat'] != null ? 'Saved' : 'Saved on the first GPS visit'),
              ]),
            ),
            Row(children: [
              if (mobile != null && mobile.isNotEmpty)
                Expanded(child: OutlinedButton.icon(onPressed: () => openPhone(mobile), icon: const Icon(Icons.call), label: const Text('Call'))),
              if (mobile != null && mobile.isNotEmpty && address.isNotEmpty) const SizedBox(width: 10),
              if (address.isNotEmpty) Expanded(child: OutlinedButton.icon(onPressed: () => openMaps(address), icon: const Icon(Icons.map_outlined), label: const Text('Directions'))),
            ]),
            if (canVisit) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: EcoColors.green, minimumSize: const Size.fromHeight(50)),
                onPressed: () async {
                  await context.push(Uri(path: '/visits/new', queryParameters: {'type': kind.type, 'party': id, 'name': kind.nameOf(r)}).toString());
                  reload();
                },
                icon: const Icon(Icons.add_location_alt),
                label: const Text('Record visit here'),
              ),
            ],
            if (visitsOn) ...[
              const SectionTitle('Recent visits'),
              if (visits.isEmpty) const EmptyView(text: 'No visits yet', icon: Icons.location_off_outlined),
              for (final v in visits.take(15))
                EcoCard(
                  onTap: () => context.push('/visits/${v['id']}'),
                  child: Row(children: [
                    const Icon(Icons.place, color: EcoColors.green),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${inDate(v['visitDate'])}  ${inTime(v['checkinAt'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text([v['employeeName'], if (v['jointEmployeeName'] != null) 'with ${v['jointEmployeeName']}'].join(' · '), style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
                      ]),
                    ),
                    DistanceText(v['distanceM'] as num?),
                  ]),
                ),
            ],
          ]);
        },
      ),
    );
  }
}

/// Add or edit a doctor, chemist or stockist.
class PartyFormScreen extends ConsumerStatefulWidget {
  const PartyFormScreen({super.key, required this.kind, this.id});

  final PartyKind kind;
  final String? id;

  @override
  ConsumerState<PartyFormScreen> createState() => _PartyFormScreenState();
}

class _PartyFormScreenState extends ConsumerState<PartyFormScreen> {
  final _form = GlobalKey<FormState>();
  final Map<String, TextEditingController> _c = {};
  String? _stockistId;
  String _stockistKind = 'stockist';
  List<Map<String, dynamic>> _stockists = [];
  bool _loading = true;
  bool _busy = false;
  Object? _error;

  /// The text fields of each kind: key, label, keyboard, required.
  List<(String, String, TextInputType, bool)> get _fields {
    const address = [
      ('pin', 'PIN code', TextInputType.number, false),
      ('address', 'Address', TextInputType.streetAddress, false),
      ('city', 'City', TextInputType.text, false),
      ('state', 'State', TextInputType.text, false),
    ];
    switch (widget.kind) {
      case PartyKind.doctor:
        return const [
          ('name', "Doctor's name", TextInputType.name, true),
          ('qualification', 'Qualification (e.g. MBBS, MD)', TextInputType.text, false),
          ('specialization', 'Specialization', TextInputType.text, false),
          ('clinicName', 'Clinic or hospital', TextInputType.text, false),
          ('mobile', 'Mobile', TextInputType.phone, false),
          ('category', 'Class (e.g. A, B, C)', TextInputType.text, false),
          ('visitsPerMonth', 'Planned visits per month', TextInputType.number, false),
          ('preferredTime', 'Best time to meet', TextInputType.text, false),
          ...address,
        ];
      case PartyKind.chemist:
        return const [
          ('firmName', 'Store name', TextInputType.text, true),
          ('contactPerson', 'Proprietor / contact', TextInputType.name, false),
          ('mobile', 'Mobile', TextInputType.phone, false),
          ('drugLicenceNo', 'Drug licence number', TextInputType.text, false),
          ...address,
        ];
      case PartyKind.stockist:
        return const [
          ('firmName', 'Firm name', TextInputType.text, true),
          ('contactPerson', 'Contact person', TextInputType.name, false),
          ('mobile', 'Mobile', TextInputType.phone, false),
          ('territory', 'Territory', TextInputType.text, false),
          ...address,
        ];
    }
  }

  @override
  void initState() {
    super.initState();
    for (final f in _fields) {
      _c[f.$1] = TextEditingController();
    }
    _load();
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final api = PharmaApi(ref.read(apiClientProvider));
    try {
      if (widget.kind == PartyKind.chemist) _stockists = (await api.parties(PartyKind.stockist, limit: 100)).items;
      if (widget.id != null) {
        final r = await api.party(widget.kind, widget.id!);
        for (final f in _fields) {
          final v = r[f.$1];
          _c[f.$1]!.text = v == null ? '' : '$v';
        }
        _stockistId = r['stockistId'] as String?;
        _stockistKind = (r['kind'] as String?) ?? 'stockist';
      } else if (widget.kind == PartyKind.doctor) {
        _c['visitsPerMonth']!.text = '1';
      }
    } catch (e) {
      _error = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final body = <String, dynamic>{};
    for (final f in _fields) {
      final v = _c[f.$1]!.text.trim();
      if (f.$1 == 'visitsPerMonth') {
        if (v.isNotEmpty) body[f.$1] = int.tryParse(v) ?? 1;
      } else if (v.isNotEmpty || widget.id != null) {
        // On an edit, "" clears the field; on a new record empty fields are left out.
        body[f.$1] = v;
      }
    }
    if (widget.kind == PartyKind.chemist && (_stockistId != null || widget.id != null)) body['stockistId'] = _stockistId ?? '';
    if (widget.kind == PartyKind.stockist) body['kind'] = _stockistKind;
    setState(() => _busy = true);
    final ok = await runSubmit(context, () => PharmaApi(ref.read(apiClientProvider)).saveParty(widget.kind, body, id: widget.id), success: widget.id == null ? '${widget.kind.label} added' : 'Saved');
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    return Scaffold(
      appBar: AppBar(title: Text(widget.id == null ? 'Add ${kind.label.toLowerCase()}' : 'Edit ${kind.label.toLowerCase()}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorView(error: _error!, onRetry: () {
                  setState(() {
                    _loading = true;
                    _error = null;
                  });
                  _load();
                })
              : Form(
                  key: _form,
                  child: ListView(padding: const EdgeInsets.all(14), children: [
                    if (kind == PartyKind.stockist)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: DropdownButtonFormField<String>(
                          value: _stockistKind,
                          decoration: const InputDecoration(labelText: 'Type'),
                          items: const [
                            DropdownMenuItem(value: 'stockist', child: Text('Stockist')),
                            DropdownMenuItem(value: 'super_stockist', child: Text('Super stockist')),
                            DropdownMenuItem(value: 'distributor', child: Text('Distributor')),
                            DropdownMenuItem(value: 'cnf', child: Text('C&F agent')),
                          ],
                          onChanged: (v) => setState(() => _stockistKind = v ?? 'stockist'),
                        ),
                      ),
                    for (final f in _fields)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: f.$1 == 'pin'
                            ? PincodeField(pin: _c['pin']!, address: _c['address']!, city: _c['city']!, state: _c['state']!, maxAddress: 500)
                            : TextFormField(
                          controller: _c[f.$1],
                          keyboardType: f.$3,
                          maxLines: f.$1 == 'address' ? 2 : 1,
                          decoration: InputDecoration(labelText: f.$4 ? '${f.$2} *' : f.$2),
                          validator: (v) {
                            final t = (v ?? '').trim();
                            if (f.$4 && t.length < 2) return 'Required';
                            if (f.$1 == 'visitsPerMonth' && t.isNotEmpty && ((int.tryParse(t) ?? -1) < 0 || (int.tryParse(t) ?? 99) > 31)) return '0 to 31';
                            return null;
                          },
                        ),
                      ),
                    if (kind == PartyKind.chemist)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: DropdownButtonFormField<String?>(
                          value: _stockists.any((s) => s['id'] == _stockistId) ? _stockistId : null,
                          decoration: const InputDecoration(labelText: 'Supplied by (stockist)'),
                          items: [
                            const DropdownMenuItem<String?>(value: null, child: Text('None')),
                            for (final s in _stockists) DropdownMenuItem<String?>(value: s['id'] as String, child: Text(s['firmName'] as String? ?? '')),
                          ],
                          onChanged: (v) => setState(() => _stockistId = v),
                        ),
                      ),
                    if (widget.id == null)
                      const Text('It is assigned to you. Its location is saved at your first GPS visit there.', style: TextStyle(color: EcoColors.muted, fontSize: 12)),
                    const SizedBox(height: 16),
                    FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: _busy ? null : _save,
                      child: Text(_busy ? 'Saving…' : 'Save'),
                    ),
                  ]),
                ),
    );
  }
}
