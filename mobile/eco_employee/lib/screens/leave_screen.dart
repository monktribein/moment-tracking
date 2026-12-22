import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const leaveTypes = {'casual': 'Casual leave', 'sick': 'Sick leave', 'earned': 'Earned leave', 'unpaid': 'Unpaid leave', 'other': 'Other'};

/// One line of the "Leave Updates" section of the Leave screen.
class LeaveUpdate {
  const LeaveUpdate({required this.title, required this.message, required this.status, required this.time, this.notificationId, this.unread = false});

  final String title;
  final String message;

  /// pending (application submitted), approved or rejected.
  final String status;

  /// When it happened (ISO text from the server), for ordering and display.
  final String? time;

  /// The notification behind it, for approved/rejected updates; null for a submitted application.
  final String? notificationId;
  final bool unread;
}

const _leaveNotificationEvents = {'leave_approved': 'approved', 'leave_rejected': 'rejected'};

/// The Leave Updates section, newest first: each pending application ("Leave application
/// submitted", from GET /v1/leaves) and each approved/rejected notice (the leave notifications
/// of GET /v1/notifications). Other notifications are left out; they stay in Notifications.
List<LeaveUpdate> leaveUpdates(List<Map<String, dynamic>> leaves, List<Map<String, dynamic>> notifications, {int limit = 10}) {
  final updates = <LeaveUpdate>[];
  for (final l in leaves) {
    if (l['status'] != 'pending') continue;
    final type = leaveTypes[l['leaveType']] ?? words(l['leaveType']);
    final dates = l['fromDate'] == l['toDate'] ? inDate(l['fromDate']) : '${inDate(l['fromDate'])} – ${inDate(l['toDate'])}';
    updates.add(LeaveUpdate(title: 'Leave application submitted', message: '$type · $dates', status: 'pending', time: l['createdAt']?.toString()));
  }
  for (final n in notifications) {
    final status = _leaveNotificationEvents['${n['event']}'];
    if (status == null) continue;
    updates.add(LeaveUpdate(
      title: '${n['title'] ?? ''}',
      message: '${n['body'] ?? ''}',
      status: status,
      time: n['createdAt']?.toString(),
      notificationId: n['id']?.toString(),
      unread: n['isRead'] != true,
    ));
  }
  // Stable sort, newest first; an entry without a readable time goes last.
  final indexed = updates.asMap().entries.toList()
    ..sort((a, b) {
      final ta = DateTime.tryParse(a.value.time ?? '');
      final tb = DateTime.tryParse(b.value.time ?? '');
      if (ta == null && tb == null) return a.key.compareTo(b.key);
      if (ta == null) return 1;
      if (tb == null) return -1;
      final c = tb.compareTo(ta);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  return [for (final e in indexed.take(limit)) e.value];
}

/// Leave history and upcoming holidays.
class LeaveScreen extends ConsumerStatefulWidget {
  const LeaveScreen({super.key});

  @override
  ConsumerState<LeaveScreen> createState() => _LeaveScreenState();
}

class _LeaveScreenState extends ConsumerState<LeaveScreen> {
  final key = GlobalKey<LoaderState<Map<String, dynamic>>>();

  @override
  Widget build(BuildContext context) {
    final api = ref.read(apiClientProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('My leave')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: EcoColors.orange,
        foregroundColor: Colors.white,
        onPressed: () async {
          await context.push('/leaves/new');
          await key.currentState?.reload();
        },
        icon: const Icon(Icons.add),
        label: const Text('Apply for leave'),
      ),
      body: Loader<Map<String, dynamic>>(
        key: key,
        load: () async => {
          'leaves': await api.page('/v1/leaves', query: {'limit': 50, 'sort': 'fromDate'}),
          'holidays': await api.get('/v1/holidays', query: {'year': DateTime.now().year.toString()}),
          // The same call the Notifications screen makes. If it fails, the Leave screen still works
          // and the Leave Updates section simply shows only the submitted applications.
          'notifications': await api.page('/v1/notifications', query: {'limit': 50}).then((p) => p.items, onError: (_) => <Map<String, dynamic>>[]),
        },
        builder: (context, d, reload) {
          final leaves = (d['leaves'] as Paged).items;
          final today = todayIst();
          final holidays = ((d['holidays'] as List?) ?? []).cast<Map>().where((h) => '${h['holidayDate']}'.compareTo(today) >= 0).toList();
          final updates = leaveUpdates(leaves, ((d['notifications'] as List?) ?? const []).cast<Map<String, dynamic>>());
          return ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 90), children: [
            if (updates.isNotEmpty) ...[
              const SectionTitle('Leave Updates'),
              for (final u in updates) _LeaveUpdateCard(update: u, onOpen: () async {
                // Same call as tapping an unread notification in Notifications.
                if (await runSubmit(context, () => api.post('/v1/notifications/${u.notificationId}/read'))) await reload();
              }),
              const SectionTitle('My leave'),
            ],
            if (leaves.isEmpty) const EmptyView(text: 'No leave applied yet', icon: Icons.beach_access_outlined),
            for (final l in leaves)
              EcoCard(
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(leaveTypes[l['leaveType']] ?? words(l['leaveType']), style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(l['fromDate'] == l['toDate'] ? inDate(l['fromDate']) : '${inDate(l['fromDate'])} – ${inDate(l['toDate'])}', style: const TextStyle(color: EcoColors.muted)),
                      if (l['decisionNote'] != null) Text('${l['decisionNote']}', style: const TextStyle(fontSize: 12)),
                      if (l['lastMessage'] != null) Text('Message: ${l['lastMessage']}', style: const TextStyle(fontSize: 12, color: EcoColors.blue)),
                    ]),
                  ),
                  StatusChip('${l['status']}'),
                ]),
              ),
            if (holidays.isNotEmpty) ...[
              const SectionTitle('Upcoming holidays'),
              for (final h in holidays)
                ListTile(leading: const Icon(Icons.celebration_outlined, color: EcoColors.orange), title: Text('${h['name']}'), trailing: Text(inDate(h['holidayDate']))),
            ],
          ]);
        },
      ),
    );
  }
}

class NewLeaveScreen extends ConsumerStatefulWidget {
  const NewLeaveScreen({super.key});

  @override
  ConsumerState<NewLeaveScreen> createState() => _NewLeaveScreenState();
}

class _NewLeaveScreenState extends ConsumerState<NewLeaveScreen> {
  final _reason = TextEditingController();
  String _type = 'casual';
  DateTimeRange? _range;
  bool _busy = false;

  Future<void> _submit() async {
    if (_range == null) {
      showSnack(context, 'Choose the dates', error: true);
      return;
    }
    setState(() => _busy = true);
    final ok = await runSubmit(context, () async {
      await ref.read(apiClientProvider).post('/v1/leaves', body: {
        'fromDate': apiDay(_range!.start),
        'toDate': apiDay(_range!.end),
        'leaveType': _type,
        if (_reason.text.trim().isNotEmpty) 'reason': _reason.text.trim(),
      });
    }, success: 'Leave applied. Your manager or HR will approve it.');
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Apply for leave')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        DropdownButtonFormField<String>(
          value: _type,
          decoration: const InputDecoration(labelText: 'Leave type'),
          items: [for (final e in leaveTypes.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => _type = v ?? _type),
        ),
        const SizedBox(height: 14),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.date_range, color: EcoColors.blue),
          title: const Text('Dates'),
          subtitle: Text(_range == null ? 'Choose' : '${inDate(apiDay(_range!.start))} – ${inDate(apiDay(_range!.end))}'),
          onTap: () async {
            final now = DateTime.now();
            // Sick leave can be applied for days already passed.
            final r = await showDateRangePicker(context: context, firstDate: _type == 'sick' ? now.subtract(const Duration(days: 30)) : now, lastDate: now.add(const Duration(days: 365)));
            if (r != null) setState(() => _range = r);
          },
        ),
        TextField(controller: _reason, maxLength: 500, maxLines: 3, decoration: const InputDecoration(labelText: 'Reason')),
        const SizedBox(height: 16),
        ElevatedButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Sending…' : 'Apply')),
      ]),
    );
  }
}

/// One entry of Leave Updates: an icon for the outcome, the title and message, when it happened,
/// and the status. An unread approved/rejected notice is highlighted and marks itself read when tapped.
class _LeaveUpdateCard extends StatelessWidget {
  const _LeaveUpdateCard({required this.update, required this.onOpen});

  final LeaveUpdate update;
  final Future<void> Function() onOpen;

  @override
  Widget build(BuildContext context) {
    final u = update;
    final color = StatusChip.colorOf(u.status);
    final icon = switch (u.status) {
      'approved' => Icons.check_circle,
      'rejected' => Icons.cancel,
      _ => Icons.hourglass_top,
    };
    final canMarkRead = u.unread && u.notificationId != null;
    return EcoCard(
      color: u.unread ? const Color(0xFFF2F6FF) : null,
      onTap: canMarkRead ? onOpen : null,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(u.title, style: TextStyle(fontWeight: u.unread ? FontWeight.w800 : FontWeight.w700)),
            if (u.message.isNotEmpty) Text(u.message),
            if (u.time != null) Text(inDateTime(u.time), style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          StatusChip(u.status),
          if (u.unread) Container(key: const ValueKey('leave-update-unread'), margin: const EdgeInsets.only(top: 8), width: 9, height: 9, decoration: const BoxDecoration(color: EcoColors.orange, shape: BoxShape.circle)),
        ]),
      ]),
    );
  }
}
