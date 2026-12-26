import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The sign-in token, kept in the platform's secure storage (Keystore / Keychain).
class TokenStore {
  TokenStore({String key = 'eco_token', bool inMemory = false})
      : _key = key,
        _inMemory = inMemory;

  final String _key;

  /// Demo mode: the sign-in lives only in memory.
  final bool _inMemory;
  static const _storage = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));
  String? _cache;

  /// Null when there is none, or when the phone cannot open it any more (e.g. its backup was restored on another phone).
  Future<String?> read() async => _cache ??= await _onPhone(() => _storage.read(key: _key));

  /// On a phone that cannot store it, the sign-in lasts until the app is closed.
  Future<void> write(String token) async {
    _cache = token;
    await _onPhone(() => _storage.write(key: _key, value: token));
  }

  Future<void> clear() async {
    _cache = null;
    await _onPhone(() => _storage.delete(key: _key));
  }

  Future<T?> _onPhone<T>(Future<T?> Function() use) async {
    if (_inMemory) return null;
    try {
      return await use();
    } catch (_) {
      return null;
    }
  }

  /// When the token expires (from its `exp` claim), or null if it cannot be read.
  static DateTime? expiryOf(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1])))) as Map<String, dynamic>;
      final exp = payload['exp'];
      return exp is num ? DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000) : null;
    } catch (_) {
      return null;
    }
  }
}
