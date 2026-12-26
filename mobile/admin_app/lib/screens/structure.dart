import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';

String _s(Json r, String key) => '${r[key] ?? ''}';

List<Json> _list(Object? v) => [for (final x in (v as List? ?? const []).whereType<Map>()) Json.from(x)];

/// Who does what and who reports to whom: the role tree with headcounts, the people in each role,
/// and each person's manager. Backed by GET /v1/roles/hierarchy.
class StructureScreen extends StatefulWidget {
  const StructureScreen({super.key});

  @override
  State<StructureScreen> createState() => _StructureScreenState();
}

class _StructureScreenState extends State<StructureScreen> {
  final _key = GlobalKey<LoaderState<Json>>();

  Future<void> _reload() async => _key.currentState?.reload();

  /// The roles in tree order, each with how deep it sits.
  List<(Json, int)> _tree(List<Json> roles) {
    final byParent = <String?, List<Json>>{};
    final ids = {for (final r in roles) _s(r, 'id')};
    for (final r in roles) {
      final p = r['parentRoleId'] == null || !ids.contains('${r['parentRoleId']}') ? null : '${r['parentRoleId']}';
      (byParent[p] ??= []).add(r);
    }
    final out = <(Json, int)>[];
    void walk(String? parent, int depth) {
      for (final r in byParent[parent] ?? const <Json>[]) {
        out.add((r, depth));
        walk(_s(r, 'id'), depth + 1);
      }
    }

    walk(null, 0);
    return out;
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Team structure'),
            bottom: const TabBar(tabs: [Tab(text: 'Roles'), Tab(text: 'Reporting')]),
          ),
          body: Loader<Json>(
            key: _key,
            load: () => context.api.getMap('/v1/roles/hierarchy'),
            builder: (context, data, reload) {
              final roles = _list(data['roles']);
              final people = _list(data['employees']).where((e) => e['isActive'] != false).toList();
              return TabBarView(children: [
                _rolesTab(roles, people),
                _reportingTab(roles, people),
              ]);
            },
          ),
        ),
      );

  Widget _rolesTab(List<Json> roles, List<Json> people) {
    if (roles.isEmpty) return const EmptyState('No roles yet', icon: Icons.account_tree_outlined);
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
        for (final (r, depth) in _tree(roles))
          Padding(
            padding: EdgeInsets.only(left: depth * 18.0),
            child: AppCard(
              onTap: () async {
                await push(context, _RoleMembersScreen(role: r, people: people, roles: roles));
                await _reload();
              },
              child: Row(children: [
                Avatar(_s(r, 'name'), color: depth == 0 ? AppColors.violet : AppColors.primary, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_s(r, 'name'), style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text('${r['memberCount'] ?? 0} people', style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                  ]),
                ),
                const Icon(Icons.chevron_right, color: AppColors.muted),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _reportingTab(List<Json> roles, List<Json> people) {
    if (people.isEmpty) return const EmptyState('No employees yet', icon: Icons.groups_outlined);
    final roleName = {for (final r in roles) _s(r, 'id'): _s(r, 'name')};
    final nameOf = {for (final p in people) _s(p, 'id'): _s(p, 'name')};
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
        for (final p in people)
          AppCard(
            onTap: () => _pickManager(p, people, roleName),
            child: Row(children: [
              Avatar(_s(p, 'name'), size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_s(p, 'name'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text(roleName[_s(p, 'roleId')] ?? '', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  const SizedBox(height: 2),
                  Row(children: [
                    const Icon(Icons.subdirectory_arrow_right, size: 14, color: AppColors.muted),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        p['managerId'] == null ? 'Reports to nobody' : 'Reports to ${nameOf['${p['managerId']}'] ?? 'someone'}',
                        style: TextStyle(color: p['managerId'] == null ? AppColors.amber : AppColors.ink, fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ]),
                ]),
              ),
              const Icon(Icons.edit_outlined, size: 18, color: AppColors.muted),
            ]),
          ),
      ]),
    );
  }

  Future<void> _pickManager(Json person, List<Json> people, Map<String, String> roleName) async {
    final chosen = await showModalBottomSheet<Object?>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ManagerSheet(person: person, people: people, roleName: roleName),
    );
    if (chosen == null || !mounted) return;
    final managerId = chosen == _nobody ? null : '$chosen';
    try {
      await context.api.post('/v1/roles/reporting-line', body: {'employeeId': person['id'], 'managerId': managerId});
      if (!mounted) return;
      toast(context, managerId == null ? '${_s(person, 'name')} now reports to nobody' : 'Reporting line saved');
      await _reload();
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
  }
}

const _nobody = '__nobody__';

class _ManagerSheet extends StatefulWidget {
  const _ManagerSheet({required this.person, required this.people, required this.roleName});

  final Json person;
  final List<Json> people;
  final Map<String, String> roleName;

  @override
  State<_ManagerSheet> createState() => _ManagerSheetState();
}

class _ManagerSheetState extends State<_ManagerSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final options = widget.people.where((p) => p['id'] != widget.person['id'] && (_q.isEmpty || _s(p, 'name').toLowerCase().contains(_q.toLowerCase()))).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text('Who does ${_s(widget.person, 'name')} report to?', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: SearchField(onSearch: (text) => setState(() => _q = text), decoration: const InputDecoration(hintText: 'Search people', prefixIcon: Icon(Icons.search))),
          ),
          Expanded(
            child: ListView(children: [
              if (_q.isEmpty && widget.person['managerId'] != null)
                ListTile(leading: const Icon(Icons.person_off_outlined), title: const Text('Nobody'), subtitle: const Text('Remove the reporting line'), onTap: () => Navigator.pop(context, _nobody)),
              for (final p in options)
                ListTile(
                  leading: Avatar(_s(p, 'name'), size: 38),
                  title: Text(_s(p, 'name')),
                  subtitle: Text(widget.roleName[_s(p, 'roleId')] ?? ''),
                  trailing: widget.person['managerId'] == p['id'] ? const Icon(Icons.check_circle, color: AppColors.green) : null,
                  onTap: () => Navigator.pop(context, p['id']),
                ),
              if (options.isEmpty) const EmptyState('No one matches', icon: Icons.search_off),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// The people holding one role, and a way to give the role to more people.
class _RoleMembersScreen extends StatefulWidget {
  const _RoleMembersScreen({required this.role, required this.people, required this.roles});

  final Json role;
  final List<Json> people;
  final List<Json> roles;

  @override
  State<_RoleMembersScreen> createState() => _RoleMembersScreenState();
}

class _RoleMembersScreenState extends State<_RoleMembersScreen> {
  late List<Json> _people = widget.people;
  final _picked = <String>{};
  bool _adding = false;
  bool _busy = false;

  String get _id => _s(widget.role, 'id');

  Future<void> _assign() async {
    setState(() => _busy = true);
    try {
      await context.api.post('/v1/roles/$_id/members', body: {'employeeIds': _picked.toList()});
      if (!mounted) return;
      toast(context, '${_picked.length} added to ${_s(widget.role, 'name')}');
      setState(() {
        _people = [for (final p in _people) _picked.contains(_s(p, 'id')) ? ({...p, 'roleId': _id}) : p];
        _picked.clear();
        _adding = false;
      });
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final members = _people.where((p) => _s(p, 'roleId') == _id).toList();
    final others = _people.where((p) => _s(p, 'roleId') != _id).toList();
    final roleName = {for (final r in widget.roles) _s(r, 'id'): _s(r, 'name')};
    return Scaffold(
      appBar: AppBar(title: Text(_s(widget.role, 'name'))),
      floatingActionButton: _adding
          ? FloatingActionButton.extended(onPressed: _picked.isEmpty || _busy ? null : _assign, icon: const Icon(Icons.check), label: Text(_busy ? 'Saving…' : 'Add ${_picked.length}'))
          : FloatingActionButton.extended(onPressed: others.isEmpty ? null : () => setState(() => _adding = true), icon: const Icon(Icons.person_add_alt_1), label: const Text('Add people')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
        if (_adding) ...[
          const SectionHeader('Choose people to give this role'),
          for (final p in others)
            AppCard(
              onTap: () => setState(() => _picked.contains(_s(p, 'id')) ? _picked.remove(_s(p, 'id')) : _picked.add(_s(p, 'id'))),
              child: Row(children: [
                Avatar(_s(p, 'name'), size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_s(p, 'name'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('Now ${roleName[_s(p, 'roleId')] ?? 'no role'}', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  ]),
                ),
                Checkbox(value: _picked.contains(_s(p, 'id')), onChanged: (_) => setState(() => _picked.contains(_s(p, 'id')) ? _picked.remove(_s(p, 'id')) : _picked.add(_s(p, 'id')))),
              ]),
            ),
        ] else ...[
          SectionHeader('In this role (${members.length})'),
          if (members.isEmpty) const EmptyState('No one has this role yet', icon: Icons.groups_outlined),
          for (final p in members)
            AppCard(
              child: Row(children: [
                Avatar(_s(p, 'name'), size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_s(p, 'name'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text([p['designation'], p['employeeCode']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · '), style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  ]),
                ),
              ]),
            ),
        ],
      ]),
    );
  }
}
