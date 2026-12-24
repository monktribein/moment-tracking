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
  testWidgets('support manager: home tile opens Complaints, search works, an engineer row opens that engineer\'s jobs, the day load shows', (tester) async {
    final container = await _signIn(tester);
    await tester.tap(find.text('Waiting for an engineer'));
    await pumpFor(tester);
    expect(find.text('Waiting'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Search complaint no., customer or serial no.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Mohan');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await pumpFor(tester);
    expect(tester.takeException(), isNull);

    container.read(routerProvider).go('/');
    await pumpFor(tester);
    await tester.scrollUntilVisible(find.text('My engineers'), 300, scrollable: find.byType(Scrollable).first);
    await tester.pump();
    final row = find.byType(ListTile).first;
    await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(row);
    await pumpFor(tester);
    expect(find.textContaining('· jobs'), findsOneWidget);

    container.read(routerProvider).go('/tickets');
    await pumpFor(tester);
    container.read(routerProvider).push('/tickets/c1');
    await pumpFor(tester);
    await tester.tap(find.text('Assign engineer'));
    await pumpFor(tester);
    await tester.tap(find.byType(RadioListTile<String>).first);
    await pumpFor(tester);
    expect(find.textContaining('on '), findsWidgets);
    expect(find.textContaining('Free on').evaluate().length + find.textContaining('Already has').evaluate().length, 1);
  });

  testWidgets('support manager: sees the complaints, opens one waiting for an engineer and assigns it', (tester) async {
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
    expect(find.text('Complaints'), findsWidgets);
    container.read(routerProvider).go('/tickets');
    await pumpFor(tester);
    expect(find.text('Waiting'), findsOneWidget);
    expect(find.text('Every complaint has an engineer.'), findsNothing);
    // c1 is the demo complaint that is still open.
    container.read(routerProvider).push('/tickets/c1');
    await pumpFor(tester);
    expect(find.text('Not assigned yet'), findsOneWidget);
    await tester.tap(find.text('Assign engineer'));
    await pumpFor(tester);
    expect(find.text('Assign an engineer'), findsOneWidget);
    await tester.tap(find.text('Send to engineer'));
    await pumpFor(tester, 2);
    expect(find.text('Choose an engineer first.'), findsOneWidget);
    await tester.tap(find.byType(RadioListTile<String>).first);
    await tester.pump();
    await tester.tap(find.text('Send to engineer'));
    await pumpFor(tester);
    expect(find.text('Assign an engineer'), findsNothing);
  });
}
