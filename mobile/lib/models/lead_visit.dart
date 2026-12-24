import 'dart:math' as math;

/// The agent's last visit to a lead's shop: when they checked in and out.
class LeadVisit {
  const LeadVisit({this.checkedInAt, this.checkedOutAt, this.agentId = '', this.otpVerifiedAt});

  final DateTime? checkedInAt;
  final DateTime? checkedOutAt;

  /// Who checked in (empty when the server did not say).
  final String agentId;

  /// When the customer's OTP was accepted during this visit.
  final DateTime? otpVerifiedAt;

  /// The server lets a visit nobody checked out of lapse after this long, and an accepted OTP too.
  static const validFor = Duration(hours: 12);

  /// Checked in and not yet out.
  bool get open => checkedInAt != null && checkedOutAt == null;
  bool get finished => checkedInAt != null && checkedOutAt != null;

  bool get otpVerified => otpVerifiedAt != null && DateTime.now().difference(otpVerifiedAt!) < validFor;

  /// Whether this visit still counts for [agent]: they are at the shop, or were there earlier today. A colleague's
  /// visit, one from another day or a forgotten one does not, and the agent checks in again.
  bool countsFor(String? agent) {
    if (agent != null && agentId.isNotEmpty && agentId != agent) return false;
    final now = DateTime.now();
    if (open) return now.difference(checkedInAt!) < validFor;
    final out = checkedOutAt;
    return finished && out!.year == now.year && out.month == now.month && out.day == now.day;
  }

  /// Minutes between check-in and check-out (or now, while the visit is open).
  int get minutes {
    final start = checkedInAt;
    if (start == null) return 0;
    return (checkedOutAt ?? DateTime.now()).difference(start).inMinutes;
  }

  factory LeadVisit.fromJson(Map<String, dynamic> json) => LeadVisit(
        checkedInAt: DateTime.tryParse('${json['checkedInAt'] ?? ''}')?.toLocal(),
        checkedOutAt: DateTime.tryParse('${json['checkedOutAt'] ?? ''}')?.toLocal(),
        agentId: '${json['agentId'] ?? ''}',
        otpVerifiedAt: DateTime.tryParse('${json['otpVerifiedAt'] ?? ''}')?.toLocal(),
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
