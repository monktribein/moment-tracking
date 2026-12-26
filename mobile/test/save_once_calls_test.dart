import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:movement_tracking/api/api_client.dart';
import 'package:movement_tracking/api/api_service.dart';

http.Response _ok([Object? data = const {}]) => http.Response(jsonEncode({'success': true, 'data': data}), 200);

/// A client whose server is [answer]; every request is noted in [seen].
ApiClient _client(Future<http.Response> Function(http.Request) answer, List<http.Request> seen, {String? token = 'tok'}) => ApiClient(
  baseUrl: 'https://api.test/api',
  token: token,
  client: MockClient((req) {
    seen.add(req);
    return answer(req);
  }),
);

String? _key(http.Request r) => r.headers['Idempotency-Key'];

void main() {
  test('every save of a signed-in person carries its own key; signing in carries none', () async {
    final seen = <http.Request>[];
    final client = _client((_) async => _ok(), seen);
    await client.post('/a', body: {'n': 1});
    await client.put('/a', body: {'n': 1});
    await client.delete('/a');
    expect(seen.map(_key).toSet(), hasLength(3));
    expect(seen.map(_key), everyElement(matches(RegExp(r'^[0-9a-f-]{36}$'))));

    final before = <http.Request>[];
    await _client((_) async => _ok(), before, token: null).post('/auth/login', body: {'phone': '9000000001'});
    expect(_key(before.single), isNull);
  });

  test('a save whose answer was lost is sent again under the same key, a finished one is not', () async {
    final seen = <http.Request>[];
    var broken = true;
    final client = _client((_) async => broken ? throw http.ClientException('Connection reset') : _ok(), seen);
    await expectLater(client.post('/leads', body: {'name': 'Shop'}), throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 0)));
    broken = false;
    await client.post('/leads', body: {'name': 'Shop'});
    await client.post('/leads', body: {'name': 'Shop'});
    expect(seen, hasLength(3), reason: 'a save is never repeated by itself');
    expect(_key(seen[1]), _key(seen[0]));
    expect(_key(seen[2]), isNot(_key(seen[1])));
  });

  test('a refused save starts over with a new key', () async {
    final seen = <http.Request>[];
    final client = _client((_) async => http.Response(jsonEncode({'success': false, 'message': 'The phone number is missing.'}), 400), seen);
    for (var i = 0; i < 2; i++) {
      await expectLater(client.post('/leads', body: {'name': 'Shop'}), throwsA(isA<ApiException>().having((e) => e.message, 'message', 'The phone number is missing.')));
    }
    expect(_key(seen[1]), isNot(_key(seen[0])));
  });

  test('a double tap saves once', () async {
    final seen = <http.Request>[];
    final answer = Completer<http.Response>();
    final client = _client((_) => answer.future, seen);
    final first = client.post('/attendance/check-in', body: {'lat': 27.49});
    final second = client.post('/attendance/check-in', body: {'lat': 27.49});
    answer.complete(_ok({'id': 'a1'}));
    expect(await first, {'id': 'a1'});
    expect(await second, {'id': 'a1'});
    expect(seen, hasLength(1));
  });

  test('route points need no key: the server ignores the ones it has', () async {
    final seen = <http.Request>[];
    await ApiService(_client((_) async => _ok({'accepted': 1, 'totalKm': 0}), seen)).fieldRecordFixes([
      {'lat': 27.49, 'lng': 77.67, 'recordedAt': '2026-12-25T05:00:00.000Z'},
    ]);
    expect(_key(seen.single), isNull);
  });

  test('a read is tried a second time when the connection broke off, not when the server refused it', () async {
    final seen = <http.Request>[];
    final client = _client((_) async => seen.length == 1 ? throw http.ClientException('Connection closed') : _ok([1, 2]), seen);
    expect(await client.get('/leads'), [1, 2]);
    expect(seen, hasLength(2));

    final refused = <http.Request>[];
    await expectLater(_client((_) async => http.Response('{"message":"No"}', 403), refused).get('/leads'), throwsA(isA<ApiException>()));
    expect(refused, hasLength(1));
  });
}
