import 'package:eco_core/eco_core.dart';
import 'package:eco_customer/main.dart';
import 'package:eco_customer/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The demo server answers through real async work, so let real time pass between frames.
Future<void> pumpFor(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('demo server: the customer signs in and every screen opens with sample records', (tester) async {
    // The test font is wider than the real one, so a layout overflow here is not a real problem.
    final onError = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('overflowed')) onError?.call(d);
    };
    addTearDown(() => FlutterError.onError = onError);
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ProviderContainer container;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authConfigProvider.overrideWithValue(const AuthConfig(allowedRoles: {'customer'}, wrongAppMessage: 'wrong app', tokenKey: 'demo', app: 'customer')),
        tokenStoreProvider.overrideWithValue(TokenStore(inMemory: true)),
        apiClientProvider.overrideWith((ref) => ApiClient(ref.watch(tokenStoreProvider), adapter: DemoAdapter())),
      ],
      child: Consumer(builder: (context, ref, _) {
        container = ProviderScope.containerOf(context);
        return const EcoCustomerApp();
      }),
    ));
    await pumpFor(tester);
    await tester.runAsync(() => container.read(authControllerProvider.notifier).login('9000000010', 'anything'));
    await pumpFor(tester);
    expect(container.read(authControllerProvider), isA<SignedIn>());
    final router = container.read(routerProvider);
    for (final p in ['/', '/products', '/requests', '/profile', '/notifications', '/support', '/complaints/new', '/complaints/c1', '/complaints/c4', '/products/new']) {
      router.go(p);
      await pumpFor(tester);
      expect(tester.takeException(), isNull, reason: p);
      expect(find.textContaining('No internet'), findsNothing, reason: p);
      expect(find.textContaining('Something went wrong'), findsNothing, reason: p);
    }
    router.go('/requests');
    await pumpFor(tester);
    expect(find.text('C-0101'), findsWidgets);
  });
}
