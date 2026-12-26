import 'dart:async';

import 'package:app_kit/app_kit.dart';
import 'package:flutter_test/flutter_test.dart';

class _Lost implements Exception {}

class _Refused implements Exception {}

bool _unsure(Object e) => e is _Lost;

void main() {
  test('a key is a version 4 UUID and never the same twice', () {
    final keys = {for (var i = 0; i < 500; i++) newSaveKey()};
    expect(keys, hasLength(500));
    for (final key in keys) {
      expect(key, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    }
  });

  test('a second tap while the save is on its way shares its answer', () async {
    final once = SaveOnce();
    final answer = Completer<String>();
    var sent = 0;
    Future<String> save() => once.run('me POST /orders {"a":1}', (_) {
          sent++;
          return answer.future;
        }, unsure: _unsure);
    final both = Future.wait([save(), save()]);
    answer.complete('order 1');
    expect(await both, ['order 1', 'order 1']);
    expect(sent, 1);
  });

  test('a save whose answer was lost is repeated with its key, a new one gets a new key', () async {
    final once = SaveOnce();
    final keys = <String>[];
    Future<void> save(String what, {bool lost = false}) => once.run(what, (key) async {
          keys.add(key);
          if (lost) throw _Lost();
        }, unsure: _unsure);
    await expectLater(save('order a', lost: true), throwsA(isA<_Lost>()));
    await expectLater(save('order a', lost: true), throwsA(isA<_Lost>()));
    await save('order b');
    await save('order a');
    await save('order a'); // the same order once more, on purpose
    expect(keys[0], keys[1]);
    expect(keys[3], keys[0]);
    expect({keys[0], keys[2], keys[4]}, hasLength(3));
  });

  test('a save the server refused starts again with a new key', () async {
    final once = SaveOnce();
    final keys = <String>[];
    Future<void> save(bool refuse) => once.run('order a', (key) async {
          keys.add(key);
          if (refuse) throw _Refused();
        }, unsure: _unsure);
    await expectLater(save(true), throwsA(isA<_Refused>()));
    await save(false);
    expect(keys[0], isNot(keys[1]));
  });

  test('a lost save is forgotten after a while', () async {
    var now = DateTime(2026, 1, 1, 10);
    final once = SaveOnce(clock: () => now);
    final keys = <String>[];
    Future<void> save() => once.run('order a', (key) async {
          keys.add(key);
          throw _Lost();
        }, unsure: _unsure);
    await expectLater(save(), throwsA(isA<_Lost>()));
    now = now.add(const Duration(minutes: 31));
    await expectLater(save(), throwsA(isA<_Lost>()));
    expect(keys[0], isNot(keys[1]));
  });

  test('a save that fails before it is sent can be tried again', () async {
    final once = SaveOnce();
    var tries = 0;
    Future<int> save() => once.run('order a', (_) {
          if (++tries == 1) throw _Refused();
          return Future.value(tries);
        }, unsure: _unsure);
    await expectLater(save(), throwsA(isA<_Refused>()));
    expect(await save(), 2);
  });

  test('a read is tried twice only when the connection broke off', () async {
    var reads = 0;
    Future<String> read(Object error) async {
      if (++reads == 1) throw error;
      return 'list';
    }

    expect(await readTwice(() => read(_Lost()), dropped: _unsure, wait: Duration.zero), 'list');
    reads = 0;
    await expectLater(readTwice(() => read(_Refused()), dropped: _unsure, wait: Duration.zero), throwsA(isA<_Refused>()));
    expect(reads, 1);
  });
}
