import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../api/api_service.dart';
import '../../api/team_api.dart';
import '../../models/team.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';
import 'team_form_screen.dart';
import 'team_live_screen.dart';
import 'team_member_screen.dart';

typedef _Team = ({TeamSummary summary, List<TeamMember> members, Map<String, WorkDay> today});

/// A supervisor's district: how it stands today and everyone who works in it.
class TeamScreen extends StatefulWidget {
  const TeamScreen({super.key, this.onOpenLeads});

  final VoidCallback? onOpenLeads;

  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  final _loader = GlobalKey<AppLoaderState<_Team>>();
  String _search = '';
  String _show = 'all';

  Future<_Team> _load() async {
    final api = context.read<ApiService>();
    // One after the other in type, at the same time on the wire.
    final summary = api.teamSummary();
    final members = api.teamMembers();
    final today = api.teamToday().catchError((_) => <String, WorkDay>{});
    final all = await Future.wait([summary, members, today]);
    return (summary: all[0] as TeamSummary, members: all[1] as List<TeamMember>, today: all[2] as Map<String, WorkDay>);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => screen));
    _loader.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('My Team'),
          actions: [
            IconButton(tooltip: 'Live map', icon: const Icon(Icons.map_outlined), onPressed: () => _open(const TeamLiveScreen())),
            IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => _loader.currentState?.reload()),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(heroTag: 'team-add', onPressed: () => _open(const TeamFormScreen()), icon: const Icon(Icons.person_add_alt_1), label: const Text('Add member')),
        body: AppLoader<_Team>(key: _loader, load: _load, builder: (context, t, _) => _body(t)),
      );

  bool _onDuty(WorkDay? d) => d?.checkIn != null && d?.checkOut == null;

  Widget _body(_Team t) {
    final duty = t.members.where((m) => _onDuty(t.today[m.id])).length;
    final away = t.members.where((m) => m.active && t.today[m.id]?.checkIn == null).length;
    final text = _search.toLowerCase();
    final shown = t.members
        .where((m) => switch (_show) {
              'duty' => _onDuty(t.today[m.id]),
              'away' => m.active && t.today[m.id]?.checkIn == null,
              'suspended' => !m.active,
              _ => true,
            })
        .where((m) => text.isEmpty || '${m.name} ${m.phone} ${m.employeeCode}'.toLowerCase().contains(text))
        .toList();
    return ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 96), children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(gradient: const LinearGradient(colors: [AppColors.primaryDark, AppColors.primary]), borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.summary.district.isEmpty ? 'Your district' : t.summary.district, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 19)),
              const SizedBox(height: 3),
              Text('$duty of ${t.summary.agents} on duty now', style: const TextStyle(color: Colors.white70)),
            ]),
          ),
          FilledButton.tonalIcon(onPressed: () => _open(const TeamLiveScreen()), icon: const Icon(Icons.my_location, size: 18), label: const Text('Live map')),
        ]),
      ),
      const SizedBox(height: 10),
      AppStatRow([
        AppStat('All leads', '${t.summary.total}', Icons.assignment_outlined, AppColors.primary, onTap: widget.onOpenLeads),
        AppStat('Pending', '${t.summary.pending}', Icons.hourglass_empty, AppColors.warning, onTap: widget.onOpenLeads),
        AppStat('Converted', '${t.summary.converted}', Icons.verified_outlined, AppColors.success, onTap: widget.onOpenLeads),
      ]),
      const SizedBox(height: 14),
      SearchField(onSearch: (v) => setState(() => _search = v), decoration: const InputDecoration(hintText: 'Search name, mobile or code', prefixIcon: Icon(Icons.search))),
      const SizedBox(height: 8),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final (key, label) in [('all', 'Everyone ${t.members.length}'), ('duty', 'On duty $duty'), ('away', 'Not checked in $away'), ('suspended', 'Suspended')])
            Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(label), showCheckmark: false, selected: _show == key, onSelected: (_) => setState(() => _show = key))),
        ]),
      ),
      const SizedBox(height: 6),
      if (shown.isEmpty)
        AppNotice(icon: Icons.groups_outlined, title: t.members.isEmpty ? 'No one in your team yet' : 'No one matches', text: t.members.isEmpty ? 'Add your first field agent with the button below.' : 'Try another name or filter.')
      else
        for (final m in shown) _MemberCard(m, t.today[m.id], onTap: () => _open(TeamMemberScreen(member: m))),
    ]);
  }
}

class _MemberCard extends StatelessWidget {
  const _MemberCard(this.member, this.today, {required this.onTap});

  final TeamMember member;
  final WorkDay? today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = today;
    final (label, color) = !member.active
        ? ('Suspended', AppColors.danger)
        : d?.checkIn == null
            ? ('Not in', AppColors.muted)
            : d?.checkOut == null
                ? ('On duty', AppColors.success)
                : ('Done', AppColors.primary);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            CircleAvatar(radius: 22, backgroundColor: AppColors.primaryLight, child: Text(member.initials, style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(member.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 2),
                Text([member.roleName, '${member.leadCount} lead${member.leadCount == 1 ? '' : 's'}', if (d?.checkIn != null) 'In ${DateFormat('h:mm a').format(d!.checkIn!)}'].join(' · '),
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
              ]),
            ),
            const SizedBox(width: 8),
            AppTag(label, color),
            const Icon(Icons.chevron_right, color: AppColors.faint),
          ]),
        ),
      ),
    );
  }
}
