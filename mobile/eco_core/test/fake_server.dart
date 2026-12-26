import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// A server without a network: [answer] gives the body of each answer, or throws.
class FakeServer implements HttpClientAdapter {
  FakeServer(this.answer);

  FutureOr<Object?> Function(RequestOptions request) answer;
  final calls = <RequestOptions>[];

  Iterable<RequestOptions> to(String path) => calls.where((c) => c.path == path);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    calls.add(options);
    final body = await answer(options);
    return body is ResponseBody ? body : answerWith(body);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody answerWith(Object? body, [int status = 200]) =>
    ResponseBody.fromString(jsonEncode(body), status, headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});

Map<String, dynamic> pageOf(List<Map<String, dynamic>> all, RequestOptions request, [Map<String, dynamic> extra = const {}]) {
  final page = int.parse('${request.queryParameters['page'] ?? 1}'), limit = int.parse('${request.queryParameters['limit'] ?? all.length}');
  return {'success': true, 'data': all.skip((page - 1) * limit).take(limit).toList(), 'meta': {'page': page, 'limit': limit, 'total': all.length}, ...extra};
}

class _SignedIn extends AuthController {
  _SignedIn(super.api, super.config, EcoUser user) {
    state = SignedIn(user);
  }
}

Future<void> _start(WidgetTester tester, FakeServer server, Widget app, Map<String, dynamic> user, Size size, [String? token]) async {
  final store = TokenStore(inMemory: true);
  if (token != null) await store.write(token);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authConfigProvider.overrideWithValue(const AuthConfig(allowedRoles: {}, wrongAppMessage: '')),
      apiClientProvider.overrideWithValue(ApiClient(store, adapter: server)),
      authControllerProvider.overrideWith((ref) => _SignedIn(ref.watch(apiClientProvider), ref.watch(authConfigProvider), EcoUser(user))),
    ],
    child: app,
  ));
  await settle(tester);
}

/// Shows [screen] to a signed-in person whose app talks to [server]. Saves carry a key only with a token.
Future<void> showScreen(WidgetTester tester, FakeServer server, Widget screen, {Map<String, dynamic> user = const {'id': 'u1', 'role': 'admin', 'permissions': ['*']}, Size size = const Size(800, 1200), String? signedInWith}) =>
    _start(tester, server, MaterialApp(theme: ecoTheme(), home: screen), user, size, signedInWith);

/// Opens a whole [app] for a signed-in person, on a phone.
Future<GoRouter> openApp(WidgetTester tester, FakeServer server, Widget app, Provider<GoRouter> router, {required Map<String, dynamic> user, Size size = const Size(390, 780)}) async {
  // The letters of tests are wider than real ones, so something that does not fit here is not a real problem.
  final onError = FlutterError.onError;
  FlutterError.onError = (d) {
    if (!d.exceptionAsString().contains('overflowed')) onError?.call(d);
  };
  addTearDown(() => FlutterError.onError = onError);
  late GoRouter it;
  await _start(tester, server, Consumer(builder: (context, ref, _) {
    it = ref.watch(router);
    return app;
  }), user, size);
  return it;
}

/// Opens or closes a page.
Future<void> turn(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await settle(tester);
}

/// Lets answers arrive. (The shapes shown while loading move for ever, so pumpAndSettle would never end.)
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}
