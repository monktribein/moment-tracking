import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';

/// One push message: what the phone shows, and the notification it stands for.
class PushNote {
  const PushNote(this.title, this.body, this.data);

  final String title;
  final String body;

  /// notificationId, event, entity and entityId.
  final Json data;

  /// The same notification as the bell's list has it.
  Json get notification => {'id': data['notificationId'], 'event': data['event'], 'title': title, 'body': body, 'data': {'entity': data['entity'], 'entityId': data['entityId']}};
}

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

  /// Gives the address up: nothing reaches this phone until it asks for a new one.
  Future<void> forget();

  /// Firebase gave the phone a new address.
  Stream<String> get newTokens;

  /// Arrived while the app is open; the phone itself shows nothing then.
  Stream<PushNote> get arrived;

  /// The message that was tapped to start the app.
  Future<PushNote?> startedBy();

  /// Tapped while the app was in the background.
  Stream<PushNote> get tapped;
}

class FirebasePush implements PushService {
  FirebaseMessaging get _fcm => FirebaseMessaging.instance;

  static PushNote _note(RemoteMessage m) => PushNote(m.notification?.title ?? '', m.notification?.body ?? '', m.data);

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
  Future<void> forget() => _fcm.deleteToken();
  @override
  Stream<String> get newTokens => _fcm.onTokenRefresh;
  @override
  Stream<PushNote> get arrived => FirebaseMessaging.onMessage.map(_note);
  @override
  Future<PushNote?> startedBy() async {
    final m = await _fcm.getInitialMessage();
    return m == null ? null : _note(m);
  }

  @override
  Stream<PushNote> get tapped => FirebaseMessaging.onMessageOpenedApp.map(_note);
}

/// Tells the server which phone the signed-in admin uses, so what shows under the bell also arrives as a push
/// message. After signing out the phone gives its address up, so nothing of the account reaches it.
class PushLink {
  PushLink(this.service, this.api, {required this.explain, required this.onArrived, required this.onTapped});

  final PushService service;
  final Api api;

  /// Tells the person what the messages are for, before the phone asks. False: do not ask now.
  final Future<bool> Function() explain;
  final void Function(PushNote note) onArrived;
  final void Function(PushNote note) onTapped;

  Future<bool>? _started;
  Future<void>? _forgetting;
  bool _signedIn = false;

  /// After every sign-in, change of company and change of password. A problem here never gets in the way of the app.
  Future<void> signedIn() async {
    _signedIn = true;
    try {
      if (!await (_started ??= _start()) || !_signedIn) return;
      if (await service.notAskedYet() && _signedIn && await explain()) await service.ask();
      await _forgetting;
      if (!_signedIn) return;
      final token = await service.token();
      if (token != null) await _send(token);
    } catch (e) {
      debugPrint('Push notifications: $e');
    }
  }

  void signedOut() {
    _signedIn = false;
    _forgetting = _forget();
  }

  Future<void> _forget() async {
    try {
      if (await (_started ?? Future.value(false))) await service.forget();
    } catch (e) {
      debugPrint('Push notifications: $e');
    }
  }

  Future<bool> _start() async {
    if (!await service.start()) return false;
    service.newTokens.listen(_send);
    service.arrived.listen((n) {
      if (_signedIn) onArrived(n);
    });
    service.tapped.listen((n) {
      if (_signedIn) onTapped(n);
    });
    final first = await service.startedBy();
    if (first != null && _signedIn) onTapped(first);
    return true;
  }

  Future<void> _send(String token) async {
    if (!_signedIn) return;
    try {
      await api.post('/v1/notifications/devices', body: {'token': token, 'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android', 'app': 'admin'});
    } on ApiException catch (e) {
      // Offline, or an older server that does not know this app: tried again at the next start.
      debugPrint('Could not register this phone for push: $e');
    }
  }
}
