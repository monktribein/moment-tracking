import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/form.dart';
import '../ui/widgets.dart';

/// Roles: add, rename, place under another role, delete, and choose what each one may do.
/// Backed by GET /v1/roles/hierarchy and the /v1/roles routes.

String _s(Json r, String key) => '${r[key] ?? ''}';

/// Logins outside the staff hierarchy: they never sit under or above another role.
bool _isStaff(Json r) => r['staff'] != false;
bool _isAdmin(Json r) => r['code'] == 'admin';
bool _isBuiltIn(Json r) => r['isSystem'] == true;

/// Where each permission belongs, by the part before the dot.
const _areas = <String, List<String>>{
  'Sales': ['distributors', 'visits', 'calls', 'followups', 'leads', 'targets'],
  'Orders & products': ['products', 'purchases', 'payments', 'logistics'],
  'Service': ['complaints', 'customers'],
  'HR': ['attendance', 'expenses', 'leaves', 'holidays', 'employees', 'payroll'],
  'Pharma': ['doctors', 'chemists', 'stockists', 'pharma_products', 'pharma_visits', 'dcr', 'tour_plans'],
  'Administration': ['dashboard', 'reports', 'notifications', 'users', 'roles', 'settings', 'audit'],
};

/// The catalogue in groups; what this app does not know yet goes under "Other".
Map<String, List<MapEntry<String, dynamic>>> permissionGroups(Json catalogue) {
  final out = {for (final area in _areas.keys) area: <MapEntry<String, dynamic>>[], 'Other': <MapEntry<String, dynamic>>[]};
  for (final e in catalogue.entries) {
    final prefix = e.key.split('.').first;
    final area = _areas.entries.where((a) => a.value.contains(prefix)).map((a) => a.key).firstOrNull ?? 'Other';
    out[area]!.add(e);
  }
  return out..removeWhere((_, v) => v.isEmpty);
}

const _top = '-';

Future<bool> _roleForm(BuildContext context, List<Json> roles, {Json? role}) async {
  final api = context.api;
  final parents = [
    const Choice(_top, 'Nobody (top level)'),
    for (final r in roles)
      if (_isStaff(r) && r['isActive'] != false && r['id'] != role?['id']) Choice(_s(r, 'id'), _s(r, 'name')),
  ];
  final placed = role == null || (_isStaff(role) && !_isAdmin(role));
  return await push<bool>(
        context,
        FormScreen(
          title: role == null ? 'New role' : 'Edit role',
          submitLabel: role == null ? 'Create role' : 'Save',
          note: role == null ? 'Give the role a name now. You choose its permissions on the next screen.' : null,
          row: role == null ? null : {'name': role['name'], 'description': role['description'], 'parentRoleId': role['parentRoleId'] ?? _top},
          fields: [
            const Field('name', 'Role name', required: true, help: 'For example: Area Sales Head'),
            const Field('description', 'What this role does', type: FieldType.multiline),
            if (placed) Field('parentRoleId', 'Reports to', type: FieldType.choice, options: parents),
            if (role == null) Field('copyFromRoleId', 'Start with the permissions of', type: FieldType.choice, options: [for (final r in roles) if (!_isAdmin(r) && _isStaff(r)) Choice(_s(r, 'id'), _s(r, 'name'))]),
          ],
          submit: (v) {
            final body = {...v};
            if (body['parentRoleId'] == _top) body['parentRoleId'] = null;
            // An emptied description is a change too.
            if (role != null) body.putIfAbsent('description', () => '');
            return role == null ? api.post('/v1/roles', body: body) : api.patch('/v1/roles/${role['id']}', body);
          },
        ),
      ) ??
      false;
}

class RolesScreen extends StatefulWidget {
  const RolesScreen({super.key});

  @override
  State<RolesScreen> createState() => _RolesScreenState();
}

class _RolesScreenState extends State<RolesScreen> {
  final _loader = GlobalKey<LoaderState<Json>>();
  List<Json> _roles = const [];

  Future<void> _add() async {
    final before = {for (final r in _roles) r['id']};
    if (!await _roleForm(context, _roles) || !mounted) return;
    await _loader.currentState?.reload();
    if (!mounted) return;
    toast(context, 'Role created');
    // Straight on to its permissions.
    final created = _roles.where((r) => !before.contains(r['id'])).firstOrNull;
    if (created != null) await _open(created);
  }

  Json _catalogue = const {};

  Future<void> _open(Json role) async {
    await push<void>(context, RoleScreen(role: role, roles: _roles, catalogue: _catalogue));
    if (mounted) await _loader.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Roles & permissions')),
        floatingActionButton: FloatingActionButton.extended(heroTag: null, onPressed: _add, icon: const Icon(Icons.add), label: const Text('New role')),
        body: Loader<Json>(
          key: _loader,
          load: () async {
            final data = await context.api.getMap('/v1/roles/hierarchy');
            _roles = [for (final r in (data['roles'] as List? ?? const []).whereType<Map>()) Json.from(r)];
            _catalogue = data['catalogue'] is Map ? Json.from(data['catalogue'] as Map) : <String, dynamic>{};
            return data;
          },
          builder: (context, _, _) {
            final own = _roles.where((r) => !_isBuiltIn(r)).toList();
            final builtIn = _roles.where(_isBuiltIn).toList();
            return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 96), children: [
              if (_roles.isEmpty) const EmptyState('No roles yet', icon: Icons.admin_panel_settings_outlined),
              if (own.isNotEmpty) ...[SectionHeader('Your roles (${own.length})'), for (final r in own) _tile(r)],
              if (builtIn.isNotEmpty) ...[SectionHeader('Built-in roles (${builtIn.length})'), for (final r in builtIn) _tile(r)],
            ]);
          },
        ),
      );

  Widget _tile(Json r) {
    final parent = _roles.where((p) => p['id'] == r['parentRoleId']).firstOrNull;
    return AppCard(
      onTap: () => _open(r),
      child: Row(children: [
        Avatar(_s(r, 'name'), color: _isBuiltIn(r) ? AppColors.violet : AppColors.accent),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_s(r, 'name'), style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(
              [
                _isAdmin(r) ? 'Full access' : count((r['permissions'] as List?)?.length ?? 0, 'permission'),
                if (r['memberCount'] != null && _isStaff(r)) '${r['memberCount']} ${r['memberCount'] == 1 ? 'person' : 'people'}',
              ].join(' · '),
              style: const TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            if (parent != null) Text('Reports to ${_s(parent, 'name')}', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
          ]),
        ),
        const Icon(Icons.chevron_right, color: AppColors.muted),
      ]),
    );
  }
}

/// One role: what it is, and a switch for everything it may do.
class RoleScreen extends StatefulWidget {
  const RoleScreen({super.key, required this.role, required this.roles, required this.catalogue});

  final Json role;
  final List<Json> roles;
  final Json catalogue;

  @override
  State<RoleScreen> createState() => _RoleScreenState();
}

class _RoleScreenState extends State<RoleScreen> {
  late final Set<String> _saved = {for (final p in (widget.role['permissions'] as List? ?? const [])) '$p'};
  late final Set<String> _on = {..._saved};
  String _search = '';
  bool _busy = false;

  Json get role => widget.role;
  bool get _changed => _on.length != _saved.length || !_on.containsAll(_saved);

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await context.api.put('/v1/roles/${role['id']}/permissions', {'permissions': _on.toList()});
      if (!mounted) return;
      toast(context, 'Permissions saved');
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      toast(context, '$e', error: true);
      setState(() => _busy = false);
    }
  }

  Future<bool> _mayLeave() async => !_changed || await confirm(context, 'Discard changes?', 'The permissions you changed are not saved yet.', ok: 'Discard', danger: true);

  Future<void> _edit() async {
    if (!await _mayLeave() || !mounted) return;
    if (await _roleForm(context, widget.roles, role: role) && mounted) {
      toast(context, 'Role saved');
      Navigator.pop(context);
    }
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Delete role', 'Delete "${_s(role, 'name')}"? Roles under it move up one level.', ok: 'Delete', danger: true) || !mounted) return;
    try {
      await context.api.delete('/v1/roles/${role['id']}');
      if (!mounted) return;
      toast(context, 'Role deleted');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = _isAdmin(role);
    final pharma = context.session.isPharma;
    final q = _search.toLowerCase();
    final groups = permissionGroups(widget.catalogue)
      // A marketing company never needs the pharma permissions, unless the role already has one.
      ..removeWhere((area, items) => area == 'Pharma' && !pharma && !items.any((e) => _saved.contains(e.key)));
    final shown = {
      for (final g in groups.entries)
        if (g.value.any((e) => '${e.value} ${g.key}'.toLowerCase().contains(q))) g.key: g.value.where((e) => '${e.value} ${g.key}'.toLowerCase().contains(q)).toList(),
    };
    return PopScope(
      canPop: !_changed || _busy,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || !await _mayLeave() || !context.mounted) return;
        Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(_s(role, 'name')), actions: [
          IconButton(tooltip: 'Edit role', onPressed: _busy ? null : _edit, icon: const Icon(Icons.edit_outlined)),
          if (!_isBuiltIn(role)) IconButton(tooltip: 'Delete role', onPressed: _busy ? null : _delete, icon: const Icon(Icons.delete_outline, color: AppColors.red)),
        ]),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
          AppCard(
            child: Row(children: [
              Avatar(_s(role, 'name'), color: AppColors.violet, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_isBuiltIn(role) ? 'Built-in role' : 'Your own role', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  Text(admin ? 'Full access' : '${_on.length} of ${count(widget.catalogue.length, 'permission')}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  if (_s(role, 'description').isNotEmpty) Text(_s(role, 'description'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                ]),
              ),
            ]),
          ),
          if (admin)
            const EmptyState('The admin role always has every permission', icon: Icons.verified_user_outlined)
          else ...[
            SearchField(decoration: const InputDecoration(hintText: 'Find a permission', prefixIcon: Icon(Icons.search), isDense: true), onSearch: (text) => setState(() => _search = text)),
            if (shown.isEmpty) const EmptyState('No permission matches', icon: Icons.search_off),
            for (final g in shown.entries) ...[
              SectionHeader(
                '${g.key} (${g.value.where((e) => _on.contains(e.key)).length}/${g.value.length})',
                action: g.value.every((e) => _on.contains(e.key)) ? 'Turn off all' : 'Turn on all',
                onAction: () => setState(() {
                  final keys = [for (final e in g.value) e.key];
                  _on.containsAll(keys) ? _on.removeAll(keys) : _on.addAll(keys);
                }),
              ),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (final (i, e) in g.value.indexed) ...[
                    if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14),
                    SwitchListTile(
                      dense: true,
                      title: Text('${e.value}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      value: _on.contains(e.key),
                      onChanged: (v) => setState(() => v ? _on.add(e.key) : _on.remove(e.key)),
                    ),
                  ],
                ]),
              ),
            ],
          ],
        ]),
        bottomNavigationBar: admin || !_changed
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save permissions')),
                ),
              ),
      ),
    );
  }
}
