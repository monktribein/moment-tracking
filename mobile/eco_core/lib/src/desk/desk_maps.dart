import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../auth/session.dart';
import '../theme/eco_theme.dart';
import '../util/format.dart';
import '../widgets/eco_widgets.dart';
import '../widgets/loading.dart';
import 'desk_form.dart';
import 'desk_records.dart';
import 'desk_widgets.dart';

/// Maps of the work desk: who is on duty now, and one day's route.

LatLng? _point(Object? v) {
  if (v is! Map) return null;
  final lat = num.tryParse('${v['lat']}'), lng = num.tryParse('${v['lng']}');
  return lat == null || lng == null ? null : LatLng(lat.toDouble(), lng.toDouble());
}

MapOptions _options(List<LatLng> points, {double bottom = 40}) {
  if (points.length > 1 && points.any((p) => p != points.first)) {
    return MapOptions(initialCameraFit: CameraFit.coordinates(coordinates: points, padding: EdgeInsets.fromLTRB(40, 60, 40, bottom), maxZoom: 16));
  }
  return MapOptions(initialCenter: points.isEmpty ? const LatLng(22.6, 79.0) : points.first, initialZoom: points.isEmpty ? 4.3 : 15);
}

TileLayer _tiles() => TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.ecosor.app');

const _credit = Align(
  alignment: Alignment.topRight,
  child: Padding(padding: EdgeInsets.all(4), child: Text('© OpenStreetMap contributors', style: TextStyle(fontSize: 9, color: EcoColors.muted))),
);

Marker _pin(LatLng at, String label, Color color, {VoidCallback? onTap}) => Marker(
      point: at,
      width: 42,
      height: 42,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(blurRadius: 8, color: Color(0x44000000))]),
          child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
        ),
      ),
    );

/// Everyone on duty now, on a map with a pull-up list.
class DeskLiveScreen extends ConsumerStatefulWidget {
  const DeskLiveScreen({super.key});

  @override
  ConsumerState<DeskLiveScreen> createState() => _DeskLiveScreenState();
}

class _DeskLiveScreenState extends ConsumerState<DeskLiveScreen> {
  final _loader = GlobalKey<LoaderState<List<Json>>>();
  final _map = MapController();

  static Color _color(Json r) {
    if (_point(r) == null) return EcoColors.muted;
    if (r['live'] == true) return EcoColors.green;
    return (r['minutesAgo'] as num? ?? 999) <= 60 ? EcoColors.amber : EcoColors.red;
  }

  static String _seen(Json r) {
    if (_point(r) == null) return 'No location yet';
    final m = r['minutesAgo'] as num?;
    final ago = m == null ? '' : (m < 1 ? 'just now' : (m < 60 ? '${m.round()} min ago' : '${(m / 60).floor()} h ${(m % 60).round()} min ago'));
    return r['source'] == 'check_in' ? 'At the check-in place · $ago' : 'Seen $ago';
  }

  static String _initials(Object? name) => '$name'.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join();

  void _route(Json r) => context.openDesk<void>(DeskRouteScreen(title: '${r['name']} · today', attendanceId: '${r['attendanceId']}'));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Live staff'), actions: [IconButton(tooltip: 'Refresh', onPressed: () => _loader.currentState?.reload(), icon: const Icon(Icons.refresh))]),
      body: Loader<List<Json>>(
        key: _loader,
        skeleton: const MapSkeleton(),
        load: () async => [for (final r in (await ref.read(apiClientProvider).get('/v1/attendance/live') as List).whereType<Map>()) Json.from(r)],
        builder: (context, all, _) {
          final placed = all.where((r) => _point(r) != null).toList();
          final live = all.where((r) => r['live'] == true).length;
          return Stack(children: [
            FlutterMap(
              mapController: _map,
              options: _options([for (final r in placed) _point(r)!], bottom: 260),
              children: [_tiles(), MarkerLayer(markers: [for (final r in placed) _pin(_point(r)!, _initials(r['name']), _color(r), onTap: () => _route(r))]), _credit],
            ),
            DraggableScrollableSheet(
              initialChildSize: 0.38,
              minChildSize: 0.14,
              maxChildSize: 0.85,
              builder: (context, scroll) => Material(
                color: Colors.white,
                elevation: 10,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
                child: ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(8, 10, 8, 16), children: [
                  Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: EcoColors.border, borderRadius: BorderRadius.circular(4)))),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
                    child: Text(all.isEmpty ? 'Nobody is on duty right now' : '${all.length} on duty · $live live', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  ),
                  if (all.isEmpty) const Padding(padding: EdgeInsets.symmetric(horizontal: 10), child: Text('People appear here after they check in.', style: TextStyle(color: EcoColors.muted))),
                  for (final r in all)
                    ListTile(
                      leading: Stack(clipBehavior: Clip.none, children: [
                        DeskAvatar('${r['name']}', size: 42),
                        Positioned(right: -2, bottom: -2, child: Container(width: 14, height: 14, decoration: BoxDecoration(color: _color(r), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)))),
                      ]),
                      title: Text('${r['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(joinParts([words(r['role']), 'In ${inTime(r['checkInTime'])}', _seen(r)])),
                      trailing: _point(r) == null ? null : IconButton(tooltip: 'Show on map', icon: const Icon(Icons.my_location, size: 20, color: EcoColors.blue), onPressed: () => _map.move(_point(r)!, 16)),
                      onTap: () => _route(r),
                    ),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

/// One shift's route with distance and stops.
class DeskRouteScreen extends ConsumerWidget {
  const DeskRouteScreen({super.key, required this.title, required this.attendanceId});

  final String title;
  final String attendanceId;

  /// The first value found under [key] anywhere in the answer (the route is nested in the day).
  static Object? _find(Object? v, String key) {
    if (v is! Map) return null;
    if (v[key] != null) return v[key];
    for (final child in v.values) {
      final found = _find(child, key);
      if (found != null) return found;
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Loader<Json>(
        skeleton: const MapSkeleton(),
        load: () async => Json.from(await ref.read(apiClientProvider).get('/v1/attendance/$attendanceId/route') as Map),
        builder: (context, d, _) {
          final route = _find(d, 'route');
          final points = [if (route is List) for (final p in route) if (_point(p) != null) _point(p)!];
          final found = _find(d, 'visited') ?? _find(d, 'stops');
          final stops = [if (found is List) for (final s in found.whereType<Map>()) if (_point(s) != null) s];
          final km = _find(d, 'totalKm') ?? _find(d, 'distanceKm');
          final moving = _find(d, 'movingMinutes'), idle = _find(d, 'idleMinutes');
          String minutes(Object? v) => v is num ? hoursText(v).replaceFirst(' Hrs', ' h') : '—';
          return Column(children: [
            Expanded(
              child: points.isEmpty
                  ? const Center(child: SingleChildScrollView(child: EmptyView(text: 'No route recorded', hint: 'Route recording was off, or the phone had no GPS signal.', icon: Icons.location_off_outlined)))
                  : FlutterMap(options: _options(points), children: [
                      _tiles(),
                      PolylineLayer(polylines: [Polyline(points: points, strokeWidth: 5, color: EcoColors.blueBright)]),
                      MarkerLayer(markers: [
                        for (var i = 0; i < stops.length; i++) _pin(_point(stops[i])!, '${i + 1}', EcoColors.orange),
                        _pin(points.first, 'S', EcoColors.green),
                        _pin(points.last, 'E', EcoColors.red),
                      ]),
                      _credit,
                    ]),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: SummaryStrip(items: [
                  (label: 'Distance', value: km == null ? '—' : '$km km', color: EcoColors.blue),
                  (label: 'Moving', value: minutes(moving), color: EcoColors.green),
                  (label: 'Idle', value: minutes(idle), color: EcoColors.orange),
                  (label: 'Stops', value: '${stops.length}', color: EcoColors.violet),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }
}
