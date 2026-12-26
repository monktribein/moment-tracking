import 'dart:io';

import 'package:dio/dio.dart';
import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';

/// Opening an app in which someone is signed in already.
void main() {
  const me = {'success': true, 'data': {'id': 'u1', 'name': 'Test Person', 'role': 'admin', 'permissions': ['*']}};
  const storage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final tryAgain = find.text('Try again');

  DioException offline(RequestOptions r) => DioException(requestOptions: r, type: DioExceptionType.connectionError, error: const SocketException('gone'));
  DioException tooSlow(RequestOptions r) => DioException(requestOptions: r, type: DioExceptionType.receiveTimeout);

  Future<TokenStore> signedIn() async {
    final store = TokenStore(inMemory: true);
    await store.write('token');
    return store;
  }

  Future<void> open(WidgetTester tester, FakeServer server, TokenStore store) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authConfigProvider.overrideWithValue(const AuthConfig(allowedRoles: {'admin'}, wrongAppMessage: 'This app is for staff.')),
        apiClientProvider.overrideWithValue(ApiClient(store, adapter: server)),
      ],
      child: MaterialApp(
        theme: ecoTheme(),
        home: Consumer(
          builder: (context, ref, _) => switch (ref.watch(authControllerProvider)) {
            AuthLoading() => const SplashScreen(tagline: 'Test app'),
            SignedOut(:final message) => LoginScreen(title: 'Test sign in', message: message, onForgot: () {}),
            SignedIn(:final user) => Scaffold(body: Text('Home of ${user.name}')),
          },
        ),
      ),
    ));
    // A read is tried a second time after a moment.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  testWidgets('without a connection the sign-in is kept, and one tap opens the app', (tester) async {
    var online = false;
    final server = FakeServer((r) => online ? me : throw offline(r));
    final store = await signedIn();
    await open(tester, server, store);
    expect(find.textContaining('still signed in'), findsOneWidget);
    expect(await store.read(), 'token');

    // Still nothing: it says so again.
    await tester.tap(tryAgain);
    await tester.pump();
    expect(find.text('Checking…'), findsOneWidget);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(tryAgain, findsOneWidget);

    online = true;
    await tester.tap(tryAgain);
    await settle(tester);
    expect(find.text('Home of Test Person'), findsOneWidget);
  });

  testWidgets('a server that is slow or restarting does not end the sign-in', (tester) async {
    for (final answer in <Object? Function(RequestOptions)>[(r) => throw tooSlow(r), (_) => answerWith({'success': false, 'message': 'Restarting'}, 503)]) {
      final store = await signedIn();
      await open(tester, FakeServer(answer), store);
      expect(tryAgain, findsOneWidget);
      expect(await store.read(), 'token');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a sign-in the server refuses has ended, and the page says so', (tester) async {
    var online = false;
    final store = await signedIn();
    await open(tester, FakeServer((r) => online ? answerWith({'success': false, 'message': 'Unauthorized'}, 401) : throw offline(r)), store);
    online = true;
    await tester.tap(tryAgain);
    await settle(tester);
    expect(find.text('Your session has ended. Please sign in again.'), findsOneWidget);
    expect(tryAgain, findsNothing);
    expect(await store.read(), isNull);
  });

  testWidgets('a refused sign-in is explained when the app opens, too', (tester) async {
    await open(tester, FakeServer((_) => answerWith({'success': false, 'message': 'Unauthorized'}, 401)), await signedIn());
    expect(find.text('Your session has ended. Please sign in again.'), findsOneWidget);
    expect(tryAgain, findsNothing);
  });

  testWidgets('someone this app is not for is told so, with nothing to try again', (tester) async {
    final store = await signedIn();
    await open(tester, FakeServer((_) => {'success': true, 'data': {'id': 'u2', 'name': 'A Customer', 'role': 'customer'}}), store);
    expect(find.text('This app is for staff.'), findsOneWidget);
    expect(tryAgain, findsNothing);
    expect(await store.read(), isNull);
  });

  testWidgets('a phone whose secure storage does not work can still sign in', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(storage, (_) async => throw PlatformException(code: 'Exception encountered'));
    addTearDown(() => messenger.setMockMethodCallHandler(storage, null));
    final server = FakeServer((r) => r.path.endsWith('/login') ? {'success': true, 'data': {'token': 'token', 'user': me['data']}} : me);
    await open(tester, server, TokenStore());
    expect(find.text('Test sign in'), findsOneWidget);
    expect(tryAgain, findsNothing);

    await tester.enterText(find.byType(TextFormField).first, '9000000001');
    await tester.enterText(find.byType(TextFormField).last, '1234');
    await tester.tap(find.text('Sign in'));
    await settle(tester);
    expect(find.text('Home of Test Person'), findsOneWidget);
    expect(server.calls.last.headers['Authorization'], 'Bearer token');
  });
}
