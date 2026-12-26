import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../api/api_service.dart';
import '../../models/route_day.dart';
import '../../theme/app_theme.dart';

/// The agent's own route for a day: the path on a map, where they stopped, and the day's numbers.
class FieldRouteScreen extends StatefulWidget {
  const FieldRouteScreen({super.key, this.today, this.day, this.load, this.title = 'My route'});

  /// The day to show first; today when left out.
  final DateTime? day;

  /// Another person's route, for supervisors; the signed-in agent's own when left out.
  final Future<RouteDay> Function(String date)? load;
  final String title;

  /// The day to open first. Tests set it; the app uses the phone's date.
  final DateTime? today;

  @override
  State<FieldRouteScreen> createState() => _FieldRouteScreenState();
}

class _FieldRouteScreenState extends State<FieldRouteScreen> {
  late final DateTime _today = DateUtils.dateOnly(widget.today ?? DateTime.now());
  late DateTime _day = widget.day == null ? _today : DateUtils.dateOnly(widget.day!);
  RouteDay? _data;
  String? _error;
  bool _loading = true;
  final _map = MapController();
  int _request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  String get _dayText => DateFormat('yyyy-MM-dd').format(_day);

  Future<void> _load() async {
    final mine = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await (widget.load ?? context.read<ApiService>().fieldRouteDay)(_dayText);
      if (!mounted || mine != _request) return;
      setState(() => _data = data);
    } catch (e) {
      if (!mounted || mine != _request) return;
      setState(() {
        _data = null;
        _error = '$e'.replaceFirst('Exception: ', '');
      });
    }
    if (mounted && mine == _request) setState(() => _loading = false);
  }

  void _go(int days) {
    final next = _day.add(Duration(days: days));
    if (next.isAfter(_today)) return;
    setState(() => _day = next);
    _load();
  }

  Future<void> _pick() async {
    final picked = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime(2024), lastDate: _today);
    if (picked == null) return;
    setState(() => _day = DateUtils.dateOnly(picked));
    _load();
  }

  String _hm(DateTime? t) => t == null ? '–' : DateFormat('h:mm a').format(t);

  String _span(int minutes) {
    if (minutes < 60) return '$minutes min';
    final h = minutes ~/ 60, m = minutes % 60;
    return m == 0 ? '$h h' : '$h h $m m';
  }

  String get _title => _day == _today ? 'Today' : (_day == _today.subtract(const Duration(days: 1)) ? 'Yesterday' : DateFormat('EEE, d MMM').format(_day));

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(children: [
            IconButton(tooltip: 'Previous day', onPressed: () => _go(-1), icon: const Icon(Icons.chevron_left)),
            Expanded(
              child: InkWell(
                onTap: _pick,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.calendar_today_outlined, size: 16, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Flexible(child: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                    const SizedBox(width: 6),
                    Flexible(child: Text(DateFormat('d MMM yyyy').format(_day), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 12.5))),
                  ]),
                ),
              ),
            ),
            IconButton(tooltip: 'Next day', onPressed: _day == _today ? null : () => _go(1), icon: const Icon(Icons.chevron_right)),
          ]),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loading && data == null
              ? const _RouteSkeleton()
              : _error != null
                  ? _Notice(icon: Icons.cloud_off, text: _error!, action: TextButton(onPressed: _load, child: const Text('Try again')))
                  : data == null || data.isEmpty
                      ? _Notice(icon: Icons.route_outlined, text: _day == _today && widget.load == null ? 'No route recorded yet today.\nCheck in to start recording your route.' : 'No route was recorded on this day.')
                      : _body(data),
        ),
      ]),
    );
  }

  Widget _body(RouteDay d) {
    final points = [for (final p in d.route) LatLng(p.lat, p.lng)];
    final start = points.first, end = points.last;
    return Column(children: [
      Expanded(
        flex: 5,
        child: Stack(children: [
          FlutterMap(
            mapController: _map,
            options: points.length > 1 && points.any((p) => p != start)
                ? MapOptions(initialCameraFit: CameraFit.coordinates(coordinates: points, padding: const EdgeInsets.all(48), maxZoom: 17))
                : MapOptions(initialCenter: start, initialZoom: 16),
            children: [
              TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.movementtracking.movement_tracking'),
              PolylineLayer(polylines: [Polyline(points: points, strokeWidth: 5, color: AppColors.primary, borderStrokeWidth: 2, borderColor: Colors.white)]),
              MarkerLayer(markers: [
                for (final (i, s) in d.stops.indexed) _pin(LatLng(s.lat, s.lng), '${i + 1}', AppColors.warning),
                _pin(start, 'S', AppColors.success),
                if (end != start) _pin(end, 'E', AppColors.danger),
              ]),
            ],
          ),
          const Align(alignment: Alignment.bottomRight, child: Padding(padding: EdgeInsets.all(4), child: Text('© OpenStreetMap contributors', style: TextStyle(fontSize: 9, color: AppColors.muted)))),
        ]),
      ),
      Expanded(
        flex: 6,
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 24), children: [
          Row(children: [
            _stat('Distance', '${d.totalKm.toStringAsFixed(1)} km', Icons.straighten, AppColors.primary),
            const SizedBox(width: 8),
            _stat('Moving', _span(d.movingMinutes), Icons.directions_walk, AppColors.success),
            const SizedBox(width: 8),
            _stat('Stopped', _span(d.idleMinutes), Icons.pause_circle_outline, AppColors.warning),
          ]),
          const SizedBox(height: 10),
          Text('${_hm(d.startedAt)} to ${_hm(d.endedAt)} · ${d.fixes} points recorded', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
          if (d.legs.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('Timeline', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            const SizedBox(height: 8),
            for (final (i, l) in d.legs.indexed) _leg(l, last: i == d.legs.length - 1),
          ],
        ]),
      ),
    ]);
  }

  Marker _pin(LatLng at, String label, Color color) => Marker(
        point: at,
        width: 34,
        height: 34,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5), boxShadow: const [BoxShadow(blurRadius: 6, color: Color(0x44000000))]),
          child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
        ),
      );

  Widget _stat(String label, String value, IconData icon, Color color) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(height: 6),
            OneLine(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
            OneLine(label, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          ]),
        ),
      );

  Widget _leg(RouteLeg l, {required bool last}) {
    final (icon, color, title) = switch (l.kind) {
      'stop' => (Icons.place, AppColors.warning, 'Stopped'),
      'gap' => (Icons.signal_cellular_connected_no_internet_0_bar, AppColors.faint, 'No signal'),
      _ => (Icons.directions_walk, AppColors.success, 'Travelled'),
    };
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 34,
          child: Column(children: [
            CircleAvatar(radius: 14, backgroundColor: color.withValues(alpha: 0.14), child: Icon(icon, size: 16, color: color)),
            if (!last) Expanded(child: Container(width: 2, color: AppColors.border)),
          ]),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.kind == 'move' && l.km > 0 ? '$title ${l.km.toStringAsFixed(1)} km' : title, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('${_hm(l.startedAt)} to ${_hm(l.endedAt)} · ${_span(l.minutes)}', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// The map and the figures of a day while they load.
class _RouteSkeleton extends StatelessWidget {
  const _RouteSkeleton();

  @override
  Widget build(BuildContext context) => const Skeleton(
        child: Column(children: [
          Expanded(flex: 5, child: SkeletonBox(radius: 0, height: double.infinity)),
          Expanded(
            flex: 6,
            child: Padding(
              padding: EdgeInsets.fromLTRB(14, 14, 14, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: SkeletonBox(height: 78, radius: 14)),
                  SizedBox(width: 8),
                  Expanded(child: SkeletonBox(height: 78, radius: 14)),
                  SizedBox(width: 8),
                  Expanded(child: SkeletonBox(height: 78, radius: 14)),
                ]),
                SizedBox(height: 16),
                SkeletonBox(width: 220, height: 11),
              ]),
            ),
          ),
        ]),
      );
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 54, color: AppColors.faint),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted, height: 1.4)),
            ?action,
          ]),
        ),
      );
}
