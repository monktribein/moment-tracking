import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../api/api_service.dart';

/// Must be a top-level function: runs in a separate isolate when the app is
/// in the background or terminated. FCM messages with a `notification` payload
/// are shown by the system tray automatically; data-only ones arrive here.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  debugPrint('[FCM] Background message: ${message.messageId} ${message.data}');
}

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'high_importance_channel',
    'High Importance Notifications',
    description: 'Used for important push notifications.',
    importance: Importance.max,
  );

  // Lazy, so the unread/refresh state below can be used (and tested) without
  // Firebase being started.
  late final FirebaseMessaging _fcm = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  /// The signed-in agent's unread notifications, as the server counts them.
  final ValueNotifier<int> unread = ValueNotifier<int>(0);

  /// Bumped when the history may have changed (a push arrived, the app came
  /// back to the foreground): the notifications screen reloads when it moves.
  final ValueNotifier<int> inboxVersion = ValueNotifier<int>(0);

  /// Bumped when a lead opened from a notification is updated or completed, so
  /// the lead list reloads.
  final ValueNotifier<int> leadsChanged = ValueNotifier<int>(0);

  /// A screen asked the shell to switch to this tab (0 = Shift), then it
  /// resets to null.
  final ValueNotifier<int?> shellTabRequest = ValueNotifier<int?>(null);

  /// A tap that arrived before the app could act on it (the app was closed).
  Map<String, dynamic>? _earlyTap;

  /// Updates the unread count from a list response the screen already has.
  void setUnread(int count) => unread.value = count < 0 ? 0 : count;

  /// Asks the server for the current unread count. Best effort.
  Future<void> refreshUnread() async {
    final api = _api;
    if (api == null) return;
    try {
      final page = await api.fieldGetNotifications(page: 1, limit: 1);
      if (_api == api) setUnread(page.unread);
    } catch (e) {
      debugPrint('[FCM] Could not refresh the unread count: $e');
    }
  }

  /// The history may have changed: refresh the count and tell open screens.
  void notifyInboxChanged() {
    inboxVersion.value++;
    refreshUnread();
  }

  /// The tap that opened the app from a closed state, once, if any.
  Map<String, dynamic>? takeEarlyTap() {
    final tap = _earlyTap;
    _earlyTap = null;
    return tap;
  }

  void _tapped(Map<String, dynamic> data) {
    final handler = onNotificationTap;
    if (handler == null) {
      _earlyTap = data;
    } else {
      handler(data);
    }
  }

  /// The current FCM registration token (null until fetched).
  String? token;

  /// The signed-in agent's API (null while signed out): tokens go to the
  /// backend only for a signed-in agent.
  ApiService? _api;

  /// The token the backend last accepted for this device.
  String? _uploadedToken;

  /// After login, or when a saved session is restored.
  Future<void> attachUser(ApiService api) async {
    _api = api;
    _uploadedToken = null;
    await _upload();
    await refreshUnread();
  }

  /// On logout, while the sign-in is still valid. Best effort: a failure
  /// never blocks signing out.
  Future<void> detachUser({bool callBackend = true}) async {
    final api = _api;
    final current = token;
    _api = null;
    _uploadedToken = null;
    _earlyTap = null;
    unread.value = 0;
    if (!callBackend || api == null || current == null) return;
    try {
      await api.removeDeviceToken(current);
      debugPrint('[FCM] Device removed from backend');
    } catch (e) {
      debugPrint('[FCM] Device removal failed: $e');
    }
  }

  Future<void> _upload({String? oldToken}) async {
    final api = _api;
    final current = token;
    if (api == null || current == null || current == _uploadedToken) return;
    try {
      if (oldToken != null && oldToken != current) {
        await api.refreshDeviceToken(current, oldToken: oldToken);
      } else {
        await api.registerDeviceToken(current);
      }
      _uploadedToken = current;
      debugPrint('[FCM] Token saved on backend');
    } catch (e) {
      debugPrint('[FCM] Token upload failed (retried on next start): $e');
    }
  }

  /// Called with the message data when a notification is tapped.
  void Function(Map<String, dynamic> data)? onNotificationTap;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    // Android 13+ (API 33) runtime permission prompt.
    final settings = await _fcm.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    debugPrint('[FCM] Permission: ${settings.authorizationStatus}');

    await _local.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload == null || payload.isEmpty) return;
        try {
          _tapped(Map<String, dynamic>.from(jsonDecode(payload) as Map));
        } catch (_) {}
      },
    );
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_channel);

    // Foreground: FCM shows nothing itself, so display it locally.
    FirebaseMessaging.onMessage.listen(_showForeground);

    // Background -> tapped.
    FirebaseMessaging.onMessageOpenedApp.listen((m) {
      debugPrint('[FCM] Opened from background: ${m.data}');
      _tapped(m.data);
    });

    // Terminated -> tapped.
    final initial = await _fcm.getInitialMessage();
    if (initial != null) {
      debugPrint('[FCM] Opened from terminated: ${initial.data}');
      _tapped(initial.data);
    }

    try {
      token = await _fcm.getToken();
      debugPrint('[FCM] TOKEN: $token');
    } catch (e) {
      debugPrint('[FCM] Could not get token: $e');
    }
    _fcm.onTokenRefresh.listen((t) {
      final old = _uploadedToken ?? token;
      token = t;
      debugPrint('[FCM] TOKEN REFRESHED: $t');
      _upload(oldToken: old);
    });
    await _upload();
  }

  Future<void> _showForeground(RemoteMessage message) async {
    debugPrint('[FCM] Foreground message: ${message.notification?.title}');
    // The server already stored it: update the badge and any open history.
    notifyInboxChanged();
    final n = message.notification;
    if (n == null) return;
    await _local.show(
      message.hashCode,
      n.title,
      n.body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _channel.id,
          _channel.name,
          channelDescription: _channel.description,
          importance: Importance.max,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
        ),
      ),
      payload: jsonEncode(message.data),
    );
  }
}
