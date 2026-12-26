import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_service.dart';
import '../../api/team_api.dart';
import '../../models/lead.dart';
import '../../models/team.dart';
import '../../models/user.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';
import '../supervisor/lead_edit_screen.dart';

/// Editing, assigning and deleting a lead, shown on an open lead to the people the server lets do it.
class LeadManage extends StatefulWidget {
  const LeadManage({super.key, required this.lead, required this.session, required this.onSaved, required this.onDeleted});

  final Lead lead;
  final UserSession session;
  final ValueChanged<Lead> onSaved;
  final VoidCallback onDeleted;

  /// Lead executives and supervisors give leads to field agents.
  static bool canAssign(Lead lead, UserSession? me) => me != null && lead.id.isNotEmpty && lead.isPending && !lead.isCompleted && const {'lead_executive', 'field_supervisor'}.contains(me.role);

  /// A supervisor may correct any open lead of the district. (An agent updates theirs as a visit instead.)
  static bool canEdit(Lead lead, UserSession? me) => me != null && me.isSupervisor && lead.id.isNotEmpty && lead.isPending && !lead.isCompleted;

  /// Whoever added a lead may delete it while it is still open; a supervisor may delete any of the district.
  static bool canDelete(Lead lead, UserSession? me) => me != null && lead.id.isNotEmpty && lead.isPending && !lead.isCompleted && (me.isSupervisor || (lead.capturedById.isNotEmpty && lead.capturedById == me.id));

  @override
  State<LeadManage> createState() => _LeadManageState();
}

class _LeadManageState extends State<LeadManage> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() work) async {
    setState(() => _busy = true);
    try {
      await work();
    } catch (e) {
      if (mounted) appSnack(context, '$e', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _assign() async {
    final api = context.read<ApiService>();
    final picked = await showModalBottomSheet<({TeamMember? agent})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(heightFactor: 0.75, child: _AgentPicker(load: api.assignableAgents, current: widget.lead.assignedAgentId)),
    );
    if (picked == null) return;
    await _run(() async {
      final saved = await api.assignLead(widget.lead.id, picked.agent?.id);
      if (!mounted) return;
      appSnack(context, picked.agent == null ? 'Lead is not assigned to anyone now' : 'Assigned to ${picked.agent!.name}');
      widget.onSaved(saved);
    });
  }

  Future<void> _edit() async {
    final saved = await Navigator.push<Lead>(context, MaterialPageRoute(builder: (_) => LeadEditScreen(lead: widget.lead)));
    if (saved != null && mounted) widget.onSaved(saved);
  }

  Future<void> _delete() async {
    if (!await appConfirm(context, title: 'Delete this lead?', message: '${widget.lead.name} will be removed for everyone. This cannot be undone.', action: 'Delete', danger: true)) return;
    if (!mounted) return;
    await _run(() async {
      await context.read<ApiService>().deleteLead(widget.lead.id);
      if (!mounted) return;
      appSnack(context, 'Lead deleted');
      widget.onDeleted();
    });
  }

  @override
  Widget build(BuildContext context) {
    final lead = widget.lead;
    final assign = LeadManage.canAssign(lead, widget.session);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (assign)
        ElevatedButton.icon(onPressed: _busy ? null : _assign, icon: const Icon(Icons.person_add_alt_1, size: 18), label: Text(lead.assignedAgentId.isEmpty ? 'Assign to an agent' : 'Change agent')),
      if (LeadManage.canEdit(lead, widget.session)) ...[
        const SizedBox(height: 10),
        OutlinedButton.icon(onPressed: _busy ? null : _edit, icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Edit lead')),
      ],
      if (LeadManage.canDelete(lead, widget.session))
        TextButton.icon(onPressed: _busy ? null : _delete, style: TextButton.styleFrom(foregroundColor: AppColors.danger), icon: const Icon(Icons.delete_outline, size: 18), label: const Text('Delete lead')),
    ]);
  }
}

class _AgentPicker extends StatefulWidget {
  const _AgentPicker({required this.load, required this.current});

  final Future<List<TeamMember>> Function() load;
  final String current;

  @override
  State<_AgentPicker> createState() => _AgentPickerState();
}

class _AgentPickerState extends State<_AgentPicker> {
  String _search = '';

  @override
  Widget build(BuildContext context) => Column(children: [
        const Text('Give this lead to', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: SearchField(onSearch: (v) => setState(() => _search = v.toLowerCase()), decoration: const InputDecoration(hintText: 'Search agent', prefixIcon: Icon(Icons.search)))),
        Expanded(
          child: AppLoader<List<TeamMember>>(
            load: widget.load,
            isEmpty: (a) => a.isEmpty,
            empty: const AppNotice(icon: Icons.groups_outlined, title: 'No field agents in your district'),
            builder: (context, agents, _) => ListView(children: [
              for (final a in agents.where((a) => _search.isEmpty || '${a.name} ${a.phone}'.toLowerCase().contains(_search)))
                ListTile(
                  leading: CircleAvatar(backgroundColor: AppColors.primaryLight, child: Text(a.initials, style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary, fontSize: 13))),
                  title: Text(a.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${a.leadCount} lead${a.leadCount == 1 ? '' : 's'} · ${a.phone}'),
                  trailing: a.id == widget.current ? const Icon(Icons.check_circle, color: AppColors.success) : null,
                  onTap: a.id == widget.current ? null : () => Navigator.pop(context, (agent: a)),
                ),
              if (widget.current.isNotEmpty)
                ListTile(leading: const Icon(Icons.person_remove_outlined, color: AppColors.danger), title: const Text('Take it back from the agent', style: TextStyle(color: AppColors.danger)), onTap: () => Navigator.pop(context, (agent: null))),
            ]),
          ),
        ),
      ]);
}
