import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:eco_core/eco_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// India's bounding box. A point outside it comes from an emulator or a fake-GPS app and is never saved.
bool isWithinIndia(double lat, double lng) => lat >= 6.0 && lat <= 37.6 && lng >= 68.0 && lng <= 97.6;

/// The one route recorder of the app. It follows the signed-in person and their shift.
final routeTrackerProvider = Provider<RouteTracker>((ref) {
  final tracker = RouteTracker(ref.watch(apiClientProvider));
  ref.listen<AuthState>(
    authControllerProvider,
    (_, next) => tracker.setUser(next is SignedIn ? next.user.id : null),
    fireImmediately: true,
  );
  ref.onDispose(tracker.dispose);
  return tracker;
});

/// Records the employee's route while they are on duty (check-in to check-out) and uploads it.
///
/// On Android it runs as a foreground service with a notification ("Eco Sor: on duty"), so it keeps
/// recording with the screen off or another app open. It is started while the app is on screen,
/// so "while in use" location permission is enough. Points wait in a queue on the phone (saved
/// per person, across app restarts) and go out every minute in batches of up to 100; without
/// signal they stay queued and are sent later. The server drops points outside the shift and
/// ignores repeats, so a retry never counts twice. Same rules as the field-agent app.
class RouteTracker extends ChangeNotifier with WidgetsBindingObserver {
  RouteTracker(this._api) {
    WidgetsBinding.instance.addObserver(this);
  }

  static const uploadEvery = Duration(seconds: 60);
  static const _maxBatch = 100; // the server's limit per request
  static const _maxQueued = 9000; // about two days of duty at one point every 10 seconds
  static const _maxAccuracyMetres = 50.0; // the server drops less accurate points (wifi / tower guesses)

  final ApiClient _api;
  String? _user;
  bool _onDuty = false;
  bool _consent = false;
  StreamSubscription<Position>? _positions;
  Timer? _timer;
  List<Map<String, dynamic>> _queue = [];
  Future<void>? _upload;
  bool _foreground = true;
  bool _disposed = false;
  String? _locationProblem;
  String? _uploadProblem;

  /// Today's distance as the server measured it (check-in to now), in km.
  double? todayKm;

  /// When the phone last recorded a point (or the server last stored one).
  DateTime? lastPointAt;
  DateTime? lastUploadAt;

  /// Recording is wanted: the person is checked in.
  bool get onDuty => _onDuty;

  /// The person agreed to route recording on duty (asked once, before the first check-in).
  bool get consentGranted => _consent;

  /// The phone is delivering location points right now.
  bool get isRecording => _positions != null;

  /// Points recorded but not yet on the server.
  int get pendingPoints => _queue.length;

  /// Why recording or uploading is not working, in words for the employee; null when all is well.
  String? get problem => _locationProblem ?? _uploadProblem;

  /// True when the problem is the phone's location settings (the fix is in the app settings).
  bool get locationBlocked => _locationProblem != null;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// The signed-in person (null when signed out). Their saved queue is loaded and recording resumes
  /// if they were on duty; the server then confirms. On sign-out recording stops and the queue stays
  /// saved for that person's next sign-in.
  Future<void> setUser(String? userId) async {
    if (userId == _user) return;
    await _stop();
    _user = userId;
    _queue = [];
    _consent = false;
    todayKm = null;
    lastPointAt = null;
    lastUploadAt = null;
    _locationProblem = null;
    _uploadProblem = null;
    _notify();
    if (userId == null) return;
    final wasOnDuty = await _load(userId);
    if (_user != userId) return;
    // Offline at start-up during a shift: keep recording; the server drops anything off duty.
    if (wasOnDuty && _consent) await startShift();
    await refresh();
  }

  /// Asks the server for consent and duty, and starts or stops recording to match.
  Future<void> refresh() async {
    final user = _user;
    if (user == null) return;
    try {
      final status = (await _api.get('/v1/attendance/tracking')) as Map;
      if (user != _user) return;
      _consent = (status['consent'] as Map?)?['granted'] == true;
      await _saveFlag(_consentKey(user), _consent);
      final today = status['today'] as Map?;
      todayKm = (today?['totalKm'] as num?)?.toDouble();
      final stored = DateTime.tryParse('${today?['lastPointAt'] ?? ''}')?.toLocal();
      if (stored != null && (lastPointAt == null || stored.isAfter(lastPointAt!))) lastPointAt = stored;
      final onDuty = status['onDuty'] == true;
      if (onDuty && _consent) {
        await startShift();
      } else if (!onDuty && _onDuty) {
        await endShift();
      }
    } on ApiException catch (e) {
      // HR switched off for the company: nothing can be recorded. Otherwise (no internet, a server
      // error) keep doing what we were doing; the next refresh decides.
      if (e.moduleDisabled && user == _user) await _stopModuleOff(user, e.message);
    }
    _notify();
  }

  /// The platform owner switched HR off for the company: the server refuses attendance and route
  /// points. Recording stops; points already on the phone stay saved for a later shift.
  Future<void> _stopModuleOff(String user, String message) async {
    _onDuty = false;
    await _saveFlag(_dutyKey(user), false);
    await _stopStream();
    _stopTimer();
    _uploadProblem = message;
  }

  /// Records the person's agreement on the server. Throws [ApiException] when it cannot be saved.
  Future<void> grantConsent() async {
    await _api.post('/v1/attendance/tracking/consent', body: {'granted': true, 'deviceLabel': _deviceLabel()});
    _consent = true;
    final user = _user;
    if (user != null) await _saveFlag(_consentKey(user), true);
    _notify();
  }

  /// Starts recording: after check-in, or when the app opens during a shift. Safe to call again.
  Future<void> startShift() async {
    final user = _user;
    if (user == null) return;
    _onDuty = true;
    await _saveFlag(_dutyKey(user), true);
    _timer ??= Timer.periodic(uploadEvery, (_) => _tick());
    await _startStream();
    _notify();
    unawaited(flush());
  }

  /// Stops recording and sends what is queued. Call before checking out, so the last points count.
  Future<void> endShift() async {
    _onDuty = false;
    final user = _user;
    if (user != null) await _saveFlag(_dutyKey(user), false);
    await _stopStream();
    _locationProblem = null;
    await flush();
    if (_queue.isEmpty) _stopTimer();
    _notify();
  }

  /// Sends queued points, oldest first. While an upload runs, callers wait for it
  /// (a check-out must not go ahead of the last points).
  Future<void> flush() => _upload ??= _uploadQueue().whenComplete(() => _upload = null);

  Future<void> _uploadQueue() async {
    final user = _user;
    if (user == null || _queue.isEmpty) return;
    try {
      while (_queue.isNotEmpty && user == _user) {
        final batch = _queue.take(_maxBatch).toList();
        Map result;
        try {
          result = (await _api.post('/v1/attendance/tracking/fixes', body: {'fixes': batch})) as Map;
        } on ApiException catch (e) {
          if (e.status == 400 || e.status == 422) {
            // The server will never accept these points; they must not block the rest.
            _removeSent(batch);
            await _saveQueue();
            continue;
          }
          if (e.moduleDisabled) {
            await _stopModuleOff(user, e.message);
          } else if (e.status == 403) {
            _consent = false;
            await _saveFlag(_consentKey(user), false);
            _uploadProblem = 'Route recording is turned off for your account. Check in again to turn it on.';
          } else if (e.offline) {
            _uploadProblem = 'No internet: ${_queue.length} route point(s) are saved on the phone and will upload later.';
          } else {
            _uploadProblem = 'Route points are waiting to upload (${e.message}).';
          }
          break;
        }
        if (user != _user) return;
        _removeSent(batch);
        await _saveQueue();
        lastUploadAt = DateTime.now();
        _uploadProblem = null;
        if (result['onDuty'] == false && _onDuty) {
          // Checked out on another device, or the shift was closed on the server: stop recording.
          _onDuty = false;
          await _saveFlag(_dutyKey(user), false);
          await _stopStream();
        }
      }
    } finally {
      _notify();
    }
  }

  /// Removes exactly the points that were sent (new ones may have been added meanwhile).
  void _removeSent(List<Map<String, dynamic>> batch) {
    final sent = Set<Map<String, dynamic>>.identity()..addAll(batch);
    _queue.removeWhere(sent.contains);
  }

  Future<void> _tick() async {
    // A foreground service can start only while the app is on screen (Android 12 and later).
    if (_onDuty && _positions == null && _foreground) await _startStream();
    await flush();
    if (!_onDuty && _queue.isEmpty) _stopTimer();
  }

  Future<void> _startStream() async {
    if (_positions != null || !_onDuty) return;
    final issue = await _checkLocation();
    if (!_onDuty || _positions != null) return;
    _locationProblem = issue;
    if (issue != null) {
      _notify();
      return;
    }
    _positions = Geolocator.getPositionStream(locationSettings: _settings()).listen(
      _onPosition,
      onError: (Object e) {
        _positions = null;
        _locationProblem = 'Route recording paused: ${_describe(e)}';
        _notify();
      },
      cancelOnError: true,
    );
    _notify();
  }

  Future<void> _stopStream() async {
    final sub = _positions;
    _positions = null;
    await sub?.cancel();
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _stop() async {
    _onDuty = false;
    _stopTimer();
    await _stopStream();
  }

  void _onPosition(Position p) {
    if (!isWithinIndia(p.latitude, p.longitude)) {
      _locationProblem = 'Your phone reports a location outside India, so route points are not being saved.';
      _notify();
      return;
    }
    _locationProblem = null;
    lastPointAt = DateTime.now();
    if (!p.accuracy.isFinite || p.accuracy > _maxAccuracyMetres) {
      _notify();
      return; // Too vague to map; the server would drop it.
    }
    _queue.add({
      'lat': p.latitude,
      'lng': p.longitude,
      'accuracy': p.accuracy,
      if (p.speed.isFinite && p.speed >= 0) 'speed': p.speed,
      if (p.heading.isFinite && p.heading >= 0) 'heading': p.heading,
      if (p.altitude.isFinite) 'altitude': p.altitude,
      'recordedAt': p.timestamp.toUtc().toIso8601String(),
      'source': _foreground ? 'foreground' : 'background',
    });
    // Keep the newest points when the phone has been offline for very long (not while a batch is out).
    if (_queue.length > _maxQueued && _upload == null) _queue.removeRange(0, _queue.length - _maxQueued);
    unawaited(_saveQueue());
    _notify();
  }

  LocationSettings _settings() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        // Every 10 s: points close enough (under ~250 m at city and highway speeds) for the server to
        // snap the route onto the roads, as Google Maps does. Fused location (GPS + wifi + sensors).
        intervalDuration: const Duration(seconds: 10),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Eco Sor: on duty',
          notificationText: 'Your route is recorded until you check out.',
          notificationChannelName: 'Route recording on duty',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }
    return const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 10);
  }

  static Future<String?> _checkLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return 'Location is turned off, so your route is not being recorded. Turn on location (GPS).';
      }
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        return 'Location permission is off, so your route is not being recorded. Allow it in the app settings.';
      }
      if (await Geolocator.getLocationAccuracy() == LocationAccuracyStatus.reduced) {
        return 'Only approximate location is allowed, so your route cannot be recorded. Turn on "Use precise location" in the app settings.';
      }
    } catch (_) {
      // A phone without these checks: the stream reports any problem itself.
    }
    return null;
  }

  static String _describe(Object e) {
    if (e is LocationServiceDisabledException) return 'location is turned off.';
    if (e is PermissionDeniedException) return 'location permission was removed.';
    return e.toString();
  }

  static String _deviceLabel() {
    final label = '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
    return label.length > 80 ? label.substring(0, 80) : label;
  }

  // ------------------------------------------------------------ saved on the phone

  static String _queueKey(String user) => 'route.queue.$user';
  static String _dutyKey(String user) => 'route.onDuty.$user';
  static String _consentKey(String user) => 'route.consent.$user';

  /// Loads the person's queue and consent; returns whether they were on duty when the app last ran.
  Future<bool> _load(String user) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_queueKey(user));
      if (raw != null) {
        _queue = (jsonDecode(raw) as List<dynamic>).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
      _consent = prefs.getBool(_consentKey(user)) ?? false;
      return prefs.getBool(_dutyKey(user)) ?? false;
    } catch (e) {
      debugPrint('route: could not read saved points: $e');
      return false;
    }
  }

  Future<void> _saveQueue() async {
    final user = _user;
    if (user == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_queue.isEmpty) {
        await prefs.remove(_queueKey(user));
      } else {
        await prefs.setString(_queueKey(user), jsonEncode(_queue));
      }
    } catch (e) {
      debugPrint('route: could not save points: $e');
    }
  }

  Future<void> _saveFlag(String key, bool value) async {
    try {
      await (await SharedPreferences.getInstance()).setBool(key, value);
    } catch (e) {
      debugPrint('route: could not save $key: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      if (_onDuty && _positions == null) unawaited(_startStream());
      unawaited(flush());
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _stopTimer();
    unawaited(_stopStream());
    super.dispose();
  }
}
