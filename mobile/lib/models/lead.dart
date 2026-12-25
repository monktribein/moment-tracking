import 'lead_review.dart';
import 'lead_visit.dart';

/// The field agent's proof of finishing a lead.
class LeadCompletion {
  final DateTime? completedAt;
  final String byId;
  final String byName;
  final double? lat;
  final double? lng;
  final List<String> images;
  final String note;

  /// The customer's review, when it was there on completing: stars, comment, and whether an OTP confirmed it.
  final int? reviewRating;
  final String reviewComment;
  final bool otpVerified;

  LeadCompletion({
    required this.completedAt,
    required this.byId,
    required this.byName,
    required this.lat,
    required this.lng,
    required this.images,
    required this.note,
    this.reviewRating,
    this.reviewComment = '',
    this.otpVerified = false,
  });

  factory LeadCompletion.fromJson(Map<String, dynamic> json) {
    final location = json['location'] as Map<String, dynamic>? ?? {};
    return LeadCompletion(
      completedAt: DateTime.tryParse(
        json['completedAt']?.toString() ?? '',
      )?.toLocal(),
      byId: json['byId']?.toString() ?? '',
      byName: json['byName']?.toString() ?? '',
      lat: (location['lat'] as num?)?.toDouble(),
      lng: (location['lng'] as num?)?.toDouble(),
      images:
          (json['images'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      note: json['note']?.toString() ?? '',
      reviewRating: (json['review'] is Map ? (json['review'] as Map)['rating'] as num? : null)?.toInt(),
      reviewComment: json['review'] is Map ? '${(json['review'] as Map)['comment'] ?? ''}' : '',
      otpVerified: json['otpVerified'] == true,
    );
  }
}

class Lead {
  final String id;
  final String name;
  final LeadLocation location;
  final LeadContact contact;
  final RoomInventory roomInventory;
  final String status; // pending, approved, rejected, converted
  final String interest;
  final String notes;
  final String agentNotes;

  /// Who added the lead (empty when it came from the admin console).
  final String capturedById;
  final String capturedByName;

  /// The field agent who last updated the lead; empty before any update.
  final String updatedByAgentId;

  /// The field agent the lead was given to; empty when it is with nobody.
  final String assignedAgentId;
  final String assignedAgentName;
  final LeadCompletion? completion;

  /// The last check-in and check-out at the shop, by whichever agent.
  final LeadVisit? visit;

  /// The customer's review of the visit. They may give it after the lead was completed; then it is only here.
  final LeadReviewStatus? review;
  final DateTime capturedAt;
  final List<String> images;

  Lead({
    required this.id,
    required this.name,
    required this.location,
    required this.contact,
    required this.roomInventory,
    required this.status,
    required this.interest,
    required this.notes,
    required this.capturedByName,
    required this.capturedAt,
    this.images = const [],
    this.agentNotes = '',
    this.capturedById = '',
    this.updatedByAgentId = '',
    this.assignedAgentId = '',
    this.assignedAgentName = '',
    this.completion,
    this.visit,
    this.review,
  });

  factory Lead.fromJson(Map<String, dynamic> json) {
    return Lead(
      id: json['_id']?.toString() ?? json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Unnamed Shop',
      location: LeadLocation.fromJson(
        json['location'] as Map<String, dynamic>? ?? {},
      ),
      contact: LeadContact.fromJson(
        json['contact'] as Map<String, dynamic>? ?? {},
      ),
      roomInventory: RoomInventory.fromJson(
        json['roomInventory'] as Map<String, dynamic>? ?? {},
      ),
      status: json['status']?.toString().toLowerCase() ?? 'pending',
      interest: json['interest']?.toString() ?? 'Interested',
      notes: json['notes']?.toString() ?? json['agentNotes']?.toString() ?? '',
      agentNotes: json['agentNotes']?.toString() ?? '',
      capturedById: json['capturedBy']?.toString() ?? '',
      updatedByAgentId: json['fieldVerified'] == true
          ? json['fieldVerifiedById']?.toString() ?? ''
          : '',
      assignedAgentId: json['assignedAgentId']?.toString() ?? '',
      assignedAgentName: json['assignedAgentName']?.toString() ?? '',
      completion: json['completion'] is Map<String, dynamic>
          ? LeadCompletion.fromJson(json['completion'] as Map<String, dynamic>)
          : null,
      visit: json['visit'] is Map<String, dynamic> ? LeadVisit.fromJson(json['visit'] as Map<String, dynamic>) : null,
      review: LeadReviewStatus.ofLead(json['review']),
      capturedByName: json['capturedByName']?.toString() ?? 'Field Agent',
      // The server sends UTC; the agent's dates and times are local (IST).
      capturedAt:
          (DateTime.tryParse(json['capturedAt']?.toString() ?? '') ??
                  DateTime.now())
              .toLocal(),
      images:
          (json['images'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
    );
  }

  bool get isCompleted => completion != null;

  /// A lead nobody has acted on for this long moves to the Support Manager.
  static const escalationAfter = Duration(days: 2);

  /// An escalation within this much time is shown as a warning.
  static const escalationWarning = Duration(hours: 24);

  bool get isPending => status == 'pending';

  /// How long ago the lead was captured.
  Duration get age => DateTime.now().difference(capturedAt);

  /// Still pending after [escalationAfter]: the Support Manager takes it over.
  bool get escalationDue =>
      isPending && !isCompleted && age >= escalationAfter;

  /// Time left before it is escalated; null once it is due or no longer pending.
  Duration? get escalatesIn {
    if (!isPending || isCompleted || escalationDue) return null;
    return escalationAfter - age;
  }

  /// Pending and within a day of being escalated.
  bool get escalationSoon {
    final left = escalatesIn;
    return left != null && left <= escalationWarning;
  }

  bool get isToday {
    final now = DateTime.now();
    return capturedAt.year == now.year &&
        capturedAt.month == now.month &&
        capturedAt.day == now.day;
  }

  bool get isYesterday {
    final yest = DateTime.now().subtract(const Duration(days: 1));
    return capturedAt.year == yest.year &&
        capturedAt.month == yest.month &&
        capturedAt.day == yest.day;
  }

  bool get isTomorrow {
    final tom = DateTime.now().add(const Duration(days: 1));
    return capturedAt.year == tom.year &&
        capturedAt.month == tom.month &&
        capturedAt.day == tom.day;
  }

  bool matchesDate(DateTime target) {
    return capturedAt.year == target.year &&
        capturedAt.month == target.month &&
        capturedAt.day == target.day;
  }

  bool matchesDateRange(DateTime start, DateTime end) {
    final s = DateTime(start.year, start.month, start.day);
    final e = DateTime(end.year, end.month, end.day, 23, 59, 59, 999);
    return capturedAt.isAfter(s.subtract(const Duration(milliseconds: 1))) &&
        capturedAt.isBefore(e.add(const Duration(milliseconds: 1)));
  }
}

class LeadLocation {
  final String address;
  final String city;
  final String district;
  final String state;
  final double? lat;
  final double? lng;

  LeadLocation({
    required this.address,
    required this.city,
    required this.district,
    required this.state,
    this.lat,
    this.lng,
  });

  factory LeadLocation.fromJson(Map<String, dynamic> json) {
    final coords = json['coordinates'] as Map<String, dynamic>?;
    return LeadLocation(
      address: json['address']?.toString() ?? '',
      city: json['city']?.toString() ?? '',
      district: json['district']?.toString() ?? '',
      state: json['state']?.toString() ?? '',
      lat:
          (coords?['lat'] as num?)?.toDouble() ??
          (json['lat'] as num?)?.toDouble(),
      lng:
          (coords?['lng'] as num?)?.toDouble() ??
          (json['lng'] as num?)?.toDouble(),
    );
  }

  String get formattedAddress {
    // A city that is also the district ("Mathura, Mathura") is shown once.
    final parts = <String>[];
    for (final s in [address, city, district, state]) {
      final t = s.trim();
      if (t.isEmpty) continue;
      if (parts.isNotEmpty && parts.last.toLowerCase() == t.toLowerCase()) continue;
      parts.add(t);
    }
    return parts.join(', ');
  }
}

class LeadContact {
  final String ownerName;
  final String phone;

  LeadContact({required this.ownerName, required this.phone});

  factory LeadContact.fromJson(Map<String, dynamic> json) {
    return LeadContact(
      ownerName: json['ownerName']?.toString() ?? 'Owner',
      phone: json['phone']?.toString() ?? '',
    );
  }
}

class RoomInventory {
  final int? totalRooms;
  final double? roomPrice;

  RoomInventory({this.totalRooms, this.roomPrice});

  factory RoomInventory.fromJson(Map<String, dynamic> json) {
    return RoomInventory(
      totalRooms: (json['totalRooms'] as num?)?.toInt(),
      roomPrice: (json['roomPrice'] as num?)?.toDouble(),
    );
  }
}
