import '../models/lead.dart';
import '../models/route_day.dart';
import '../models/team.dart';
import 'api_service.dart';

/// Calls of a supervisor's team screens, of assigning leads, and of the agent's own work history.
extension TeamApi on ApiService {
  static const _base = '/lead-collection/supervisor';

  static Map<String, dynamic> _map(Object? v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};

  Future<TeamSummary> teamSummary() async => TeamSummary.fromJson(_map(await client.get('$_base/dashboard')));

  /// Everyone in the district, all pages.
  Future<List<TeamMember>> teamMembers() async {
    final out = <TeamMember>[];
    for (var page = 1; ; page++) {
      final res = _map(await client.get('$_base/agents', query: {'page': page, 'limit': 100}));
      final items = res['items'] is List ? res['items'] as List : const [];
      out.addAll([for (final i in items) TeamMember.fromJson(_map(i))]);
      if (items.length < 100 || out.length >= ((res['total'] as num?) ?? 0)) return out;
    }
  }

  /// Today's attendance of the company by agent id; people who have not checked in are missing.
  Future<Map<String, WorkDay>> teamToday() async {
    final res = _map(await client.get('$_base/attendance/summary'));
    return {for (final e in _map(res['todayMap']).entries) e.key: WorkDay.fromJson(_map(e.value))};
  }

  Future<List<TeamPosition>> teamLive() async => TeamPosition.listFrom(await client.get('$_base/tracking/live'));

  Future<TeamMemberDetail> teamMember(String id) async => TeamMemberDetail.fromJson(_map(await client.get('$_base/agents/$id')));

  Future<TeamLeadsPage> teamMemberLeads(String id, {String? status, int page = 1}) async {
    final res = _map(await client.get('$_base/agents/$id/leads', query: {'page': page, 'limit': 20, 'status': ?status}));
    final items = res['items'] is List ? res['items'] as List : const [];
    return (items: [for (final i in items) Lead.fromJson(_map(i))], total: (res['total'] as num?)?.toInt() ?? items.length);
  }

  Future<WorkHistory> teamMemberHistory(String id, String from, String to) async =>
      WorkHistory.fromJson(_map(await client.get('$_base/agents/$id/attendance', query: {'startDate': from, 'endDate': to, 'limit': 100})));

  Future<RouteDay> teamMemberRoute(String id, String date) async =>
      RouteDay.fromJson(_map(_map(await client.get('$_base/agents/$id/tracking', query: {'date': date}))['day']));

  /// [id] null adds a new member. The server puts them in the supervisor's own district.
  Future<void> saveTeamMember(String? id, Map<String, dynamic> body) async {
    if (id == null) {
      await client.post('$_base/agents', body: body);
    } else {
      await client.put('$_base/agents/$id', body: body);
    }
  }

  /// Returns the new password, shown once.
  Future<String> resetTeamPassword(String id) async => '${_map(await client.post('$_base/agents/$id/reset-password', body: const <String, dynamic>{}))['temporaryPassword'] ?? ''}';

  Future<void> removeTeamMember(String id) => client.delete('$_base/agents/$id');

  /// The district's field agents a lead can be given to.
  Future<List<TeamMember>> assignableAgents() async {
    final res = await client.get('/lead-collection/agent/leads/field-agents');
    return [if (res is List) for (final r in res) TeamMember.fromJson(_map(r))].where((m) => m.active).toList();
  }

  /// Null takes the lead back from whoever has it.
  Future<Lead> assignLead(String leadId, String? agentId) async =>
      Lead.fromJson(_map(await client.post('/lead-collection/agent/leads/$leadId/assign', body: {'agentId': agentId})));

  Future<void> deleteLead(String leadId) => client.delete('/lead-collection/agent/leads/$leadId');

  /// The signed-in person's own attendance, with the kilometres recorded on each day.
  Future<WorkHistory> myHistory(String from, String to) async {
    final range = {'startDate': from, 'endDate': to};
    final attendance = _map(await client.get('/lead-collection/agent/attendance/history', query: {...range, 'limit': 100}));
    var distances = <String, double>{};
    try {
      final rows = await client.get('/lead-collection/agent/tracking/history', query: range);
      distances = {if (rows is List) for (final r in rows) '${_map(r)['date']}': (_map(r)['totalKm'] as num?)?.toDouble() ?? 0};
    } catch (_) {
      // The attendance is still worth showing without the distances.
    }
    return WorkHistory.fromJson(attendance, distances: distances);
  }
}
