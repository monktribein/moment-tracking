import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api/api_service.dart';
import '../../api/team_api.dart';
import '../../models/lead.dart';
import '../../models/team.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';
import '../field/field_route_screen.dart';
import '../field/lead_details_sheet.dart';
import '../field/work_history_screen.dart';
import 'team_form_screen.dart';

/// One member of the team: their leads, attendance and route, and the changes a supervisor may make.
class TeamMemberScreen extends StatefulWidget {
  const TeamMemberScreen({super.key, required this.member});

  final TeamMember member;

  @override
  State<TeamMemberScreen> createState() => _TeamMemberScreenState();
}

class _TeamMemberScreenState extends State<TeamMemberScreen> {
  late TeamMember _member = widget.member;
  TeamMemberDetail? _detail;

  ApiService get _api => context.read<ApiService>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    try {
      final d = await _api.teamMember(_member.id);
      if (mounted) {
        setState(() {
          _detail = d;
          _member = d.member;
        });
      }
    } catch (e) {
      if (mounted) appSnack(context, '$e', error: true);
    }
  }

  Future<void> _run(Future<void> Function() work, String done) async {
    try {
      await work();
      if (!mounted) return;
      appSnack(context, done);
      await _refresh();
    } catch (e) {
      if (mounted) appSnack(context, '$e', error: true);
    }
  }

  Future<void> _do(String action) async {
    final m = _member;
    switch (action) {
      case 'edit':
        await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => TeamFormScreen(member: m)));
        await _refresh();
      case 'password':
        if (!await appConfirm(context, title: 'Reset password?', message: '${m.name} will be signed out and needs the new password to sign in.', action: 'Reset')) return;
        try {
          final password = await _api.resetTeamPassword(m.id);
          if (mounted) await _showPassword(password);
        } catch (e) {
          if (mounted) appSnack(context, '$e', error: true);
        }
      case 'status':
        if (m.active && !await appConfirm(context, title: 'Suspend ${m.name}?', message: 'They cannot sign in until you activate them again. Their leads stay.', action: 'Suspend', danger: true)) return;
        await _run(() => _api.saveTeamMember(m.id, {'status': m.active ? 'suspended' : 'active'}), m.active ? '${m.name} is suspended' : '${m.name} can sign in again');
      case 'delete':
        if (!await appConfirm(context, title: 'Remove ${m.name}?', message: 'Their account is deleted and cannot be brought back. The leads they added stay.', action: 'Remove', danger: true)) return;
        try {
          await _api.removeTeamMember(m.id);
          if (!mounted) return;
          appSnack(context, '${m.name} was removed');
          Navigator.pop(context);
        } catch (e) {
          if (mounted) appSnack(context, '$e', error: true);
        }
    }
  }

  Future<void> _showPassword(String password) => showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: const Text('New password'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            SelectableText(password, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: 3)),
            const SizedBox(height: 10),
            Text('Tell this to ${_member.name}. It is shown only once.', style: const TextStyle(color: AppColors.muted)),
          ]),
          actions: [
            TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: password)), child: const Text('Copy')),
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Done')),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final m = _member;
    final d = _detail;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(m.name, overflow: TextOverflow.ellipsis),
          actions: [
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: _do,
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('Edit details')),
                const PopupMenuItem(value: 'password', child: Text('Reset password')),
                PopupMenuItem(value: 'status', child: Text(m.active ? 'Suspend' : 'Activate')),
                const PopupMenuItem(value: 'delete', child: Text('Remove', style: TextStyle(color: AppColors.danger))),
              ],
            ),
          ],
        ),
        body: Column(children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
            child: Column(children: [
              Row(children: [
                CircleAvatar(radius: 26, backgroundColor: AppColors.primaryLight, child: Text(m.initials, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: AppColors.primary))),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text([m.roleName, if (m.employeeCode.isNotEmpty) m.employeeCode].join(' · '), style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(m.phone, style: const TextStyle(color: AppColors.muted)),
                  ]),
                ),
                AppTag(m.active ? 'Active' : 'Suspended', m.active ? AppColors.success : AppColors.danger),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: OutlinedButton.icon(onPressed: m.phone.isEmpty ? null : () => launchUrl(Uri(scheme: 'tel', path: m.phone)), icon: const Icon(Icons.phone, size: 18), label: const Text('Call'))),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => FieldRouteScreen(title: 'Route of ${m.name}', load: (date) => _api.teamMemberRoute(m.id, date)))),
                    icon: const Icon(Icons.route, size: 18),
                    label: const Text("Today's route"),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              AppStatRow([
                AppStat('Leads', d == null ? '–' : '${d.total}', Icons.assignment_outlined, AppColors.primary),
                AppStat('Pending', d == null ? '–' : '${d.pending}', Icons.hourglass_empty, AppColors.warning),
                AppStat('Converted', d == null ? '–' : '${d.converted}', Icons.verified_outlined, AppColors.success),
              ]),
            ]),
          ),
          const Material(color: Colors.white, child: TabBar(tabs: [Tab(text: 'Leads'), Tab(text: 'Attendance')])),
          Expanded(
            child: TabBarView(children: [
              _MemberLeads(id: m.id, onChanged: _refresh),
              WorkHistoryView(load: (from, to) => _api.teamMemberHistory(m.id, from, to), route: (date) => _api.teamMemberRoute(m.id, date)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _MemberLeads extends StatefulWidget {
  const _MemberLeads({required this.id, required this.onChanged});

  final String id;
  final VoidCallback onChanged;

  @override
  State<_MemberLeads> createState() => _MemberLeadsState();
}

class _MemberLeadsState extends State<_MemberLeads> with AutomaticKeepAliveClientMixin {
  final _loader = GlobalKey<AppLoaderState<TeamLeadsPage>>();
  int _pages = 1;

  @override
  bool get wantKeepAlive => true;

  Future<TeamLeadsPage> _load() async {
    final api = context.read<ApiService>();
    final items = <Lead>[];
    var total = 0;
    for (var p = 1; p <= _pages; p++) {
      final page = await api.teamMemberLeads(widget.id, page: p);
      items.addAll(page.items);
      total = page.total;
    }
    return (items: items, total: total);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AppLoader<TeamLeadsPage>(
      key: _loader,
      load: _load,
      isEmpty: (p) => p.items.isEmpty,
      empty: const AppNotice(icon: Icons.assignment_outlined, title: 'No leads yet', text: 'Leads they add show here.'),
      builder: (context, page, reload) => ListView(padding: const EdgeInsets.all(12), children: [
        for (final lead in page.items)
          Card(
            child: ListTile(
              title: Text(lead.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text([formatLeadDate(lead.capturedAt), if (lead.assignedAgentName.isNotEmpty) 'With ${lead.assignedAgentName}'].join('\n')),
              trailing: AppTag(lead.isCompleted && lead.isPending ? 'Completed' : '${lead.status[0].toUpperCase()}${lead.status.substring(1)}', lead.isCompleted && lead.isPending ? AppColors.success : leadStatusColor(lead.status)),
              onTap: () => showLeadDetails(context, lead, onChanged: () {
                reload();
                widget.onChanged();
              }),
            ),
          ),
        if (page.items.length < page.total)
          TextButton(
            onPressed: () {
              _pages++;
              reload();
            },
            child: Text('Show more (${page.items.length} of ${page.total})'),
          ),
      ]),
    );
  }
}
