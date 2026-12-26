import '../models/app_notification.dart';
import '../models/lead.dart';
import '../models/lead_review.dart';
import '../models/lead_visit.dart';
import '../models/tracking.dart';
import '../models/route_day.dart';
import 'api_client.dart';

/// Backend calls made by the field staff app.
class ApiService {
  final ApiClient client;

  ApiService(this.client);

  void setToken(String? token) {
    client.token = token;
  }

  // ── Authentication ──────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> fieldLogin(String phone, String password) async {
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    final res = await client.post(
      '/lead-collection/auth/login',
      body: {'phone': cleanPhone, 'password': password},
    );
    return res as Map<String, dynamic>;
  }

  /// The signed-in agent, with `features`: the visit steps this server has (see config/lead_features.dart).
  Future<Map<String, dynamic>> fieldMe() async {
    final res = await client.get('/lead-collection/auth/me');
    return res is Map<String, dynamic> ? res : <String, dynamic>{};
  }

  // ── Push notifications ──────────────────────────────────────────────────────

  /// Saves this device's FCM token for the signed-in agent.
  Future<void> registerDeviceToken(String fcmToken) async {
    await client.post(
      '/lead-collection/agent/device-token',
      body: {'fcmToken': fcmToken, 'platform': 'android'},
    );
  }

  /// FCM rotated the token: replaces [oldToken] (when known) with [fcmToken].
  Future<void> refreshDeviceToken(String fcmToken, {String? oldToken}) async {
    await client.put(
      '/lead-collection/agent/device-token',
      body: {
        'fcmToken': fcmToken,
        'platform': 'android',
        if (oldToken != null && oldToken.isNotEmpty) 'oldToken': oldToken,
      },
    );
  }

  /// Logout: stops pushes to this device.
  Future<void> removeDeviceToken(String fcmToken) async {
    await client.delete(
      '/lead-collection/agent/device-token',
      body: {'fcmToken': fcmToken},
    );
  }

  // ── Notification history ────────────────────────────────────────────────────

  /// One page of the signed-in agent's notifications, newest first, with the
  /// agent's total unread count. [unreadOnly] filters on the server.
  Future<NotificationPage> fieldGetNotifications({
    int page = 1,
    int limit = 20,
    bool unreadOnly = false,
  }) async {
    final res = await client.getEnvelope(
      '/lead-collection/agent/notifications',
      query: {'page': page, 'limit': limit, if (unreadOnly) 'unread': true},
    );
    if (res is! Map<String, dynamic>) {
      throw ApiException('Unexpected response from the server');
    }
    return NotificationPage.fromEnvelope(res);
  }

  Future<void> fieldMarkNotificationRead(String id) async {
    await client.post('/lead-collection/agent/notifications/$id/read');
  }

  Future<void> fieldMarkAllNotificationsRead() async {
    await client.post('/lead-collection/agent/notifications/read-all');
  }

  // ── Field Agent: Shift & Attendance ─────────────────────────────────────────

  /// Today's attendance, null before the first check-in of the day. Throws when the server cannot be asked.
  Future<AttendanceRecord?> fieldAttendanceToday() async {
    final res = await client.get('/lead-collection/agent/attendance/today');
    return res is Map<String, dynamic> ? AttendanceRecord.fromJson(res) : null;
  }

  Future<Map<String, dynamic>> fieldCheckIn(
    double lat,
    double lng,
    String? address, {
    double? accuracy,
  }) async {
    final coords = <String, dynamic>{'lat': lat, 'lng': lng};
    if (accuracy != null) coords['accuracy'] = accuracy;
    final body = <String, dynamic>{'coords': coords};
    if (address != null) body['address'] = address;

    final res = await client.post(
      '/lead-collection/agent/attendance/check-in',
      body: body,
    );
    return res as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> fieldCheckOut(
    double lat,
    double lng,
    String? address, {
    double? accuracy,
  }) async {
    final coords = <String, dynamic>{'lat': lat, 'lng': lng};
    if (accuracy != null) coords['accuracy'] = accuracy;
    final body = <String, dynamic>{'coords': coords};
    if (address != null) body['address'] = address;

    final res = await client.post(
      '/lead-collection/agent/attendance/check-out',
      body: body,
    );
    return res as Map<String, dynamic>;
  }

  Future<void> fieldGrantConsent() async {
    await client.post(
      '/lead-collection/agent/tracking/consent',
      body: {'granted': true},
    );
  }

  /// The signed-in agent's own route for one day (today when [date] is null).
  Future<RouteDay> fieldRouteDay([String? date]) async {
    final res = await client.get(
      '/lead-collection/agent/tracking/day',
      query: date == null ? null : {'date': date},
    );
    return RouteDay.fromJson(res as Map<String, dynamic>);
  }

  /// Uploads up to 100 route points recorded during the shift.
  Future<TrackingUpload> fieldRecordFixes(
    List<Map<String, dynamic>> fixes,
  ) async {
    final res = await client.post(
      '/lead-collection/agent/tracking/fixes',
      body: {'fixes': fixes},
      // Sent every minute, and the server ignores points it already has.
      repeatable: true,
    );
    return TrackingUpload.fromJson(res as Map<String, dynamic>);
  }

  // ── Field Agent: Leads ──────────────────────────────────────────────────────

  Future<Lead> fieldCreateLead(Map<String, dynamic> data) async {
    final res = await client.post('/lead-collection/agent/leads', body: data);
    return Lead.fromJson(res as Map<String, dynamic>);
  }

  /// One lead of the signed-in agent. A lead that no longer exists, or is no
  /// longer visible to the agent (e.g. reassigned), answers 404.
  Future<Lead> fieldGetLead(String id) async {
    final res = await client.get(
      '/lead-collection/agent/leads/${Uri.encodeComponent(id)}',
    );
    return Lead.fromJson(res as Map<String, dynamic>);
  }

  /// The most leads the server returns in one page; asking for more is refused.
  static const int leadPageSize = 100;

  /// Every lead the agent added or was assigned, newest first.
  Future<List<Lead>> fieldGetLeads({String? search, String? status}) async {
    final query = <String, dynamic>{'limit': leadPageSize};
    if (search != null && search.trim().isNotEmpty) {
      query['search'] = search.trim();
    }
    if (status != null && status != 'all') {
      query['status'] = status;
    }
    final leads = <Lead>[];
    for (var page = 1; ; page++) {
      final res = await client.get(
        '/lead-collection/agent/leads',
        query: {...query, 'page': page},
      );
      final items = res is Map<String, dynamic> ? res['items'] : res;
      if (items is! List) break;
      leads.addAll(items.map((e) => Lead.fromJson(e as Map<String, dynamic>)));
      final total = res is Map<String, dynamic> ? res['total'] : null;
      if (items.length < leadPageSize ||
          (total is num && leads.length >= total)) {
        break;
      }
    }
    return leads;
  }

  Future<Lead> fieldUpdateLead(String id, Map<String, dynamic> data) async {
    final res = await client.put(
      '/lead-collection/agent/leads/$id',
      body: data,
    );
    return Lead.fromJson(res as Map<String, dynamic>);
  }

  /// Asks the server to send the customer (the lead's own phone) a link, where they review the visit from their
  /// own phone. Returns how many seconds to wait before asking again. (See config/lead_features.dart.)
  Future<int> fieldSendLeadReviewRequest(String id) async {
    final res = await client.post('/lead-collection/agent/leads/$id/review-request');
    final wait = res is Map<String, dynamic> ? res['resendAfterSeconds'] : null;
    return wait is num ? wait.toInt() : 30;
  }

  /// Sends the customer (the lead's own phone) an OTP for this visit. Returns the seconds to wait before
  /// sending it again. (See config/lead_features.dart.)
  Future<int> fieldSendCustomerOtp(String id) async {
    final res = await client.post('/lead-collection/agent/leads/$id/send-otp');
    final wait = res is Map<String, dynamic> ? res['resendAfterSeconds'] : null;
    return wait is num ? wait.toInt() : 30;
  }

  /// Checks the OTP the customer read out. Throws with the server's plain message when it is wrong.
  Future<void> fieldVerifyCustomerOtp(String id, String otp) async {
    await client.post('/lead-collection/agent/leads/$id/verify-otp', body: {'otp': otp});
  }

  /// Checks the agent in at this lead's shop (their position is saved). See config/lead_features.dart.
  Future<LeadVisit> fieldLeadCheckIn(String id, {required double latitude, required double longitude, double? accuracy}) async {
    final res = await client.post(
      '/lead-collection/agent/leads/$id/check-in',
      body: {'location': {'lat': latitude, 'lng': longitude, 'accuracy': ?accuracy}},
    );
    return LeadVisit.fromJson(res is Map<String, dynamic> ? res : <String, dynamic>{});
  }

  /// Checks the agent out of the shop again.
  Future<LeadVisit> fieldLeadCheckOut(String id, {required double latitude, required double longitude, double? accuracy}) async {
    final res = await client.post(
      '/lead-collection/agent/leads/$id/check-out',
      body: {'location': {'lat': latitude, 'lng': longitude, 'accuracy': ?accuracy}},
    );
    return LeadVisit.fromJson(res is Map<String, dynamic> ? res : <String, dynamic>{});
  }

  /// Whether the customer has given their review yet.
  Future<LeadReviewStatus> fieldLeadReviewStatus(String id) async {
    final res = await client.get('/lead-collection/agent/leads/$id/review-status');
    return LeadReviewStatus.fromJson(res is Map<String, dynamic> ? res : <String, dynamic>{});
  }

  /// Finishes a lead; the server refuses it without a position and a photo (and, once the review is on,
  /// until the customer has given theirs).
  Future<Lead> fieldCompleteLead(
    String id, {
    required double latitude,
    required double longitude,
    double? accuracy,
    required List<String> images,
    String note = '',
  }) async {
    final res = await client.post(
      '/lead-collection/agent/leads/$id/complete',
      body: {
        'location': {
          'lat': latitude,
          'lng': longitude,
          'accuracy': ?accuracy,
        },
        'images': images,
        if (note.isNotEmpty) 'note': note,
      },
    );
    return Lead.fromJson(res as Map<String, dynamic>);
  }

  /// Uploads one photo and returns its address.
  Future<String> fieldUploadPhoto(
    String filePath, {
    bool fromCamera = false,
  }) async {
    final res = await client.upload(
      '/lead-collection/agent/uploads',
      filePath,
      fields: {'source': fromCamera ? 'camera' : 'picker'},
    );
    final url = res is Map<String, dynamic> ? res['url']?.toString() : null;
    if (url == null || url.isEmpty) {
      throw ApiException('The photo could not be uploaded. Please try again.');
    }
    return url;
  }
}
