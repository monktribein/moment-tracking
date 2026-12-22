import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import '../api/api_client.dart';

/// Shows a push that arrives while the app is on screen (the phone shows nothing by itself then).
/// Each app sets it as its MaterialApp's `scaffoldMessengerKey`.
final ecoMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Firebase Cloud Messaging set-up. It runs only when the Firebase config files are in the app
/// (android/app/google-services.json, ios/Runner/GoogleService-Info.plist; see mobile/README.md).
/// Without them the app works normally and simply has no push notifications.
///
/// After sign-in the session registers this phone's token with the server
/// (POST /api/v1/notifications/devices), so the server pushes the person's notifications to this
/// phone. Logging out ends every session of the person, and the server then forgets their phones.
class PushSetup {
  PushSetup._();

  static String? token;
  static ApiClient? _api;
  static String _app = '';

  static Future<void> init({void Function(RemoteMessage message)? onMessage}) async {
    try {
      await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      token = await messaging.getToken();
      debugPrint('FCM token: $token');
      // Firebase may replace the token at any time: tell the server while someone is signed in.
      messaging.onTokenRefresh.listen((fresh) {
        token = fresh;
        final api = _api;
        if (api != null) unawaited(_send(api, fresh));
      });
      FirebaseMessaging.onMessage.listen(onMessage ?? _showOnScreen);
    } catch (e) {
      debugPrint('Push notifications are not configured: $e');
    }
  }

  static void _showOnScreen(RemoteMessage message) {
    final n = message.notification;
    final text = [n?.title, n?.body].whereType<String>().where((s) => s.isNotEmpty).join('\n');
    if (text.isEmpty) return;
    ecoMessengerKey.currentState?.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 5)));
  }

  /// After sign-in: this phone receives the signed-in person's notifications. Never throws.
  /// [app] is 'employee' or 'customer'.
  static Future<void> register(ApiClient api, {required String app}) async {
    _api = api;
    _app = app;
    final current = token;
    if (current != null) await _send(api, current);
  }

  static Future<void> _send(ApiClient api, String value) async {
    try {
      await api.post('/v1/notifications/devices', body: {'token': value, 'platform': Platform.isIOS ? 'ios' : 'android', 'app': _app});
    } catch (e) {
      debugPrint('Could not register this phone for push: $e');
    }
  }

  /// The session ended (sign-out, expiry or refused): stop sending token updates.
  static void forget() => _api = null;
}
