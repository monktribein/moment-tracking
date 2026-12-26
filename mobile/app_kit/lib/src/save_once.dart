import 'dart:math';

/// A new random key for one save (a version 4 UUID).
String newSaveKey() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();
  return [hex.substring(0, 8), hex.substring(8, 12), hex.substring(12, 16), hex.substring(16, 20), hex.substring(20)].join('-');
}

/// Makes every save happen once.
///
/// Each save carries a key (the `Idempotency-Key` header), and the server does a save it has already done
/// under that key only once. So a second tap while the first is on its way shares its answer, and pressing
/// the button again after the answer was lost (a weak connection, a restart) repeats the same key instead
/// of saving a second copy.
class SaveOnce {
  SaveOnce({this.remember = const Duration(minutes: 30), DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  /// How long a save whose answer never came keeps its key. The server knows a key for a day.
  final Duration remember;
  final DateTime Function() _clock;

  final _running = <String, Future<Object?>>{};
  final _unanswered = <String, (String key, DateTime at)>{};

  /// Runs [send] with the key for [what]: who saves what and where, as text. The same text is the same save.
  /// [unsure] tells if an error leaves it open whether the server did the save.
  Future<T> run<T>(String what, Future<T> Function(String key) send, {required bool Function(Object error) unsure}) {
    final running = _running[what];
    if (running != null) return running.then((v) => v as T);

    final before = _unanswered.remove(what);
    final key = before != null && _clock().difference(before.$2) < remember ? before.$1 : newSaveKey();
    final answer = Future<T>.sync(() => send(key)).then(
      (value) {
        _running.remove(what);
        return value;
      },
      onError: (Object error, StackTrace trace) {
        _running.remove(what);
        if (unsure(error)) {
          _unanswered[what] = (key, _clock());
          if (_unanswered.length > 30) _unanswered.remove(_unanswered.keys.first);
        }
        Error.throwWithStackTrace(error, trace);
      },
    );
    _running[what] = answer;
    return answer;
  }
}

/// A read, tried once more when [dropped] says the connection broke off or the server was just restarting.
Future<T> readTwice<T>(Future<T> Function() read, {required bool Function(Object error) dropped, Duration wait = const Duration(milliseconds: 800)}) async {
  try {
    return await read();
  } catch (error) {
    if (!dropped(error)) rethrow;
    await Future<void>.delayed(wait);
    return read();
  }
}
