import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/form.dart';
import '../ui/resource.dart';
import '../ui/widgets.dart';
import 'lead_visit.dart';
import 'maps.dart';

/// Field tracking: leads, field staff, their attendance and routes, regions.

const _a = '/lead-collection/admin';

const _staffRoles = ['field_agent', 'field_supervisor', 'lead_executive', 'document_verifier'];

String _s(Json r, String key) => '${r[key] ?? ''}';
String _at(Json r, String key) => '${valueAt(r, key) ?? ''}';
String _join(List<Object?> parts) => parts.where((p) => p != null && '$p'.isNotEmpty && '$p' != '—').join(' · ');

final fieldAgentPick = PickSource('$_a/users', query: const {'role': 'field_agent', 'status': 'active'}, label: (r) => _s(r, 'name'), subtitle: (r) => _join([r['employeeCode'], r['district']]));

const _leadFields = [
  Field('name', 'Shop / business name', required: true),
  Field('contact.ownerName', 'Owner name'),
  Field('contact.phone', 'Owner phone', type: FieldType.phone),
  Field('location.address', 'Address', type: FieldType.multiline),
  Field('location.city', 'City'),
  Field('location.district', 'District'),
  Field('location.state', 'State'),
  Field('location.googleMapsUrl', 'Google Maps link'),
  Field('interest', 'Interest', type: FieldType.choice, options: [Choice('Interested'), Choice('Not Interested'), Choice('Follow-up Required')]),
  Field('notes', 'Notes', type: FieldType.multiline),
];

/// The agent has finished this lead. On its own page the proof is kept under `_extra`.
bool _completed(Json r) => r['completion'] is Map || valueAt(r, '_extra.completion') is Map;

RecordAction _decision(String label, IconData icon, String path, List<String> from, {bool danger = false, bool Function(Json r)? orWhen}) => RecordAction(
      label,
      icon,
      (api, r, v) => api.post('$_a/leads/${r['_id']}/$path', body: v),
      when: (r) => from.contains(r['status']) || (orWhen?.call(r) ?? false),
      danger: danger,
      fields: const [Field('note', 'Note', type: FieldType.multiline)],
      row: (_) => {},
    );

/// [canAdd]: the menu's list has the add button; the Leads tab is a plain list.
Resource leadsResource({String? status, bool canAdd = false}) => Resource(
      title: 'Leads',
      path: '$_a/leads',
      icon: Icons.assignment_outlined,
      name: (r) => _s(r, 'name'),
      subtitle: (r) => _join([_at(r, 'contact.ownerName'), _at(r, 'location.city'), _at(r, 'location.district')]),
      status: (r) => r['status'] == 'converted' ? 'dispatched' : r['status'],
      trailing: (r) => _s(r, 'assignedAgentName').isEmpty ? 'Unassigned' : _s(r, 'assignedAgentName'),
      // The server calls the last stage `converted`; the app shows it as Dispatch.
      filters: [ListFilter('status', 'Statuses', const [Choice('pending', 'Pending'), Choice('approved', 'Approved'), Choice('rejected', 'Rejected'), Choice('converted', 'Dispatch')], initial: status, allLabel: 'All')],
      createLabel: 'Add lead',
      createFields: [..._leadFields, Field('assignedAgentId', 'Field agent', type: FieldType.pick, source: fieldAgentPick)],
      create: canAdd ? (api, v) => api.post('$_a/leads', body: v) : null,
      // The visit, its proof and the review get their own cards instead of raw rows.
      detail: (api, r) async {
        final lead = await api.getMap('$_a/leads/${r['_id']}');
        return {...lead, for (final k in leadVisitKeys) k: null, '_extra': {for (final k in leadVisitKeys) k: lead[k]}};
      },
      extra: (context, r) => LeadVisitCards(Json.from(r['_extra'] as Map? ?? const {})),
      header: (context, r) {
        final phone = _at(r, 'contact.phone');
        final lat = valueAt(r, 'location.coordinates.lat'), lng = valueAt(r, 'location.coordinates.lng');
        final map = _at(r, 'location.googleMapsUrl').isNotEmpty
            ? _at(r, 'location.googleMapsUrl')
            : (lat != null && lng != null ? 'https://www.google.com/maps/search/?api=1&query=$lat,$lng' : '');
        if (phone.isEmpty && map.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            if (phone.isNotEmpty) Expanded(child: FilledButton.icon(onPressed: () => call(context, phone), icon: const Icon(Icons.call), label: const Text('Call owner'), style: FilledButton.styleFrom(backgroundColor: AppColors.green))),
            if (phone.isNotEmpty && map.isNotEmpty) const SizedBox(width: 10),
            if (map.isNotEmpty) Expanded(child: OutlinedButton.icon(onPressed: () => openLink(context, map), icon: const Icon(Icons.directions), label: const Text('Directions'))),
          ]),
        );
      },
      actions: [
        RecordAction('Assign', Icons.person_add_alt, (api, r, v) => api.post('$_a/leads/${r['_id']}/assign', body: v), fields: [Field('agentId', 'Field agent', type: FieldType.pick, required: true, source: fieldAgentPick)], row: (_) => {}),
        RecordAction('Unassign', Icons.person_remove_outlined, (api, r, v) => api.post('$_a/leads/${r['_id']}/assign', body: {'agentId': null}), when: (r) => _s(r, 'assignedAgentName').isNotEmpty, confirmText: 'Remove the field agent from this lead?'),
        _decision('Approve', Icons.check_circle_outline, 'approve', const ['pending']),
        _decision('Reject', Icons.thumb_down_outlined, 'reject', const ['pending'], danger: true),
        _decision('Dispatch', Icons.celebration_outlined, 'convert', const ['approved']),
        _decision('Reopen', Icons.restart_alt, 'reopen', const ['approved', 'rejected', 'converted'], orWhen: _completed),
        RecordAction('Edit', Icons.edit_outlined, (api, r, v) => api.put('$_a/leads/${r['_id']}', v), fields: _leadFields),
        RecordAction('Delete', Icons.delete_outline, (api, r, v) => api.delete('$_a/leads/${r['_id']}'), danger: true, closes: true, confirmText: 'Delete this lead permanently?'),
      ],
    );

// ------------------------------------------------------------------ field staff

const _staffFields = [
  Field('name', 'Full name', required: true),
  Field('phone', 'Phone', type: FieldType.phone, required: true),
  Field('email', 'Email', type: FieldType.email),
  Field('role', 'Role', type: FieldType.choice, options: [Choice('field_agent'), Choice('field_supervisor'), Choice('lead_executive'), Choice('document_verifier')], initial: null),
  Field('state', 'State', required: true, help: 'Must be one of your Regions'),
  Field('district', 'District', required: true),
  Field('employeeCode', 'Employee code'),
  Field('notes', 'Notes', type: FieldType.multiline),
];

/// [inTeam]: the plain list shown on the Team tab, without role chips or adding.
Resource fieldStaffResource({bool inTeam = false}) => Resource(
      title: inTeam ? 'Field team' : 'Field staff',
      path: '$_a/users',
      icon: Icons.groups_outlined,
      color: AppColors.accent,
      name: (r) => _s(r, 'name'),
      subtitle: (r) => _join([words(r['role']), r['phone'], r['district']]),
      status: (r) => r['status'],
      trailing: (r) => r['leadCount'] == null ? '' : '${r['leadCount']} leads',
      filters: inTeam ? const [] : [ListFilter('role', 'Roles', choices(_staffRoles))],
      createLabel: 'Add staff',
      createFields: [..._staffFields, const Field('password', 'Password', type: FieldType.password, required: true)],
      create: inTeam ? null : (api, v) => api.post('$_a/users', body: v),
      detail: (api, r) => api.getMap('$_a/users/${r['_id']}'),
      header: (context, r) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Expanded(child: FilledButton.icon(onPressed: () => push(context, AgentScreen(agent: r)), icon: const Icon(Icons.route), label: const Text('Attendance & routes'))),
          const SizedBox(width: 10),
          IconButton.filledTonal(onPressed: () => call(context, _s(r, 'phone')), icon: const Icon(Icons.call)),
        ]),
      ),
      actions: [
        RecordAction('Edit', Icons.edit_outlined, (api, r, v) => api.put('$_a/users/${r['_id']}', v), fields: _staffFields),
        RecordAction('Reset password', Icons.lock_reset, (api, r, v) => api.post('$_a/users/${r['_id']}/reset-password', body: v), fields: const [Field('password', 'New password', type: FieldType.password, help: 'Leave empty for a temporary password')], row: (_) => {}),
        RecordAction('Suspend', Icons.block, (api, r, v) => api.put('$_a/users/${r['_id']}', {'status': 'suspended'}), when: (r) => r['status'] == 'active', danger: true, confirmText: 'This person will not be able to sign in.'),
        RecordAction('Reactivate', Icons.check_circle_outline, (api, r, v) => api.put('$_a/users/${r['_id']}', {'status': 'active'}), when: (r) => r['status'] == 'suspended'),
        RecordAction('Delete', Icons.delete_outline, (api, r, v) => api.delete('$_a/users/${r['_id']}'), danger: true, closes: true, confirmText: 'Delete this account? Their leads are kept.'),
      ],
    );

/// One person's attendance history and daily routes.
class AgentScreen extends StatelessWidget {
  const AgentScreen({super.key, required this.agent});

  final Json agent;

  String get id => '${agent['_id'] ?? agent['agentId']}';
  String get name => '${agent['name'] ?? agent['agentName'] ?? 'Staff'}';

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(name)),
        body: Loader<(Json, List<Json>)>(
          skeleton: const TilesSkeleton(),
          load: () async {
            final api = context.api;
            final attendance = api.getMap('$_a/attendance/agent/$id', query: {'limit': 31});
            // The distances are an extra: without them the attendance still shows.
            final history = api.getList('$_a/agents/$id/tracking/history').onError((_, _) => const []);
            return (await attendance, await history);
          },
          builder: (context, loaded, _) {
            final (data, tracked) = loaded;
            final days = [...tracked]..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
            final longest = days.fold<num>(0, (m, d) => (d['totalKm'] as num? ?? 0) > m ? d['totalKm'] as num : m);
            final summary = data['summary'] is Map ? Json.from(data['summary'] as Map) : <String, dynamic>{};
            final records = [
              for (final r in (data['records'] as List? ?? const []).whereType<Map>()) Json.from(r),
            ];
            return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
              StatGrid([
                StatCard(label: 'Days present', value: '${summary['totalDaysPresent'] ?? records.length}', icon: Icons.event_available, color: AppColors.green),
                StatCard(label: 'Total distance (km)', value: '${summary['totalDistanceKm'] ?? '—'}', icon: Icons.route, color: AppColors.primary),
              ]),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(context: context, initialDate: DateTime.now(), firstDate: DateTime(2024), lastDate: DateTime.now());
                  if (picked == null || !context.mounted) return;
                  await push(context, RouteMapScreen(title: '$name · ${day(isoDay(picked))}', load: (api) => api.getMap('$_a/agents/$id/tracking', query: {'date': isoDay(picked)})));
                },
                icon: const Icon(Icons.map_outlined),
                label: const Text('See route for a day'),
              ),
              if (days.isNotEmpty) ...[
                const SectionHeader('Distance by day'),
                AppCard(
                  child: Column(children: [
                    for (final d in days.take(10))
                      InkWell(
                        onTap: () => push(context, RouteMapScreen(title: '$name · ${day(d['date'])}', load: (api) => api.getMap('$_a/agents/$id/tracking', query: {'date': d['date']}))),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Row(children: [
                            SizedBox(width: 92, child: Text(day(d['date']), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: LinearProgressIndicator(value: longest == 0 ? 0 : (d['totalKm'] as num? ?? 0) / longest, minHeight: 8, backgroundColor: AppColors.line, color: AppColors.primary),
                              ),
                            ),
                            SizedBox(width: 66, child: Text('${d['totalKm'] ?? 0} km', textAlign: TextAlign.end, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800))),
                            const Icon(Icons.chevron_right, size: 18, color: AppColors.muted),
                          ]),
                        ),
                      ),
                  ]),
                ),
              ],
              const SectionHeader('Recent shifts'),
              if (records.isEmpty) const EmptyState('No attendance yet', icon: Icons.event_busy),
              for (final r in records)
                AppCard(
                  onTap: () => push(context, RouteMapScreen(title: '$name · ${day(r['date'])}', load: (api) => api.getMap('$_a/agents/$id/shifts/${r['_id']}/route'))),
                  child: Row(children: [
                    const Avatar('', icon: Icons.schedule, color: AppColors.accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(day(r['date']), style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text('In ${r['checkInTime'] == null ? '—' : dateTime(r['checkInTime']).split(', ').last}  ·  Out ${r['checkOutTime'] == null ? '—' : dateTime(r['checkOutTime']).split(', ').last}', style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                        Text('${minutes(r['totalWorkingMinutes'])}${r['distanceKm'] == null ? '' : '  ·  ${km(r['distanceKm'])} km'}', style: const TextStyle(fontSize: 12.5)),
                      ]),
                    ),
                    const Icon(Icons.chevron_right, color: AppColors.muted),
                  ]),
                ),
            ]);
          },
        ),
      );
}

/// All field staff: the server gives at most 100 a page.
Future<List<Json>> fieldStaff(Api api) async {
  final staff = <Json>[];
  for (var page = 1; page <= 50; page++) {
    final res = await api.list('$_a/users', query: {'page': page, 'limit': 100});
    staff.addAll(res.items);
    if (res.items.isEmpty || staff.length >= res.total) break;
  }
  return staff;
}

/// Today's attendance of all field staff.
class FieldAttendanceScreen extends StatelessWidget {
  const FieldAttendanceScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Field attendance')),
        body: Loader<(List<Json>, Json)>(
          skeleton: const TilesSkeleton(),
          load: () async {
            final api = context.api;
            final summary = api.getMap('$_a/attendance/summary');
            // A failure is reported when it is awaited below, not while the staff still loads.
            summary.ignore();
            return (await fieldStaff(api), await summary);
          },
          builder: (context, data, _) {
            final (staff, summary) = data;
            final today = summary['todayMap'] is Map ? Json.from(summary['todayMap'] as Map) : <String, dynamic>{};
            final totals = summary['summaryMap'] is Map ? Json.from(summary['summaryMap'] as Map) : <String, dynamic>{};
            final present = staff.where((s) => today[s['_id']] != null).length;
            return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
              StatGrid([
                StatCard(label: 'Present today', value: '$present', icon: Icons.how_to_reg, color: AppColors.green),
                StatCard(label: 'Not checked in', value: '${staff.length - present}', icon: Icons.person_off_outlined, color: AppColors.red),
              ]),
              const SectionHeader('Team'),
              if (staff.isEmpty) const EmptyState('No field staff yet', icon: Icons.groups_outlined),
              for (final s in staff)
                AppCard(
                  onTap: () => push(context, AgentScreen(agent: s)),
                  child: Row(children: [
                    Avatar(_s(s, 'name')),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_s(s, 'name'), style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text('${(totals[s['_id']] as Map?)?['daysPresent'] ?? 0} days present', style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                      ]),
                    ),
                    StatusPill(today[s['_id']] == null ? 'absent' : ((today[s['_id']] as Map)['checkedOut'] == true ? 'checked_out' : 'checked_in')),
                  ]),
                ),
            ]);
          },
        ),
      );
}

LiveMapScreen fieldLiveScreen() => LiveMapScreen(title: 'Live field staff', path: '$_a/tracking/live', onOpen: (context, p) => push(context, AgentScreen(agent: p)));

/// The state / district pairs field staff can be assigned to.
class RegionsScreen extends StatefulWidget {
  const RegionsScreen({super.key});

  @override
  State<RegionsScreen> createState() => _RegionsScreenState();
}

class _RegionsScreenState extends State<RegionsScreen> {
  final _loader = GlobalKey<LoaderState<List<Json>>>();

  Future<void> _add() async {
    final api = context.api;
    final done = await push<bool>(
      context,
      FormScreen(title: 'Add region', submitLabel: 'Add region', fields: const [Field('state', 'State', required: true), Field('district', 'District', required: true)], submit: (v) => api.post('$_a/regions', body: v)),
    );
    if (done == true) await _loader.currentState?.reload();
  }

  Future<void> _remove(Json r) async {
    if (!await confirm(context, 'Remove region', '${r['district']}, ${r['state']}', ok: 'Remove', danger: true) || !mounted) return;
    await _loader.currentState?.optimistic(
      (rows) => [for (final x in rows) if (x != r) x],
      () => context.api.delete('$_a/regions', query: {'state': r['state'], 'district': r['district']}),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Regions')),
        floatingActionButton: FloatingActionButton.extended(heroTag: null, onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add region')),
        body: Loader<List<Json>>(
          key: _loader,
          load: () => context.api.getList('$_a/regions'),
          builder: (context, rows, _) {
            final byState = <String, List<Json>>{};
            for (final r in rows) {
              byState.putIfAbsent(_s(r, 'state'), () => []).add(r);
            }
            return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 96), children: [
              if (rows.isEmpty) const EmptyState('No regions yet', icon: Icons.map_outlined),
              for (final entry in byState.entries) ...[
                SectionHeader('${entry.key} (${entry.value.length})'),
                AppCard(
                  child: Wrap(spacing: 8, runSpacing: 6, children: [
                    for (final r in entry.value) InputChip(label: Text(_s(r, 'district')), onDeleted: r['source'] == 'builtin' ? null : () => _remove(r)),
                  ]),
                ),
              ],
            ]);
          },
        ),
      );
}
