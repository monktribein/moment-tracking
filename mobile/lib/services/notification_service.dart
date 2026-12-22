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

  // Lazy, so signing out (and its tests) works without Firebase being started.
  late final FirebaseMessaging _fcm = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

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
  }

  /// On logout, while the sign-in is still valid. Best effort: a failure
  /// never blocks signing out.
  Future<void> detachUser({bool callBackend = true}) async {
    final api = _api;
    final current = token;
    _api = null;
    _uploadedToken = null;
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
          onNotificationTap?.call(
            Map<String, dynamic>.from(jsonDecode(payload) as Map),
          );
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
      onNotificationTap?.call(m.data);
    });

    // Terminated -> tapped.
    final initial = await _fcm.getInitialMessage();
    if (initial != null) {
      debugPrint('[FCM] Opened from terminated: ${initial.data}');
      onNotificationTap?.call(initial.data);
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
