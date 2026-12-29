import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';

/// Where the sign-in token is kept (the Android Keystore; a fake in tests).
abstract class TokenVault {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> clear();
}

class SecureVault implements TokenVault {
  static const _key = 'admin_token';
  final _storage = const FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);
  @override
  Future<void> write(String token) => _storage.write(key: _key, value: token);
  @override
  Future<void> clear() => _storage.delete(key: _key);
}

/// The signed-in console administrator: a company Super Admin or the platform owner.
class Session extends ChangeNotifier {
  Session(this.api, {TokenVault? vault}) : vault = vault ?? SecureVault() {
    api.onUnauthorized = (reason) => signOut(reason: reason);
  }

  final Api api;
  final TokenVault vault;

  bool loading = true;
  Json? profile;
  String? notice;

  /// A saved login that could not be checked (offline): offer a retry.
  String? restoreError;

  bool get signedIn => profile != null;
  String get name => '${profile?['name'] ?? ''}';
  String get email => '${profile?['email'] ?? ''}';
  bool get isPlatformOwner => profile?['role'] == 'platform_owner';
  Json? get company => profile?['company'] is Map ? Json.from(profile!['company'] as Map) : null;
  String get companyName => '${company?['name'] ?? (isPlatformOwner ? 'Platform' : '')}';
  /// Every company this Super Admin may open (more than one shows a switch on My account).
  List<Json> get companies => [for (final c in (profile?['companies'] as List? ?? const []).whereType<Map>()) Json.from(c)];
  bool get isPharma => company?['industry'] == 'pharma';

  /// Same rule as the web console: no list from the server means every module.
  bool has(String module) {
    final modules = company?['modules'];
    if (modules is! List) return !isPharma || module.startsWith('pharma') || module == 'hr';
    return modules.contains(module);
  }

  Future<void> restore() async {
    loading = true;
    restoreError = null;
    notifyListeners();
    try {
      api.token = await vault.read();
      if (api.token != null) profile = await api.getMap('/auth/me');
    } on ApiException catch (e) {
      if (e.status != 401) restoreError = e.message;
    } catch (_) {
      api.token = null;
    }
    loading = false;
    notifyListeners();
  }

  Future<void> signIn(String email, String password) async {
    api.token = null;
    final res = await api.post('/auth/login', body: {'email': email.trim(), 'password': password});
    await _use(Json.from(res as Map));
  }

  /// Moves this login to another of its companies; the server answers with a new session.
  Future<void> switchCompany(String companyId) async {
    final res = await api.post('/auth/switch-company', body: {'companyId': companyId});
    await _use(Json.from(res as Map));
  }

  Future<void> _use(Json session) async {
    api.token = session['token'] as String;
    await vault.write(api.token!);
    profile = Json.from(session['admin'] as Map);
    notice = null;
    notifyListeners();
  }

  Future<void> changePassword(String current, String next) async {
    final res = await api.post('/auth/change-password', body: {'currentPassword': current, 'newPassword': next});
    if (res is Map && res['token'] is String) {
      api.token = res['token'] as String;
      await vault.write(api.token!);
      // The server forgot this phone with the old password: it is registered for push again.
      notifyListeners();
    }
  }

  Future<void> signOut({String? reason}) async {
    api.token = null;
    profile = null;
    restoreError = null;
    notice = reason;
    notifyListeners();
    await vault.clear();
  }
}
