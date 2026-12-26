import 'dart:io';

import 'package:dio/dio.dart';
import 'package:eco_core/eco_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';

/// Every save of a signed-in person carries a key, so the server does it once however often it is sent.
void main() {
  Future<ApiClient> client(FakeServer server) async {
    final store = TokenStore(inMemory: true);
    await store.write('token');
    return ApiClient(store, adapter: server);
  }

  Object? key(RequestOptions r) => r.headers['Idempotency-Key'];
  DioException broken(RequestOptions r) => DioException(requestOptions: r, type: DioExceptionType.connectionError, error: const SocketException('gone'));

  test('a save has a key, a read and a sign-in have none', () async {
    final server = FakeServer((_) => {'success': true, 'data': {}});
    final api = await client(server);
    await api.post('/v1/visits', body: {'a': 1});
    await api.patch('/v1/visits/1', body: {'a': 1});
    await api.put('/v1/settings', body: {'a': 1});
    await api.delete('/v1/visits/1');
    await api.get('/v1/visits/1');
    await api.post('/v1/auth/login', body: {'a': 1}, auth: false);
    await api.post('/v1/attendance/tracking/fixes', body: {'fixes': <Object>[]});
    expect([for (final c in server.calls) key(c) != null], [true, true, true, true, false, false, false]);
    expect({for (final c in server.calls.take(4)) key(c)}, hasLength(4));
  });

  test('two taps are one save, and the next save has a new key', () async {
    final server = FakeServer((_) => Future.delayed(const Duration(milliseconds: 20), () => {'success': true, 'data': {'id': 'v1'}}));
    final api = await client(server);
    final answers = await Future.wait([api.post('/v1/visits', body: {'a': 1}), api.post('/v1/visits', body: {'a': 1})]);
    expect(answers, [{'id': 'v1'}, {'id': 'v1'}]);
    expect(server.calls, hasLength(1));
    await api.post('/v1/visits', body: {'a': 1});
    expect(key(server.calls[1]), isNot(key(server.calls[0])));
  });

  test('after a lost answer the same save goes out under the same key, another one does not', () async {
    var lost = true;
    final server = FakeServer((r) => lost ? throw broken(r) : {'success': true, 'data': {}});
    final api = await client(server);
    await expectLater(api.post('/v1/visits', body: {'a': 1}), throwsA(isA<ApiException>().having((e) => e.offline, 'offline', isTrue)));
    lost = false;
    await api.post('/v1/visits', body: {'a': 2});
    await api.post('/v1/visits', body: {'a': 1});
    expect(key(server.calls[1]), isNot(key(server.calls[0])));
    expect(key(server.calls[2]), key(server.calls[0]));
  });

  test('a refused save starts anew', () async {
    var refuse = true;
    final server = FakeServer((_) => refuse ? answerWith({'success': false, 'message': 'Not today'}, 400) : {'success': true, 'data': {}});
    final api = await client(server);
    await expectLater(api.post('/v1/visits', body: {'a': 1}), throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Not today')));
    refuse = false;
    await api.post('/v1/visits', body: {'a': 1});
    expect(key(server.calls[1]), isNot(key(server.calls[0])));
  });

  test("a form's own key wins", () async {
    final server = FakeServer((_) => {'success': true, 'data': {}});
    final api = await client(server);
    await api.post('/v1/visits', body: {'a': 1}, headers: {'Idempotency-Key': 'form-key-1'});
    expect(key(server.calls.single), 'form-key-1');
  });

  test('a file is read once and sent whole at each try', () async {
    final file = File('${Directory.systemTemp.createTempSync('eco').path}/p.jpg')..writeAsBytesSync(List.filled(5000, 7));
    addTearDown(() => file.parent.deleteSync(recursive: true));
    var lost = true;
    final server = FakeServer((r) => lost ? throw broken(r) : {'success': true, 'data': {'key': 'k'}});
    final api = await client(server);
    await expectLater(api.uploadPrivate(file, 'receipt'), throwsA(isA<ApiException>()));
    lost = false;
    expect(await api.uploadPrivate(file, 'receipt'), 'k');
    expect(key(server.calls[1]), key(server.calls[0]));
    expect([for (final c in server.calls) (c.data as FormData).files.single.value.length], [5000, 5000]);
  });

  test('a read is tried a second time after the connection broke off or the server restarted', () async {
    var n = 0;
    final server = FakeServer((r) => n++ == 0 ? throw broken(r) : pageOf([{'id': 1}], r));
    final api = await client(server);
    expect((await api.page('/v1/visits')).items, hasLength(1));
    expect(server.calls, hasLength(2));

    n = 0;
    server.calls.clear();
    server.answer = (r) => n++ == 0 ? answerWith({'message': 'restarting'}, 503) : {'success': true, 'data': 5};
    expect(await api.get('/v1/x'), 5);

    server.calls.clear();
    server.answer = (r) => answerWith({'message': 'No'}, 403);
    await expectLater(api.get('/v1/x'), throwsA(isA<ApiException>()));
    expect(server.calls, hasLength(1));
  });

  test('a slow server is not called "no internet"', () async {
    final api = await client(FakeServer((r) => throw DioException(requestOptions: r, type: DioExceptionType.receiveTimeout)));
    final e = await api.get('/v1/x').then<Object?>((_) => null, onError: (Object e) => e) as ApiException;
    expect((e.timedOut, e.offline), (true, true));
    expect(e.message, contains('taking too long'));
    expect(saveProblem(e), contains('press the button again in a minute'));
    expect(saveProblem(ApiException('x', offline: true)), contains('No internet'));
    expect(saveProblem(Exception('Choose a photo')), 'Choose a photo');
  });
}
