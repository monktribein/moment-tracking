import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';

import '../../roles.dart';

/// Doctor, chemist or stockist: the API path, labels, permissions and module of each.
enum PartyKind {
  doctor('doctors', 'doctor', 'Doctor', 'Doctors', 'name', 'doctors', PharmaModule.doctors, Icons.medical_services_rounded, EcoColors.blue),
  chemist('chemists', 'chemist', 'Chemist', 'Chemists', 'firmName', 'chemists', PharmaModule.trade, Icons.local_pharmacy_rounded, EcoColors.green),
  stockist('stockists', 'stockist', 'Stockist', 'Stockists', 'firmName', 'stockists', PharmaModule.trade, Icons.warehouse_rounded, EcoColors.violet);

  const PartyKind(this.path, this.type, this.label, this.plural, this.nameKey, this.permission, this.module, this.icon, this.color);

  /// The API collection: /v1/pharma/<path>.
  final String path;

  /// The visit's partyType.
  final String type;
  final String label;
  final String plural;
  final String nameKey;

  /// Permission prefix: <permission>.view and <permission>.manage.
  final String permission;
  final String module;
  final IconData icon;
  final Color color;

  static PartyKind fromPath(String value) => PartyKind.values.firstWhere((k) => k.path == value || k.type == value, orElse: () => PartyKind.doctor);

  String nameOf(Map<String, dynamic> row) => (row[nameKey] as String?) ?? '';

  /// The second line under the name in lists.
  String subtitleOf(Map<String, dynamic> row) {
    final place = [row['city'], row['state']].where((v) => v != null && '$v'.isNotEmpty).join(', ');
    switch (this) {
      case PartyKind.doctor:
        return [row['specialization'], row['clinicName'], place].where((v) => v != null && '$v'.isNotEmpty).join(' · ');
      case PartyKind.chemist:
        return [row['contactPerson'], row['stockistName'] != null ? 'via ${row['stockistName']}' : null, place].where((v) => v != null && '$v'.isNotEmpty).join(' · ');
      case PartyKind.stockist:
        return [words(row['kind']), row['territory'] ?? place].where((v) => v != null && '$v'.isNotEmpty).join(' · ');
    }
  }
}

/// The pharma API (backend: /api/v1/pharma/...).
class PharmaApi {
  PharmaApi(this.api);

  final ApiClient api;

  static const base = '/v1/pharma';

  Future<Paged> parties(PartyKind kind, {String? search, int page = 1, int limit = 30}) =>
      api.page('$base/${kind.path}', query: {'page': page, 'limit': limit, 'search': search, 'active': 'true', 'sort': kind.nameKey, 'order': 'asc'});

  Future<Map<String, dynamic>> party(PartyKind kind, String id) async => ((await api.get('$base/${kind.path}/$id')) as Map).cast<String, dynamic>();

  Future<Map<String, dynamic>> saveParty(PartyKind kind, Map<String, dynamic> body, {String? id}) async =>
      ((id == null ? await api.post('$base/${kind.path}', body: body) : await api.put('$base/${kind.path}/$id', body: body)) as Map).cast<String, dynamic>();

  Future<List<Map<String, dynamic>>> products() async =>
      (await api.page('$base/products', query: {'limit': 100, 'active': 'true', 'sort': 'name', 'order': 'asc'})).items;

  Future<List<Map<String, dynamic>>> jointPartners() async => ((await api.get('$base/joint-partners')) as List).map((e) => (e as Map).cast<String, dynamic>()).toList();

  Future<Paged> visits({String? from, String? to, String? doctorId, String? chemistId, String? stockistId, int page = 1}) => api.page('$base/visits', query: {
        'page': page,
        'limit': 30,
        'from': from,
        'to': to,
        'doctorId': doctorId,
        'chemistId': chemistId,
        'stockistId': stockistId,
        'sort': 'checkinAt',
        'order': 'desc',
      });

  Future<Map<String, dynamic>> visit(String id) async => ((await api.get('$base/visits/$id')) as Map).cast<String, dynamic>();

  Future<Map<String, dynamic>> recordVisit(Map<String, dynamic> body) async => ((await api.post('$base/visits', body: body)) as Map).cast<String, dynamic>();

  Future<Map<String, dynamic>> dcrDay({String? date, String? employeeId}) async =>
      ((await api.get('$base/dcr/day', query: {'date': date, 'employeeId': employeeId})) as Map).cast<String, dynamic>();

  Future<Paged> dcrs({String? status, String? employeeId, bool toReview = false, int page = 1}) =>
      api.page('$base/dcr', query: {'page': page, 'limit': 30, 'status': status, 'employeeId': employeeId, 'toReview': toReview ? 'true' : null, 'sort': 'reportDate', 'order': 'desc'});

  Future<void> submitDcr(Map<String, dynamic> body) => api.post('$base/dcr', body: body);
  Future<void> approveDcr(String id, {String? note}) => api.post('$base/dcr/$id/approve', body: {if (note != null && note.isNotEmpty) 'note': note});
  Future<void> rejectDcr(String id, String note) => api.post('$base/dcr/$id/reject', body: {'note': note});

  Future<Map<String, dynamic>> myTourPlan(String month) async => ((await api.get('$base/tour-plans/mine', query: {'month': month})) as Map).cast<String, dynamic>();
  Future<Map<String, dynamic>> saveTourPlan(String month, List<Map<String, dynamic>> days) async =>
      ((await api.put('$base/tour-plans/mine', body: {'month': month, 'days': days})) as Map).cast<String, dynamic>();
  Future<void> submitTourPlan(String id) => api.post('$base/tour-plans/$id/submit');
  Future<Paged> tourPlans({bool toReview = false}) => api.page('$base/tour-plans', query: {'limit': 30, 'toReview': toReview ? 'true' : null, 'sort': 'month', 'order': 'desc'});
  Future<Map<String, dynamic>> tourPlan(String id) async => ((await api.get('$base/tour-plans/$id')) as Map).cast<String, dynamic>();
  Future<void> approveTourPlan(String id, {String? note}) => api.post('$base/tour-plans/$id/approve', body: {if (note != null && note.isNotEmpty) 'note': note});
  Future<void> rejectTourPlan(String id, String note) => api.post('$base/tour-plans/$id/reject', body: {'note': note});

  Future<Map<String, dynamic>> dashboard() async => ((await api.get('$base/dashboard')) as Map).cast<String, dynamic>();
}

/// "Doctor", "Chemist", "Stockist" as a small coloured chip.
class PartyChip extends StatelessWidget {
  const PartyChip(this.type, {super.key});

  final String? type;

  @override
  Widget build(BuildContext context) {
    final k = PartyKind.fromPath(type ?? 'doctor');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: k.color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      child: Text(k.label, style: TextStyle(color: k.color, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }
}

/// How far the GPS fix was from the saved clinic or shop location.
class DistanceText extends StatelessWidget {
  const DistanceText(this.metres, {super.key});

  final num? metres;

  @override
  Widget build(BuildContext context) {
    if (metres == null) return const Text('no saved location', style: TextStyle(color: EcoColors.muted, fontSize: 12));
    final m = metres!;
    final color = m <= 200 ? EcoColors.green : (m <= 1000 ? EcoColors.amber : EcoColors.red);
    return Text(m < 1000 ? '${m.round()} m away' : '${(m / 1000).toStringAsFixed(1)} km away', style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700));
  }
}

/// A searchable multi-select bottom sheet; returns the chosen ids (or null when dismissed).
Future<Set<String>?> pickMany(
  BuildContext context, {
  required String title,
  required List<Map<String, dynamic>> rows,
  required String Function(Map<String, dynamic> row) label,
  String Function(Map<String, dynamic> row)? subtitle,
  required Set<String> selected,
}) {
  return showModalBottomSheet<Set<String>>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _PickManySheet(title: title, rows: rows, label: label, subtitle: subtitle, selected: selected),
  );
}

class _PickManySheet extends StatefulWidget {
  const _PickManySheet({required this.title, required this.rows, required this.label, required this.selected, this.subtitle});

  final String title;
  final List<Map<String, dynamic>> rows;
  final String Function(Map<String, dynamic> row) label;
  final String Function(Map<String, dynamic> row)? subtitle;
  final Set<String> selected;

  @override
  State<_PickManySheet> createState() => _PickManySheetState();
}

class _PickManySheetState extends State<_PickManySheet> {
  late final Set<String> _chosen = {...widget.selected};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.toLowerCase();
    final rows = widget.rows.where((r) => q.isEmpty || widget.label(r).toLowerCase().contains(q)).toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.8,
        child: Column(children: [
          ListTile(
            title: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w800)),
            trailing: FilledButton(onPressed: () => Navigator.pop(context, _chosen), child: Text('Done (${_chosen.length})')),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search'), onChanged: (v) => setState(() => _query = v.trim())),
          ),
          Expanded(
            child: rows.isEmpty
                ? const EmptyView(text: 'Nothing to choose')
                : ListView.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final r = rows[i];
                      final id = r['id'] as String;
                      final sub = widget.subtitle?.call(r) ?? '';
                      return CheckboxListTile(
                        value: _chosen.contains(id),
                        title: Text(widget.label(r)),
                        subtitle: sub.isEmpty ? null : Text(sub),
                        onChanged: (on) => setState(() => on == true ? _chosen.add(id) : _chosen.remove(id)),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}

/// Asks for a note (required unless [optional]); returns null when cancelled.
Future<String?> askNote(BuildContext context, {required String title, required String label, bool optional = false, String confirm = 'Send'}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(controller: controller, maxLines: 3, maxLength: 500, decoration: InputDecoration(labelText: label), autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final text = controller.text.trim();
            if (!optional && text.isEmpty) return;
            Navigator.pop(c, text);
          },
          child: Text(confirm),
        ),
      ],
    ),
  );
}
