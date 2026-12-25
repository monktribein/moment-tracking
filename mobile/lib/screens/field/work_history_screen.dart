import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/route_day.dart';
import '../../models/team.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';
import 'field_route_screen.dart';

/// A month of attendance: days, hours and kilometres. Tap a day for its route on the map.
class WorkHistoryScreen extends StatelessWidget {
  const WorkHistoryScreen({super.key, required this.load, this.route, this.title = 'My attendance', this.today});

  final Future<WorkHistory> Function(String from, String to) load;

  /// Someone else's route; the signed-in person's own when left out.
  final Future<RouteDay> Function(String date)? route;
  final String title;
  final DateTime? today;

  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text(title)), body: WorkHistoryView(load: load, route: route, today: today));
}

class WorkHistoryView extends StatefulWidget {
  const WorkHistoryView({super.key, required this.load, this.route, this.today});

  final Future<WorkHistory> Function(String from, String to) load;
  final Future<RouteDay> Function(String date)? route;
  final DateTime? today;

  @override
  State<WorkHistoryView> createState() => _WorkHistoryViewState();
}

class _WorkHistoryViewState extends State<WorkHistoryView> {
  late final DateTime _now = widget.today ?? DateTime.now();
  late DateTime _month = DateTime(_now.year, _now.month);

  Future<WorkHistory> _load() {
    final day = DateFormat('yyyy-MM-dd');
    return widget.load(day.format(_month), day.format(DateTime(_month.year, _month.month + 1, 0)));
  }

  void _go(int by) => setState(() => _month = DateTime(_month.year, _month.month + by));

  @override
  Widget build(BuildContext context) {
    final latest = _month.year == _now.year && _month.month == _now.month;
    return Column(children: [
      Container(
        color: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(children: [
          IconButton(tooltip: 'Previous month', onPressed: () => _go(-1), icon: const Icon(Icons.chevron_left)),
          Expanded(child: Text(DateFormat('MMMM yyyy').format(_month), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
          IconButton(tooltip: 'Next month', onPressed: latest ? null : () => _go(1), icon: const Icon(Icons.chevron_right)),
        ]),
      ),
      const Divider(height: 1),
      Expanded(
        child: AppLoader<WorkHistory>(
          key: ValueKey(_month),
          load: _load,
          isEmpty: (h) => h.days.isEmpty,
          empty: const AppNotice(icon: Icons.event_busy_outlined, title: 'No attendance this month', text: 'Days with a check-in show here.'),
          builder: (context, h, _) => ListView(padding: const EdgeInsets.all(14), children: [
            AppStatRow([
              AppStat('Days present', '${h.daysPresent}', Icons.event_available_outlined, AppColors.success),
              AppStat('Hours', h.hours.toStringAsFixed(1), Icons.schedule, AppColors.primary),
              AppStat('Distance', '${h.km.toStringAsFixed(1)} km', Icons.route_outlined, AppColors.warning),
            ]),
            const SizedBox(height: 10),
            for (final d in h.days) _DayCard(d, onTap: () => _open(d)),
          ]),
        ),
      ),
    ]);
  }

  void _open(WorkDay d) {
    final day = DateTime.tryParse(d.date);
    if (day == null) return;
    Navigator.push<void>(context, MaterialPageRoute(builder: (_) => FieldRouteScreen(day: day, load: widget.route, title: widget.route == null ? 'My route' : 'Route')));
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard(this.day, {required this.onTap});

  final WorkDay day;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final date = DateTime.tryParse(day.date);
    String at(DateTime? t) => t == null ? '--:--' : DateFormat('h:mm a').format(t);
    final (label, color) = switch (day.status) {
      'present' => ('Present', AppColors.success),
      'half_day' => ('Half day', AppColors.warning),
      'absent' => ('Absent', AppColors.danger),
      _ => day.checkOut == null ? ('On duty', AppColors.info) : ('Present', AppColors.success),
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Container(
              width: 48,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(10)),
              child: Column(children: [
                Text(date == null ? '' : DateFormat('d').format(date), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: AppColors.primary)),
                Text(date == null ? '' : DateFormat('EEE').format(date), style: const TextStyle(fontSize: 11, color: AppColors.muted)),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${at(day.checkIn)} to ${at(day.checkOut)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text([if (day.minutes > 0) '${day.minutes ~/ 60} h ${day.minutes % 60} min', if (day.km != null) '${day.km!.toStringAsFixed(1)} km'].join(' · '), style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
              ]),
            ),
            AppTag(label, color),
            const Icon(Icons.chevron_right, color: AppColors.faint),
          ]),
        ),
      ),
    );
  }
}
