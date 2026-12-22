import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/form.dart';
import '../ui/resource.dart';
import '../ui/widgets.dart';

/// Company administration: announcements, roles, reports, audit log,
/// payroll rules, notifications and the admin's own account.

String _s(Json r, String key) => '${r[key] ?? ''}';

Resource announcementsResource(List<String> roles) => Resource(
      title: 'Announcements',
      path: '/lead-collection/admin/announcements',
      icon: Icons.campaign_outlined,
      color: AppColors.pink,
      searchable: false,
      name: (r) => _s(r, 'title'),
      subtitle: (r) => _s(r, 'body'),
      trailing: (r) => '${r['recipientCount'] ?? 0} people · ${dateTime(r['createdAt'])}',
      emptyText: 'No announcements sent yet',
      createLabel: 'New announcement',
      createFields: [
        const Field('title', 'Title', required: true),
        const Field('body', 'Message', type: FieldType.multiline),
        Field('roles', 'Only these roles', type: FieldType.multi, options: choices(roles), help: 'Choose none to send to everyone'),
      ],
      create: (api, v) => api.post('/lead-collection/admin/announcements', body: v),
    );

Resource auditResource() => Resource(
      title: 'Audit log',
      path: '/v1/audit-logs',
      icon: Icons.history,
      color: AppColors.muted,
      name: (r) => words('${r['action'] ?? 'activity'}'.replaceAll('.', ' ')),
      subtitle: (r) => [
        '${r['actorName'] ?? r['actorRole'] ?? ''}',
        '${r['entity'] ?? ''}'.isEmpty ? '' : words(r['entity']),
      ].where((p) => p.isNotEmpty).join(' · '),
      trailing: (r) => dateTime(r['at']),
    );

// ------------------------------------------------------------------ roles & permissions

class RolesScreen extends StatelessWidget {
  const RolesScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Roles & permissions')),
        body: Loader<Json>(
          load: () => context.api.getMap('/v1/roles'),
          builder: (context, data, reload) {
            final roles = [for (final r in (data['roles'] as List? ?? const []).whereType<Map>()) Json.from(r)];
            final catalogue = data['catalogue'] is Map ? Json.from(data['catalogue'] as Map) : <String, dynamic>{};
            return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
              for (final r in roles)
                AppCard(
                  onTap: r['code'] == 'admin'
                      ? () => toast(context, 'The admin role always has every permission')
                      : () async {
                          await push(context, _PermissionsScreen(role: r, catalogue: catalogue));
                          await reload();
                        },
                  child: Row(children: [
                    Avatar(_s(r, 'name'), color: AppColors.violet),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_s(r, 'name'), style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text(r['code'] == 'admin' ? 'Full access' : count((r['permissions'] as List?)?.length ?? 0, 'permission'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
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

class _PermissionsScreen extends StatefulWidget {
  const _PermissionsScreen({required this.role, required this.catalogue});

  final Json role;
  final Json catalogue;

  @override
  State<_PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<_PermissionsScreen> {
  late final Set<String> _on = {for (final p in (widget.role['permissions'] as List? ?? const [])) '$p'};
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await context.api.put('/v1/roles/${widget.role['id']}/permissions', {'permissions': _on.toList()});
      if (!mounted) return;
      toast(context, 'Permissions saved');
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      toast(context, '$e', error: true);
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(_s(widget.role, 'name'))),
        body: ListView(children: [
          for (final e in widget.catalogue.entries)
            SwitchListTile(
              title: Text('${e.value}'),
              subtitle: Text(e.key),
              value: _on.contains(e.key),
              onChanged: (v) => setState(() => v ? _on.add(e.key) : _on.remove(e.key)),
            ),
        ]),
        bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: FilledButton(onPressed: _busy ? null : _save, child: const Text('Save permissions')))),
      );
}

// ------------------------------------------------------------------ reports

const reportSections = {
  'sales': ['visits', 'calls', 'followups', 'distributors'],
  'purchases': ['requests', 'payments'],
  'service': ['complaints', 'engineers'],
  'hr': ['attendance', 'expenses', 'leaves', 'payroll'],
};

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.kinds});

  /// The report areas the company's modules allow.
  final List<String> kinds;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late String _kind = widget.kinds.first;
  late String _section = reportSections[_kind]!.first;
  DateTimeRange? _range;
  bool _exporting = false;

  Map<String, dynamic> get _query => {'section': _section, if (_range != null) 'from': isoDay(_range!.start), if (_range != null) 'to': isoDay(_range!.end)};

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      final csv = await context.api.text('/v1/reports/$_kind', query: {..._query, 'format': 'csv'});
      final name = '$_kind-$_section-${isoDay(DateTime.now())}.csv';
      await SharePlus.instance.share(ShareParams(files: [XFile.fromData(utf8.encode(csv), mimeType: 'text/csv')], fileNameOverrides: [name]));
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
    if (mounted) setState(() => _exporting = false);
  }

  Widget _chips(List<String> values, String selected, void Function(String) onSelected) => SizedBox(
        height: 46,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
          for (final v in values)
            Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(v == 'hr' ? 'HR' : words(v)), showCheckmark: false, selected: v == selected, onSelected: (_) => setState(() => onSelected(v)))),
        ]),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Reports'), actions: [
          IconButton(
            tooltip: 'Dates',
            icon: Icon(_range == null ? Icons.date_range_outlined : Icons.date_range),
            onPressed: () async {
              final r = await showDateRangePicker(context: context, firstDate: DateTime(2024), lastDate: DateTime.now().add(const Duration(days: 365)), initialDateRange: _range);
              if (r != null) setState(() => _range = r);
            },
          ),
          IconButton(tooltip: 'Share CSV', onPressed: _exporting ? null : _export, icon: const Icon(Icons.ios_share)),
        ]),
        body: Column(children: [
          _chips(widget.kinds, _kind, (v) {
            _kind = v;
            _section = reportSections[v]!.first;
          }),
          _chips(reportSections[_kind]!, _section, (v) => _section = v),
          if (_range != null)
            InputChip(label: Text('${day(isoDay(_range!.start))} – ${day(isoDay(_range!.end))}'), onDeleted: () => setState(() => _range = null)),
          Expanded(
            child: Loader<Json>(
              key: ValueKey('$_kind$_section$_range'),
              load: () => context.api.getMap('/v1/reports/$_kind', query: {..._query, 'limit': 100}),
              builder: (context, data, _) {
                final rows = [for (final r in (data['rows'] as List? ?? const []).whereType<Map>()) Json.from(r)];
                final summary = data['summary'] is Map ? Json.from(data['summary'] as Map) : <String, dynamic>{};
                return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                  if (summary.isNotEmpty) ...detailSections(context, summary, title: 'Summary'),
                  SectionHeader(count(data['total'] ?? rows.length, 'row')),
                  if (rows.isEmpty) const EmptyState('No data for this selection', icon: Icons.bar_chart),
                  for (final row in rows) AppCard(child: Wrap(spacing: 18, runSpacing: 8, children: [
                    for (final e in row.entries)
                      if (e.value != null && '${e.value}'.isNotEmpty && e.key != 'id' && e.key != '_id' && !e.key.endsWith('Id'))
                        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text(words(e.key), style: const TextStyle(color: AppColors.muted, fontSize: 11)),
                          Text(looksLikeDate(e.value) ? smartDate(e.value) : words('${e.value}'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                        ]),
                  ])),
                ]);
              },
            ),
          ),
        ]),
      );
}

// ------------------------------------------------------------------ payroll rules

class PayrollSettingsScreen extends StatelessWidget {
  const PayrollSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Payroll rules')),
        body: Loader<Json>(
          load: () => context.api.getMap('/v1/settings/payroll'),
          builder: (context, data, reload) {
            // Keys may arrive with or without the "payroll." prefix.
            final values = {for (final e in data.entries) e.key.replaceFirst('payroll.', ''): e.value};
            return ListView(padding: const EdgeInsets.all(16), children: [
              ...detailSections(context, values, title: 'Current rules'),
              const SizedBox(height: 8),
              FilledButton.icon(
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Change rules'),
                onPressed: () async {
                  final api = context.api;
                  final row = {for (final e in values.entries) _camelToSnake(e.key): e.value};
                  final done = await push<bool>(
                    context,
                    FormScreen(
                      title: 'Payroll rules',
                      row: row,
                      fields: const [
                        Field('calc_days_mode', 'Days used for one month', type: FieldType.choice, options: [Choice('calendar', 'Calendar days'), Choice('fixed', 'Fixed number'), Choice('working', 'Working days')]),
                        Field('calc_days_fixed', 'Fixed number of days', type: FieldType.number),
                        Field('half_day_enabled', 'Count half days', type: FieldType.toggle),
                        Field('half_day_minutes', 'Minutes needed for a half day', type: FieldType.number),
                        Field('absent_unpaid', 'Absent days are unpaid', type: FieldType.toggle),
                        Field('paid_leave_types', 'Paid leave types', type: FieldType.multi, options: [Choice('casual'), Choice('sick'), Choice('earned'), Choice('other')]),
                      ],
                      submit: (v) => api.put('/v1/settings/payroll', {'payroll': v}),
                    ),
                  );
                  if (done == true) await reload();
                },
              ),
            ]);
          },
        ),
      );
}

String _camelToSnake(String s) => s.replaceAllMapped(RegExp(r'[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');

// ------------------------------------------------------------------ account

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.session;
    return Scaffold(
      appBar: AppBar(title: const Text('My account')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        AppCard(
          child: Row(children: [
            Avatar(session.name, size: 60),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(session.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                Text(session.email, style: const TextStyle(color: AppColors.muted)),
                Text(session.isPlatformOwner ? 'Platform owner' : 'Super Admin · ${session.companyName}', style: const TextStyle(fontSize: 12.5)),
              ]),
            ),
          ]),
        ),
        AppCard(
          onTap: () => push(
            context,
            FormScreen(
              title: 'Change password',
              submitLabel: 'Change password',
              fields: const [
                Field('currentPassword', 'Current password', type: FieldType.password, required: true),
                Field('newPassword', 'New password', type: FieldType.password, required: true),
              ],
              submit: (v) => session.changePassword('${v['currentPassword']}', '${v['newPassword']}'),
            ),
          ),
          child: const Row(children: [Icon(Icons.lock_outline), SizedBox(width: 14), Expanded(child: Text('Change password', style: TextStyle(fontWeight: FontWeight.w700))), Icon(Icons.chevron_right)]),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () async {
            if (!await confirm(context, 'Sign out', 'Sign out of the admin app?', ok: 'Sign out')) return;
            if (!context.mounted) return;
            Navigator.of(context).popUntil((r) => r.isFirst);
            await session.signOut();
          },
          icon: const Icon(Icons.logout, color: AppColors.red),
          label: const Text('Sign out', style: TextStyle(color: AppColors.red)),
        ),
      ]),
    );
  }
}
