/// One day of the agent's own movement, as the server measured it
/// (GET /lead-collection/agent/tracking/day).
class RouteDay {
  RouteDay({
    required this.date,
    required this.totalKm,
    required this.movingMinutes,
    required this.idleMinutes,
    required this.fixes,
    required this.startedAt,
    required this.endedAt,
    required this.route,
    required this.legs,
    required this.stops,
  });

  final String date;
  final double totalKm;
  final int movingMinutes;
  final int idleMinutes;
  final int fixes;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final List<RoutePoint> route;
  final List<RouteLeg> legs;
  final List<RouteStop> stops;

  bool get isEmpty => route.isEmpty;

  factory RouteDay.fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> list(Object? v) => v is List ? [for (final e in v) if (e is Map) e.cast<String, dynamic>()] : [];
    return RouteDay(
      date: '${j['date'] ?? ''}',
      totalKm: (j['totalKm'] as num?)?.toDouble() ?? 0,
      movingMinutes: (j['movingMinutes'] as num?)?.round() ?? 0,
      idleMinutes: (j['idleMinutes'] as num?)?.round() ?? 0,
      fixes: (j['fixes'] as num?)?.toInt() ?? 0,
      startedAt: _time(j['startedAt']),
      endedAt: _time(j['endedAt']),
      route: [for (final p in list(j['route'])) if (p['lat'] is num && p['lng'] is num) RoutePoint((p['lat'] as num).toDouble(), (p['lng'] as num).toDouble(), _time(p['recordedAt']))],
      legs: [for (final l in list(j['timeline'])) RouteLeg.fromJson(l)],
      stops: [for (final s in list(j['visited'])) if (s['lat'] is num && s['lng'] is num) RouteStop.fromJson(s)],
    );
  }
}

DateTime? _time(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();

class RoutePoint {
  const RoutePoint(this.lat, this.lng, this.at);

  final double lat;
  final double lng;
  final DateTime? at;
}

/// A stretch of the day: moving, standing still, or a gap with no signal.
class RouteLeg {
  RouteLeg({required this.kind, required this.startedAt, required this.endedAt, required this.minutes, required this.km});

  final String kind;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final int minutes;
  final double km;

  factory RouteLeg.fromJson(Map<String, dynamic> j) => RouteLeg(
        kind: '${j['kind'] ?? 'move'}',
        startedAt: _time(j['startedAt']),
        endedAt: _time(j['endedAt']),
        minutes: (j['minutes'] as num?)?.round() ?? 0,
        km: (j['km'] as num?)?.toDouble() ?? 0,
      );
}

/// A place the agent stayed at for a while.
class RouteStop {
  RouteStop({required this.lat, required this.lng, required this.arrivedAt, required this.leftAt, required this.minutes});

  final double lat;
  final double lng;
  final DateTime? arrivedAt;
  final DateTime? leftAt;
  final int minutes;

  factory RouteStop.fromJson(Map<String, dynamic> j) => RouteStop(
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        arrivedAt: _time(j['arrivedAt']),
        leftAt: _time(j['leftAt']),
        minutes: (j['minutes'] as num?)?.round() ?? 0,
      );
}
