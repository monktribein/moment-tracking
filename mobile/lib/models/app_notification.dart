/// Where tapping a notification should go.
enum NotificationDestination {
  /// The lead named in the notification (opens its existing details sheet).
  lead,

  /// The Shift tab (attendance).
  shift,

  /// Nowhere: there is no screen for it, so the tap only marks it read.
  none,
}

class NotificationTarget {
  final NotificationDestination destination;

  /// The lead to open; null/empty when the notification did not carry one.
  final String? leadId;

  const NotificationTarget(this.destination, {this.leadId});

  /// Works for a history row and for a push payload: both carry the backend's
  /// `event` and the `entity` / `entityId` the notification is about.
  factory NotificationTarget.from({
    required String event,
    Map<String, dynamic> data = const {},
  }) {
    final entity = data['entity']?.toString() ?? '';
    final entityId = data['entityId']?.toString() ?? '';
    final isLead =
        entity == 'lead' ||
        event == 'lead_assigned' ||
        event == 'lead_reassigned' ||
        event == 'lead_updated';
    if (isLead) {
      return NotificationTarget(
        NotificationDestination.lead,
        leadId: entityId.isEmpty ? null : entityId,
      );
    }
    if (event == 'attendance_reminder') {
      return const NotificationTarget(NotificationDestination.shift);
    }
    return const NotificationTarget(NotificationDestination.none);
  }
}

/// One row of the agent's notification history
/// (`GET /lead-collection/agent/notifications`).
class AppNotification {
  final String id;
  final String event;
  final String title;
  final String body;
  final Map<String, dynamic> data;
  final bool isRead;
  final DateTime? createdAt;

  const AppNotification({
    required this.id,
    required this.event,
    required this.title,
    required this.body,
    required this.data,
    required this.isRead,
    required this.createdAt,
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    final rawData = json['data'];
    return AppNotification(
      id: json['id']?.toString() ?? '',
      event: json['event']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      body: json['body']?.toString() ?? '',
      data: rawData is Map ? Map<String, dynamic>.from(rawData) : const {},
      isRead: (json['isRead'] ?? json['is_read']) == true,
      // The server sends UTC; show the agent's local time.
      createdAt: DateTime.tryParse(
        (json['createdAt'] ?? json['created_at'])?.toString() ?? '',
      )?.toLocal(),
    );
  }

  NotificationTarget get target =>
      NotificationTarget.from(event: event, data: data);

  AppNotification copyWith({bool? isRead}) => AppNotification(
    id: id,
    event: event,
    title: title,
    body: body,
    data: data,
    isRead: isRead ?? this.isRead,
    createdAt: createdAt,
  );
}

/// One page of the history plus the agent's total unread count.
class NotificationPage {
  final List<AppNotification> items;
  final int total;
  final int unread;
  final int page;

  const NotificationPage({
    required this.items,
    required this.total,
    required this.unread,
    required this.page,
  });

  factory NotificationPage.fromEnvelope(Map<String, dynamic> body) {
    final data = body['data'];
    final pagination = body['pagination'];
    return NotificationPage(
      items: data is List
          ? data
                .whereType<Map>()
                .map((e) => AppNotification.fromJson(Map<String, dynamic>.from(e)))
                .toList()
          : const [],
      total: pagination is Map ? (pagination['total'] as num?)?.toInt() ?? 0 : 0,
      unread: (body['unread'] as num?)?.toInt() ?? 0,
      page: pagination is Map ? (pagination['page'] as num?)?.toInt() ?? 1 : 1,
    );
  }
}
