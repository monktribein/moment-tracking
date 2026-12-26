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

  /// For choosing one or several of the caller's own doctors, chemists or stockists.
  static DeskPick pick(PartyKind kind) => DeskPick('$base/${kind.path}', query: {'active': 'true', 'sort': kind.nameKey, 'order': 'asc'}, label: kind.nameOf, subtitle: kind.subtitleOf);

  static final products = DeskPick(
    '$base/products',
    query: const {'active': 'true', 'sort': 'name', 'order': 'asc'},
    label: (p) => [p['name'], p['strength']].where((v) => v != null && '$v'.isNotEmpty).join(' '),
    subtitle: (p) => '${p['composition'] ?? ''}',
  );

  /// Who can come along on a call: the managers above the caller, and their team.
  static final partners = DeskPick('$base/joint-partners', paged: false, label: (p) => '${p['name']}', subtitle: (p) => '${p['role'] ?? ''}'.toUpperCase());

  Future<Paged> visits({String? from, String? to, String? doctorId, String? chemistId, String? stockistId, int page = 1, int limit = 30}) => api.page('$base/visits', query: {
        'page': page,
        'limit': limit,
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
  Future<Map<String, dynamic>> submitTourPlan(String id) async => ((await api.post('$base/tour-plans/$id/submit')) as Map).cast<String, dynamic>();
  Future<Paged> tourPlans({bool toReview = false, int page = 1}) => api.page('$base/tour-plans', query: {'page': page, 'limit': 30, 'toReview': toReview ? 'true' : null, 'sort': 'month', 'order': 'desc'});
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

/// The day a list shows, in the bar at the top. Null is today: whatever day that is when the list is loaded, for a
/// page can stay open overnight.
class DayButton extends StatelessWidget {
  const DayButton({super.key, required this.day, required this.daysBack, required this.onChanged});

  final DateTime? day;

  /// How far back a day can be chosen.
  final int daysBack;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) => TextButton.icon(
        style: TextButton.styleFrom(foregroundColor: Colors.white),
        onPressed: () async {
          final today = DateTime.parse(todayIst()), first = today.subtract(Duration(days: daysBack));
          final d = await showDatePicker(context: context, initialDate: day == null || day!.isBefore(first) ? today : day, firstDate: first, lastDate: today);
          if (d != null) onChanged(d == today ? null : d);
        },
        icon: const Icon(Icons.calendar_today, size: 18),
        label: Text(day == null ? 'Today' : inDate(apiDay(day!))),
      );
}

/// "Return", with a note, and "Approve", under a report or plan that waits for the manager. Closes the page with
/// true once it is decided.
class ReviewButtons extends StatefulWidget {
  const ReviewButtons({super.key, required this.what, required this.approve, required this.reject});

  /// "report" or "plan".
  final String what;
  final Future<void> Function() approve;
  final Future<void> Function(String note) reject;

  @override
  State<ReviewButtons> createState() => _ReviewButtonsState();
}

class _ReviewButtonsState extends State<ReviewButtons> {
  bool _busy = false;

  Future<void> _decide(Future<void> Function() work, String done) async {
    setState(() => _busy = true);
    final ok = await runSubmit(context, work, success: '${words(widget.what)} $done');
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final note = await askNote(context, title: 'Return this ${widget.what}', label: 'What needs changing', confirm: 'Return');
                      if (note != null && mounted) await _decide(() => widget.reject(note), 'returned');
                    },
              child: const Text('Return'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: FilledButton(onPressed: _busy ? null : () => _decide(widget.approve, 'approved'), child: const Text('Approve'))),
        ]),
      );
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
