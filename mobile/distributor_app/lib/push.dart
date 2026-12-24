import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'data.dart';

/// Push messages on this phone (Firebase; a fake in tests).
abstract class PushService {
  /// Starts it. False when the app was built without `android/app/google-services.json`.
  Future<bool> start();

  /// The phone has not asked the person about notifications yet (Android 13 and newer).
  Future<bool> notAskedYet();

  /// The phone's own question.
  Future<void> ask();

  /// This phone's address for push messages, when it has one.
  Future<String?> token();

  /// Firebase gave the phone a new address.
  Stream<String> get newTokens;

  /// Title and text of a message that arrives while the app is open; the phone itself shows nothing then.
  Stream<(String, String)> get messages;
}

class FirebasePush implements PushService {
  FirebaseMessaging get _fcm => FirebaseMessaging.instance;

  @override
  Future<bool> start() async {
    try {
      await Firebase.initializeApp();
      return true;
    } catch (e) {
      debugPrint('Push notifications are not set up: $e');
      return false;
    }
  }

  @override
  Future<bool> notAskedYet() async => (await _fcm.getNotificationSettings()).authorizationStatus == AuthorizationStatus.notDetermined;
  @override
  Future<void> ask() => _fcm.requestPermission();
  @override
  Future<String?> token() => _fcm.getToken();
  @override
  Stream<String> get newTokens => _fcm.onTokenRefresh;
  @override
  Stream<(String, String)> get messages => FirebaseMessaging.onMessage.map((m) => (m.notification?.title ?? '', m.notification?.body ?? ''));
}

/// Tells the server which phone the signed-in person uses, so what shows under the bell also arrives as a push
/// message. The server forgets the phone when the person signs out or changes the password.
class PushLink {
  PushLink(this.service, this.api, {required this.explain, required this.onMessage});

  final PushService service;
  final Api api;

  /// Tells the person what the messages are for, before the phone asks. False: do not ask now.
  final Future<bool> Function() explain;
  final void Function(String title, String text) onMessage;

  Future<bool>? _started;
  bool _signedIn = false;

  /// After every sign-in and password change. A problem here never gets in the way of the app.
  Future<void> signedIn() async {
    _signedIn = true;
    try {
      if (!await (_started ??= _start()) || !_signedIn) return;
      if (await service.notAskedYet() && _signedIn && await explain()) await service.ask();
      final token = await service.token();
      if (token != null) await _send(token);
    } catch (e) {
      debugPrint('Push notifications: $e');
    }
  }

  void signedOut() => _signedIn = false;

  Future<bool> _start() async {
    if (!await service.start()) return false;
    service.newTokens.listen(_send);
    service.messages.listen((m) {
      if (_signedIn) onMessage(m.$1, m.$2);
    });
    return true;
  }

  Future<void> _send(String token) async {
    if (!_signedIn) return;
    try {
      await api.post('/v1/notifications/devices', {'token': token, 'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android', 'app': 'distributor'});
    } on ApiException catch (e) {
      // Offline, or an older server that does not know this app: tried again at the next start.
      debugPrint('Could not register this phone for push: $e');
    }
  }
}
