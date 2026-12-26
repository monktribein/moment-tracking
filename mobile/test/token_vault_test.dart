import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:movement_tracking/api/api_client.dart';
import 'package:movement_tracking/api/api_service.dart';
import 'package:movement_tracking/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _user = {'id': 'agent-1', 'name': 'Test Agent', 'phone': '9000000001', 'role': 'field_agent'};

/// A phone whose encrypted storage does not work.
class _BrokenVault extends TokenVault {
  const _BrokenVault();
  @override
  Future<String?> read() async => null;
  @override
  Future<bool> write(String token) async => false;
  @override
  Future<void> clear() async {}
}

AuthService _auth({TokenVault vault = const TokenVault()}) => AuthService(
  ApiService(
    ApiClient(
      baseUrl: 'https://api.test/api',
      client: MockClient(
        (req) async => http.Response(
          jsonEncode({
            'success': true,
            'data': req.url.path.endsWith('/auth/login') ? {'token': 'new-token', 'user': _user} : <String, Object?>{},
          }),
          200,
        ),
      ),
    ),
  ),
  vault: vault,
);

Future<String?> _kept() => const FlutterSecureStorage().read(key: 'field_token');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  /// Everything the app wrote outside the encrypted storage.
  Future<String> plain() async {
    final prefs = await SharedPreferences.getInstance();
    return [for (final k in prefs.getKeys()) '$k=${prefs.get(k)}'].join('\n');
  }

  test('the sign-in token is kept encrypted only, and a restart finds it', () async {
    await _auth().loginField('9000000001', '1234');
    expect(await _kept(), 'new-token');
    expect(await plain(), allOf(contains('Test Agent'), isNot(contains('new-token'))));

    final restarted = _auth();
    await restarted.init();
    expect(restarted.session?.name, 'Test Agent');
    expect(restarted.apiService.client.token, 'new-token');
  });

  test('someone who signed in with an older version stays signed in, and the token moves', () async {
    SharedPreferences.setMockInitialValues({
      'auth_token': 'old-token',
      'auth_session': jsonEncode({'kind': 'field', 'role': 'field_agent', 'user': _user}),
    });
    final auth = _auth();
    await auth.init();
    expect(auth.isAuthenticated, isTrue);
    expect(auth.apiService.client.token, 'old-token');
    expect(await _kept(), 'old-token');
    expect(await plain(), isNot(contains('old-token')));
  });

  test('on a phone whose encrypted storage does not work, people still stay signed in', () async {
    await _auth(vault: const _BrokenVault()).loginField('9000000001', '1234');
    final restarted = _auth(vault: const _BrokenVault());
    await restarted.init();
    expect(restarted.apiService.client.token, 'new-token');

    // Once the storage works again, the token moves there.
    final repaired = _auth();
    await repaired.init();
    expect(repaired.isAuthenticated, isTrue);
    expect(await _kept(), 'new-token');
    expect(await plain(), isNot(contains('new-token')));
  });

  test('signing out removes it everywhere', () async {
    final auth = _auth();
    await auth.loginField('9000000001', '1234');
    await auth.logout();
    expect(await _kept(), isNull);
    expect(await plain(), isNot(contains('token')));
    final restarted = _auth();
    await restarted.init();
    expect(restarted.isAuthenticated, isFalse);
  });
}
