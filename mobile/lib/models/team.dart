import 'lead.dart';

DateTime? _time(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();

int _int(Object? v) => (v as num?)?.toInt() ?? 0;

const teamRoleNames = {
  'field_agent': 'Field Agent',
  'lead_executive': 'Lead Executive',
  'document_verifier': 'Document Verifier',
  'field_supervisor': 'Supervisor',
};

/// Someone who works in the supervisor's district.
class TeamMember {
  const TeamMember({
    required this.id,
    required this.name,
    required this.phone,
    required this.role,
    this.email = '',
    this.employeeCode = '',
    this.notes = '',
    this.active = true,
    this.leadCount = 0,
    this.lastLoginAt,
  });

  final String id;
  final String name;
  final String phone;
  final String role;
  final String email;
  final String employeeCode;
  final String notes;
  final bool active;
  final int leadCount;
  final DateTime? lastLoginAt;

  String get roleName => teamRoleNames[role] ?? role.replaceAll('_', ' ');

  String get initials {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    return words.isEmpty ? '?' : words.take(2).map((w) => w[0]).join().toUpperCase();
  }

  factory TeamMember.fromJson(Map<String, dynamic> j) => TeamMember(
        id: '${j['_id'] ?? j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        phone: '${j['phone'] ?? ''}',
        role: '${j['role'] ?? 'field_agent'}',
        email: '${j['email'] ?? ''}',
        employeeCode: '${j['employeeCode'] ?? ''}',
        notes: '${j['notes'] ?? ''}',
        active: j['status'] != 'suspended',
        leadCount: _int(j['leadCount']),
        lastLoginAt: _time(j['lastLoginAt']),
      );
}

/// Counts of the supervisor's district.
class TeamSummary {
  const TeamSummary({required this.district, required this.agents, required this.total, required this.pending, required this.approved, required this.rejected, required this.converted});

  final String district;
  final int agents;
  final int total;
  final int pending;
  final int approved;
  final int rejected;
  final int converted;

  factory TeamSummary.fromJson(Map<String, dynamic> j) => TeamSummary(
        district: '${(j['supervisor'] as Map?)?['district'] ?? ''}',
        agents: _int(j['totalAgents']),
        total: _int(j['total']),
        pending: _int(j['pending']),
        approved: _int(j['approved']),
        rejected: _int(j['rejected']),
        converted: _int(j['converted']),
      );
}

/// Where someone was last seen today.
class TeamPosition {
  const TeamPosition({required this.agentId, required this.name, required this.lat, required this.lng, required this.minutesAgo});

  final String agentId;
  final String name;
  final double lat;
  final double lng;
  final int minutesAgo;

  bool get isLive => minutesAgo <= 5;

  static List<TeamPosition> listFrom(Object? rows) => [
        if (rows is List)
          for (final r in rows)
            if (r is Map && r['lat'] is num && r['lng'] is num)
              TeamPosition(agentId: '${r['agentId']}', name: '${r['agentName'] ?? ''}', lat: (r['lat'] as num).toDouble(), lng: (r['lng'] as num).toDouble(), minutesAgo: _int(r['minutesAgo'])),
      ];
}

/// One day of attendance.
class WorkDay {
  const WorkDay({required this.date, this.checkIn, this.checkOut, this.minutes = 0, this.km, this.status = '', this.place = ''});

  /// yyyy-MM-dd
  final String date;
  final DateTime? checkIn;
  final DateTime? checkOut;
  final int minutes;

  /// Null when no route was recorded.
  final double? km;
  final String status;
  final String place;

  factory WorkDay.fromJson(Map<String, dynamic> j) => WorkDay(
        date: '${j['date'] ?? ''}',
        checkIn: _time(j['checkInTime']),
        checkOut: _time(j['checkOutTime']),
        minutes: _int(j['totalWorkingMinutes']),
        km: (j['distanceKm'] as num?)?.toDouble(),
        status: '${j['status'] ?? ''}',
        place: '${(j['checkInLocation'] as Map?)?['address'] ?? ''}',
      );

  WorkDay withKm(double? value) => WorkDay(date: date, checkIn: checkIn, checkOut: checkOut, minutes: minutes, km: value ?? km, status: status, place: place);
}

/// Attendance of a period with its totals.
class WorkHistory {
  const WorkHistory({required this.days, required this.daysPresent, required this.hours, required this.km});

  final List<WorkDay> days;
  final int daysPresent;
  final double hours;
  final double km;

  /// [distances] (km by date) fills in what the attendance rows do not carry.
  factory WorkHistory.fromJson(Map<String, dynamic> j, {Map<String, double> distances = const {}}) {
    final rows = j['records'] is List ? j['records'] as List : const [];
    final days = [for (final r in rows) if (r is Map) WorkDay.fromJson(r.cast<String, dynamic>())].map((d) => d.km == null ? d.withKm(distances[d.date]) : d).toList();
    final s = (j['summary'] as Map?) ?? const {};
    return WorkHistory(
      days: days,
      daysPresent: _int(s['totalDaysPresent']),
      hours: (s['totalWorkingHours'] as num?)?.toDouble() ?? 0,
      km: (s['totalDistanceKm'] as num?)?.toDouble() ?? days.fold<double>(0, (a, d) => a + (d.km ?? 0)),
    );
  }
}

/// A member's page: who they are and how their leads stand.
class TeamMemberDetail {
  const TeamMemberDetail(this.member, this.total, this.pending, this.converted);

  final TeamMember member;
  final int total;
  final int pending;
  final int converted;

  factory TeamMemberDetail.fromJson(Map<String, dynamic> j) {
    final s = (j['stats'] as Map?) ?? const {};
    return TeamMemberDetail(TeamMember.fromJson(j), _int(s['total']), _int(s['pending']), _int(s['converted']));
  }
}

typedef TeamLeadsPage = ({List<Lead> items, int total});
