import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';

LatLng? pointOf(Object? v) {
  if (v is! Map) return null;
  final lat = num.tryParse('${v['lat']}'), lng = num.tryParse('${v['lng']}');
  if (lat != null && lng != null) return LatLng(lat.toDouble(), lng.toDouble());
  return pointOf(v['latest'] ?? v['point'] ?? v['coords']);
}

/// The first value found under [key] anywhere in a nested response.
Object? findKey(Object? v, String key) {
  if (v is Map) {
    if (v[key] != null) return v[key];
    for (final child in v.values) {
      final found = findKey(child, key);
      if (found != null) return found;
    }
  }
  return null;
}

Widget _tiles() => TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.movementtracking.admin_app');

const _credit = Align(
  alignment: Alignment.topRight,
  child: Padding(padding: EdgeInsets.all(4), child: Text('© OpenStreetMap contributors', style: TextStyle(fontSize: 9, color: AppColors.muted))),
);

MapOptions _options(List<LatLng> points) {
  if (points.length > 1 && points.any((p) => p != points.first)) {
    return MapOptions(initialCameraFit: CameraFit.coordinates(coordinates: points, padding: const EdgeInsets.fromLTRB(40, 60, 40, 220), maxZoom: 16));
  }
  return MapOptions(initialCenter: points.isEmpty ? const LatLng(22.6, 79.0) : points.first, initialZoom: points.isEmpty ? 4.3 : 15);
}

Marker _pin(LatLng at, String label, Color color, {VoidCallback? onTap}) => Marker(
      point: at,
      width: 46,
      height: 46,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(blurRadius: 8, color: Color(0x44000000))]),
          child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
        ),
      ),
    );

/// How fresh a person's last location is, for the pin colour and the radar chips.
enum Freshness {
  live('Live', AppColors.green),
  stale('Stale', AppColors.amber),
  lost('No signal', AppColors.red),
  none('No location', AppColors.muted);

  const Freshness(this.label, this.color);

  final String label;
  final Color color;

  /// Live up to 5 minutes, stale up to 20, then no signal.
  static Freshness of(Json r, bool located) {
    if (!located) return none;
    final m = r['minutesAgo'];
    if (m is! num) return live;
    return m <= 5 ? live : (m <= 20 ? stale : lost);
  }
}

/// Everyone on duty now, on a map with a pull-up list, like a dispatch radar.
class LiveMapScreen extends StatefulWidget {
  const LiveMapScreen({super.key, required this.title, required this.path, this.onOpen});

  final String title;
  final String path;
  final void Function(BuildContext context, Json person)? onOpen;

  static String nameOf(Json r) => '${r['agentName'] ?? r['employeeName'] ?? r['name'] ?? 'Staff'}';

  @override
  State<LiveMapScreen> createState() => _LiveMapScreenState();
}

class _LiveMapScreenState extends State<LiveMapScreen> {
  final _key = GlobalKey<LoaderState<List<Json>>>();
  final _map = MapController();
  Freshness? _only;

  String _ago(Json r) {
    final m = r['minutesAgo'];
    if (m is num) return m < 1 ? 'just now' : '${m.round()} min ago';
    final at = findKey(r, 'recordedAt') ?? findKey(r, 'at');
    return at == null ? '' : dateTime(at);
  }

  Widget _chip(Freshness f, int count) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: FilterChip(
          avatar: CircleAvatar(radius: 5, backgroundColor: f.color),
          label: Text('${f.label} $count'),
          selected: _only == f,
          showCheckmark: false,
          backgroundColor: Colors.white,
          selectedColor: f.color.withValues(alpha: 0.18),
          onSelected: count == 0 ? null : (v) => setState(() => _only = v ? f : null),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title), actions: [IconButton(tooltip: 'Refresh', onPressed: () => _key.currentState?.reload(), icon: const Icon(Icons.refresh))]),
      body: Loader<List<Json>>(
        key: _key,
        skeleton: const Skeleton(child: SkeletonBox(height: double.infinity, radius: 0)),
        load: () => context.api.getList(widget.path),
        builder: (context, all, _) {
          final tagged = [
            for (final r in all) (r, pointOf(r), Freshness.of(r, pointOf(r) != null)),
          ];
          int count(Freshness f) => tagged.where((t) => t.$3 == f).length;
          final shown = tagged.where((t) => _only == null || t.$3 == _only).toList();
          final located = [for (final t in shown) if (t.$2 != null) t];
          return Stack(children: [
            FlutterMap(
              mapController: _map,
              options: _options([for (final t in located) t.$2!]),
              children: [
                _tiles(),
                MarkerLayer(markers: [for (final t in located) _pin(t.$2!, initials(LiveMapScreen.nameOf(t.$1)), t.$3.color, onTap: widget.onOpen == null ? null : () => widget.onOpen!(context, t.$1))]),
                _credit,
              ],
            ),
            if (all.isNotEmpty)
              Positioned(
                top: 8,
                left: 0,
                right: 0,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(children: [for (final f in Freshness.values) if (count(f) > 0) _chip(f, count(f))]),
                ),
              ),
            DraggableScrollableSheet(
              initialChildSize: 0.28,
              minChildSize: 0.12,
              maxChildSize: 0.75,
              builder: (context, scroll) => Material(
                color: Colors.white,
                elevation: 10,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                child: ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(8, 10, 8, 16), children: [
                  Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(4)))),
                  Padding(padding: const EdgeInsets.all(10), child: Text(all.isEmpty ? 'Nobody is on duty right now' : '${shown.length} of ${all.length} on duty', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                  for (final t in shown)
                    ListTile(
                      leading: Stack(clipBehavior: Clip.none, children: [
                        Avatar(LiveMapScreen.nameOf(t.$1), size: 40),
                        Positioned(right: -2, bottom: -2, child: Container(width: 14, height: 14, decoration: BoxDecoration(color: t.$3.color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)))),
                      ]),
                      title: Text(LiveMapScreen.nameOf(t.$1), style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(t.$2 == null ? 'No location yet' : _ago(t.$1)),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (t.$2 != null) IconButton(tooltip: 'Show on map', icon: const Icon(Icons.my_location, size: 20), onPressed: () => _map.move(t.$2!, 16)),
                        if (widget.onOpen != null) const Icon(Icons.chevron_right),
                      ]),
                      onTap: widget.onOpen != null ? () => widget.onOpen!(context, t.$1) : (t.$2 == null ? null : () => _map.move(t.$2!, 16)),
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

/// A day's or a shift's route with distance, moving time and stops.
class RouteMapScreen extends StatelessWidget {
  const RouteMapScreen({super.key, required this.title, required this.load});

  final String title;
  final Future<Json> Function(Api api) load;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Loader<Json>(
          skeleton: const Skeleton(
            child: Column(children: [
              Expanded(child: SkeletonBox(height: double.infinity, radius: 0)),
              Padding(padding: EdgeInsets.all(12), child: SafeArea(top: false, child: SkeletonBox(height: 66, radius: 18))),
            ]),
          ),
          load: () => load(context.api),
          builder: (context, data, _) {
            final route = findKey(data, 'route');
            final points = [
              if (route is List)
                for (final p in route)
                  if (pointOf(p) != null) pointOf(p)!,
            ];
            final visited = findKey(data, 'visited') ?? findKey(data, 'stops');
            final stops = [
              if (visited is List)
                for (final s in visited.whereType<Map>()) Json.from(s),
            ];
            final km = findKey(data, 'totalKm') ?? findKey(data, 'distanceKm');
            final moving = findKey(data, 'movingMinutes');
            final idle = findKey(data, 'idleMinutes');
            Widget stat(String label, String value) => Expanded(
                  child: Column(children: [
                    Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                  ]),
                );
            return Column(children: [
              Expanded(
                child: points.isEmpty
                    ? const SingleChildScrollView(child: EmptyState('No GPS route recorded', icon: Icons.location_off_outlined))
                    : FlutterMap(
                        options: _options(points),
                        children: [
                          _tiles(),
                          PolylineLayer(polylines: [Polyline(points: points, strokeWidth: 5, color: AppColors.primary)]),
                          MarkerLayer(markers: [
                            for (var i = 0; i < stops.length; i++)
                              if (pointOf(stops[i]) != null) _pin(pointOf(stops[i])!, '${i + 1}', AppColors.amber),
                            _pin(points.first, 'S', AppColors.green),
                            _pin(points.last, 'E', AppColors.red),
                          ]),
                          _credit,
                        ],
                      ),
              ),
              SafeArea(
                top: false,
                child: AppCard(
                  margin: const EdgeInsets.all(12),
                  child: Row(children: [
                    stat('Distance', km == null ? '—' : '$km km'),
                    stat('Moving', moving == null ? '—' : minutes(moving)),
                    stat('Idle', idle == null ? '—' : minutes(idle)),
                    stat('Stops', '${stops.length}'),
                  ]),
                ),
              ),
            ]);
          },
        ),
      );
}
