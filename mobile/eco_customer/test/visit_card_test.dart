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


Future<ProviderContainer> _signIn(WidgetTester tester) async {
  final onError = FlutterError.onError;
  FlutterError.onError = (d) {
    if (!d.exceptionAsString().contains('overflowed')) onError?.call(d);
  };
  addTearDown(() => FlutterError.onError = onError);
  tester.view.physicalSize = const Size(360, 1600);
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
  return container;
}

void main() {
  testWidgets('complaint detail: the customer sees the engineer, the visit day, the note, and how it is closed', (tester) async {
    final container = await _signIn(tester);
    container.read(routerProvider).go('/complaints/c2');
    await pumpFor(tester);
    expect(find.text('Your field agent'), findsOneWidget);
    expect(find.text('Ravi Kumar'), findsWidgets);
    expect(find.text('Visit on'), findsOneWidget);
    expect(find.text('Call before reaching. Shop is next to the bus stand.'), findsOneWidget);
    expect(find.textContaining('The field agent closes the request with it'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('complaint detail: a request with no engineer says the dealer will assign one', (tester) async {
    final container = await _signIn(tester);
    container.read(routerProvider).go('/complaints/c1');
    await pumpFor(tester);
    expect(find.textContaining('reached the dealer'), findsOneWidget);
    expect(find.text('Your engineer'), findsNothing);
  });
}
