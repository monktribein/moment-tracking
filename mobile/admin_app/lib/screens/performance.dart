import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';

const _targetFields = {
  'units': 'targetUnits',
  'amount': 'targetAmount',
  'visits': 'targetVisits',
  'leads': 'targetLeads',
  'calls': 'targetCalls',
  'jobs': 'targetJobs',
  'attendance': 'targetAttendance',
};

const _metricLabels = {
  'units': 'Units',
  'amount': 'Sales',
  'visits': 'Visits',
  'leads': 'Leads',
  'calls': 'Calls',
  'jobs': 'Jobs',
  'attendance': 'Days present',
};

/// Every employee's last 7 days against target, worst first. Read-only.
class PerformanceScreen extends StatelessWidget {
  const PerformanceScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Weekly performance')),
        body: Loader<Json>(
          load: () => context.api.getMap('/v1/performance/weekly'),
          builder: (context, d, reload) {
            final rows = (d['rows'] as List? ?? const []).whereType<Map>().toList();
            final low = (d['lowCount'] as num?)?.toInt() ?? 0;
            final noTarget = (d['noTargetCount'] as num?)?.toInt() ?? 0;
            if (rows.isEmpty) return ListView(children: const [EmptyState('No employees yet', icon: Icons.groups_outlined)]);
            return ListView(padding: const EdgeInsets.all(16), children: [
              Text('${day(d['from'])} to ${day(d['to'])}', style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: _Figure('Below ${d['threshold'] ?? 50}%', '$low', low > 0 ? AppColors.red : AppColors.green)),
                const SizedBox(width: 10),
                Expanded(child: _Figure('No target set', '$noTarget', noTarget > 0 ? AppColors.amber : AppColors.green)),
                const SizedBox(width: 10),
                Expanded(child: _Figure('People', '${rows.length}', AppColors.primary)),
              ]),
              const SizedBox(height: 14),
              const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Tap a person to set this month\'s target.', style: TextStyle(color: AppColors.muted, fontSize: 12.5))),
              for (final r in rows) _PersonCard(r, month: '${d['to']}'.length >= 7 ? '${d['to']}'.substring(0, 7) : isoMonth(DateTime.now()), onSaved: reload),
            ]);
          },
        ),
      );
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value, this.color);

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          OneLine(label, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        ]),
      );
}

class _PersonCard extends StatelessWidget {
  const _PersonCard(this.row, {required this.month, required this.onSaved});

  final Map row;
  final String month;
  final Future<void> Function() onSaved;

  @override
  Widget build(BuildContext context) {
    final pct = (row['pct'] as num?)?.toInt();
    final isLow = row['low'] == true;
    final color = pct == null ? AppColors.muted : (isLow ? AppColors.red : (pct >= 100 ? AppColors.green : AppColors.amber));
    final results = (row['results'] as List? ?? const []).whereType<Map>().toList();
    final process = row['process'] is Map ? row['process'] as Map : const {};
    return AppCard(
      onTap: () async {
        final saved = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => TargetSheet(row: row, month: month));
        if (saved == true) await onSaved();
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Avatar('${row['employeeName']}', color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${row['employeeName']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('${row['roleName'] ?? words(row['role'])}', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(30)),
            child: Text(pct == null ? 'No target' : '$pct%', style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12.5)),
          ),
        ]),
        for (final m in results)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(_metricLabels['${m['metric']}'] ?? words(m['metric']), style: const TextStyle(fontSize: 12.5, color: AppColors.muted))),
                Text('${number(m['actual'])} / ${number(m['target'])}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(value: (((m['pct'] as num?) ?? 0) / 100).clamp(0, 1).toDouble(), minHeight: 8, backgroundColor: AppColors.bg, color: color),
              ),
            ]),
          ),
        if (process.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '${process['daysPresent'] ?? 0} days present · ${process['visitsDone'] ?? 0} visits · ${process['calls'] ?? 0} calls · ${process['leaveDays'] ?? 0} on leave',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ),
      ]),
    );
  }
}


/// This month's target for one person: only the figures their role is measured on.
class TargetSheet extends StatefulWidget {
  const TargetSheet({super.key, required this.row, required this.month});

  final Map row;
  final String month;

  @override
  State<TargetSheet> createState() => _TargetSheetState();
}

class _TargetSheetState extends State<TargetSheet> {
  late final List<String> _metrics = [for (final m in (widget.row['metrics'] as List? ?? const [])) '$m'].where(_targetFields.containsKey).toList();
  late final Map<String, TextEditingController> _c = {
    for (final m in _metrics)
      m: TextEditingController(text: () {
        final v = (widget.row['monthlyTarget'] is Map ? (widget.row['monthlyTarget'] as Map)[m] : null) as num?;
        return v == null || v == 0 ? '' : (v == v.roundToDouble() ? '${v.toInt()}' : '$v');
      }()),
  };
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final body = <String, Object?>{'month': widget.month, 'employeeId': widget.row['employeeId']};
    for (final m in _metrics) {
      final t = _c[m]!.text.trim();
      if (t.isEmpty) continue;
      final n = num.tryParse(t);
      if (n == null || n < 0) {
        setState(() => _error = 'Enter a number (0 or more) for ${_metricLabels[m] ?? m}.');
        return;
      }
      body[_targetFields[m]!] = n;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.api.post('/v1/performance/targets', body: body);
      if (mounted) {
        toast(context, 'Target saved');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Target for ${widget.row['employeeName']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          Text('${monthName(widget.month)} · ${widget.row['roleName'] ?? ''}', style: const TextStyle(color: AppColors.muted)),
          const SizedBox(height: 14),
          if (_metrics.isEmpty) const Text('This role is not measured on any target.'),
          for (final m in _metrics)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextField(controller: _c[m], keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: _metricLabels[m] ?? words(m), helperText: 'For the month')),
            ),
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: AppColors.red, fontSize: 13))),
          if (_metrics.isNotEmpty) FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save target')),
        ]),
      ),
    );
  }
}
