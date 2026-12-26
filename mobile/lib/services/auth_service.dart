import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_service.dart';
import '../config/lead_features.dart';
import '../demo/demo_server.dart';
import '../models/user.dart';
import 'notification_service.dart';

/// Keeps the sign-in token encrypted, with a key that never leaves the phone (Android Keystore, iPhone Keychain).
class TokenVault {
  const TokenVault();

  static const _key = 'field_token';
  static const _storage = FlutterSecureStorage();

  /// Null when there is none, or when it cannot be opened any more (e.g. a backup restored on another phone).
  Future<String?> read() async {
    try {
      return await _storage.read(key: _key);
    } catch (_) {
      return null;
    }
  }

  /// False when the phone could not keep it.
  Future<bool> write(String token) async {
    try {
      await _storage.write(key: _key, value: token);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> clear() async {
    try {
      await _storage.delete(key: _key);
    } catch (_) {
      // Nothing there to remove.
    }
  }
}

class AuthService extends ChangeNotifier {
  final ApiService apiService;
  final TokenVault _vault;
  UserSession? _session;
  bool _initialized = false;
  String? _signOutReason;
  DateTime? _featuresAsked;

  static const _featuresKey = 'lead_features';

  /// Where versions before the vault kept the token, in the app's own files but not encrypted. Still used on
  /// the few phones whose encrypted storage does not work, so nobody has to sign in after every restart.
  static const _plainTokenKey = 'auth_token';

  // ignore: prefer_initializing_formals
  AuthService(this.apiService, {TokenVault vault = const TokenVault()}) : _vault = vault {
    // An expired or revoked login signs the agent out with an explanation.
    apiService.client.onUnauthorized = () {
      if (_session != null) {
        logout(reason: 'Your session has expired. Please sign in again.');
      }
    };
  }

  UserSession? get session => _session;
  bool get isAuthenticated => _session != null;
  bool get isInitialized => _initialized;

  /// Why the agent was signed out automatically, shown once on the login
  /// screen. Null for a normal sign-out.
  String? takeSignOutReason() {
    final reason = _signOutReason;
    _signOutReason = null;
    return reason;
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    var token = await _vault.read();
    final plain = prefs.getString(_plainTokenKey);
    if (plain != null) {
      // Someone who signed in with an older version stays signed in: the token moves to the vault.
      token = plain;
      await _keepToken(prefs, plain);
    }
    final sessionJson = prefs.getString('auth_session');

    if (token != null && sessionJson != null) {
      try {
        final Map<String, dynamic> data = jsonDecode(sessionJson);
        if (data['kind']?.toString() == 'field') {
          _session = UserSession.fromFieldJson(data, token);
          apiService.setToken(token);
          LeadFeatures.current = _savedFeatures(prefs);
          NotificationService.instance.attachUser(apiService);
        } else {
          // A Super Admin login saved by an older version: the app is now for
          // field staff only, so sign it out.
          await _forget(prefs);
        }
      } catch (_) {
        await _forget(prefs);
      }
    }
    _initialized = true;
    notifyListeners();
    unawaited(refreshFeatures());
  }

  Future<void> _keepToken(SharedPreferences prefs, String token) async {
    if (await _vault.write(token)) {
      await prefs.remove(_plainTokenKey);
    } else {
      await prefs.setString(_plainTokenKey, token);
    }
  }

  Future<void> _forget(SharedPreferences prefs) async {
    await _vault.clear();
    await prefs.remove(_plainTokenKey);
    await prefs.remove('auth_session');
  }

  LeadFeatures _savedFeatures(SharedPreferences prefs) {
    try {
      return LeadFeatures.fromJson(jsonDecode(prefs.getString(_featuresKey) ?? 'null'));
    } catch (_) {
      return const LeadFeatures();
    }
  }

  Future<void> _keepFeatures(Object? features) async {
    LeadFeatures.current = LeadFeatures.fromJson(features);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_featuresKey, jsonEncode(LeadFeatures.fromJson(features).toJson()));
  }

  /// Asks the server which visit steps it has: that may have changed since the agent signed in. Runs at every
  /// start and when the app comes back, at most once in ten minutes. Without a connection the last answer stays.
  Future<void> refreshFeatures() async {
    final asked = _featuresAsked;
    if (demoMode || _session == null || (asked != null && DateTime.now().difference(asked) < const Duration(minutes: 10))) return;
    _featuresAsked = DateTime.now();
    try {
      final me = await apiService.fieldMe();
      if (_session != null) await _keepFeatures(me['features']);
    } catch (_) {
      _featuresAsked = null;
    }
  }

  Future<void> loginField(String phone, String password) async {
    final res = await apiService.fieldLogin(phone, password);
    final token = res['token']?.toString() ?? '';
    final session = UserSession.fromFieldJson(res, token);

    _session = session;
    apiService.setToken(token);
    await _keepFeatures(res['features']);
    _featuresAsked = DateTime.now();
    NotificationService.instance.attachUser(apiService);

    final prefs = await SharedPreferences.getInstance();
    await _keepToken(prefs, token);
    await prefs.setString(
      'auth_session',
      jsonEncode({
        'kind': 'field',
        'role': session.role,
        'user': {
          'id': session.id,
          'name': session.name,
          'phone': session.phone,
          'district': session.district,
          'state': session.state,
          'role': session.role,
          'employeeCode': session.employeeCode,
          'email': session.email,
        },
      }),
    );

    notifyListeners();
  }

  Future<void> logout({String? reason}) async {
    _signOutReason = reason;
    // Remove this device's push token while the sign-in is still valid. An
    // expired session (reason set) can no longer authenticate, so skip the call.
    await NotificationService.instance.detachUser(callBackend: reason == null);
    _session = null;
    apiService.setToken(null);
    LeadFeatures.current = const LeadFeatures();
    _featuresAsked = null;

    final prefs = await SharedPreferences.getInstance();
    await _forget(prefs);
    await prefs.remove(_featuresKey);

    notifyListeners();
  }
}
