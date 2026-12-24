import 'dart:math' as math;

/// The agent's last visit to a lead's shop: when they checked in and out.
class LeadVisit {
  const LeadVisit({this.checkedInAt, this.checkedOutAt});

  final DateTime? checkedInAt;
  final DateTime? checkedOutAt;

  /// Checked in and not yet out.
  bool get open => checkedInAt != null && checkedOutAt == null;
  bool get finished => checkedInAt != null && checkedOutAt != null;

  /// Minutes between check-in and check-out (or now, while the visit is open).
  int get minutes {
    final start = checkedInAt;
    if (start == null) return 0;
    return (checkedOutAt ?? DateTime.now()).difference(start).inMinutes;
  }

  factory LeadVisit.fromJson(Map<String, dynamic> json) => LeadVisit(
        checkedInAt: DateTime.tryParse('${json['checkedInAt'] ?? ''}')?.toLocal(),
        checkedOutAt: DateTime.tryParse('${json['checkedOutAt'] ?? ''}')?.toLocal(),
      );
}

/// Straight-line distance in metres between two positions.
double metresBetween(double lat1, double lng1, double lat2, double lng2) {
  const earth = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final a = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLng / 2), 2);
  return earth * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}
