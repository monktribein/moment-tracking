import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../api/api_service.dart';
import '../../api/team_api.dart';
import '../../models/team.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';

/// Where everyone in the district was last seen today, refreshed every 30 seconds.
class TeamLiveScreen extends StatefulWidget {
  const TeamLiveScreen({super.key});

  @override
  State<TeamLiveScreen> createState() => _TeamLiveScreenState();
}

class _TeamLiveScreenState extends State<TeamLiveScreen> {
  final _loader = GlobalKey<AppLoaderState<List<TeamPosition>>>();
  final _map = MapController();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _loader.currentState?.reload());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static Color _color(TeamPosition p) => p.isLive ? AppColors.success : (p.minutesAgo < 60 ? AppColors.warning : AppColors.danger);

  static String _seen(int m) => m < 1 ? 'Just now' : (m < 60 ? '$m min ago' : '${m ~/ 60} h ${m % 60} min ago');

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Live map'), actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => _loader.currentState?.reload())]),
        body: AppLoader<List<TeamPosition>>(
          key: _loader,
          load: () => context.read<ApiService>().teamLive(),
          isEmpty: (p) => p.isEmpty,
          empty: const AppNotice(icon: Icons.location_off_outlined, title: 'No one is on the map', text: 'People show here once they check in and their phone sends a location.'),
          builder: (context, people, _) => Column(children: [
            Expanded(flex: 3, child: _mapOf(people)),
            Expanded(
              flex: 2,
              child: ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 20), children: [
                Text('${people.where((p) => p.isLive).length} live · ${people.length} seen today', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                const SizedBox(height: 4),
                for (final p in people)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(backgroundColor: _color(p).withValues(alpha: 0.14), child: Icon(Icons.person_pin_circle, color: _color(p))),
                    title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(_seen(p.minutesAgo)),
                    trailing: const Icon(Icons.center_focus_strong, color: AppColors.primary),
                    onTap: () => _map.move(LatLng(p.lat, p.lng), 15),
                  ),
              ]),
            ),
          ]),
        ),
      );

  Widget _mapOf(List<TeamPosition> people) {
    final points = [for (final p in people) LatLng(p.lat, p.lng)];
    return Stack(children: [
      FlutterMap(
        mapController: _map,
        options: points.any((p) => p != points.first)
            ? MapOptions(initialCameraFit: CameraFit.coordinates(coordinates: points, padding: const EdgeInsets.all(56), maxZoom: 15))
            : MapOptions(initialCenter: points.first, initialZoom: 14),
        children: [
          TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.movementtracking.movement_tracking'),
          MarkerLayer(markers: [
            for (final p in people)
              Marker(
                point: LatLng(p.lat, p.lng),
                width: 40,
                height: 40,
                child: Semantics(
                  label: '${p.name}, ${_seen(p.minutesAgo)}',
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: _color(p), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5), boxShadow: const [BoxShadow(blurRadius: 6, color: Color(0x44000000))]),
                    child: Text(TeamMember(id: '', name: p.name, phone: '', role: '').initials, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                  ),
                ),
              ),
          ]),
        ],
      ),
      const Align(alignment: Alignment.bottomRight, child: Padding(padding: EdgeInsets.all(4), child: Text('© OpenStreetMap contributors', style: TextStyle(fontSize: 9, color: AppColors.muted)))),
    ]);
  }
}
