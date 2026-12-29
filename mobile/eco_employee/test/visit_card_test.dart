import 'package:eco_core/eco_core.dart';
import 'package:eco_employee/main.dart';
import 'package:eco_employee/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> pumpFor(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<ProviderContainer> _signIn(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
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
      authConfigProvider.overrideWithValue(const AuthConfig(allowedRoles: {'field_sales', 'tele_sales', 'sales_manager', 'field_support', 'support_manager', 'hr', 'logistics'}, wrongAppMessage: 'wrong app', tokenKey: 'demo', app: 'employee')),
      tokenStoreProvider.overrideWithValue(TokenStore(inMemory: true)),
      apiClientProvider.overrideWith((ref) => ApiClient(ref.watch(tokenStoreProvider), adapter: DemoAdapter())),
    ],
    child: Consumer(builder: (context, ref, _) {
      container = ProviderScope.containerOf(context);
      return const EcoEmployeeApp();
    }),
  ));
  await pumpFor(tester);
  await tester.runAsync(() => container.read(authControllerProvider.notifier).login('9000000005', 'anything'));
  await pumpFor(tester);
  return container;
}

void main() {
  testWidgets('ticket detail: the engineer sees the visit day, address, customer and the manager\'s note', (tester) async {
    final container = await _signIn(tester);
    container.read(routerProvider).go('/tickets/c2');
    await pumpFor(tester);
    expect(find.text('Your visit'), findsOneWidget);
    expect(find.text('Visit on'), findsOneWidget);
    expect(find.text('Call before reaching. Shop is next to the bus stand.'), findsOneWidget);
    expect(find.text('Directions'), findsOneWidget);
    expect(find.text('Call customer'), findsOneWidget);
    // Its warranty has ended, although it was approved once.
    expect(find.textContaining('Out of warranty · Ended on'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
