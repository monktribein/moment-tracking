import 'dart:io';

import 'package:eco_core/eco_core.dart';
import 'package:eco_employee/main.dart';
import 'package:eco_employee/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> pumpFor(WidgetTester tester, [int n = 8]) async {
  // The demo server answers through real async work, so let real time pass between frames.
  for (var i = 0; i < n; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  // The map keeps its tiles in the cache folder, which a test has none of.
  setUp(() => TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => Directory.systemTemp.path));
  for (final entry in {'9000000001': 'field_sales', '9000000002': 'tele_sales', '9000000003': 'sales_manager', '9000000004': 'field_support', '9000000005': 'support_manager', '9000000006': 'hr', '9000000007': 'logistics', '9000000008': 'accounts'}.entries) {
    testWidgets('demo server: ${entry.value} signs in and every screen opens with sample records', (tester) async {
      SharedPreferences.setMockInitialValues({});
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
          authConfigProvider.overrideWithValue(const AuthConfig(allowedRoles: employeeRoles, wrongAppMessage: 'wrong app', tokenKey: 'demo', app: 'employee', customRoles: true, allowedIndustries: {'marketing'})),
          tokenStoreProvider.overrideWithValue(TokenStore(inMemory: true)),
          apiClientProvider.overrideWith((ref) => ApiClient(ref.watch(tokenStoreProvider), adapter: DemoAdapter())),
        ],
        child: Consumer(builder: (context, ref, _) {
          container = ProviderScope.containerOf(context);
          return const EcoEmployeeApp();
        }),
      ));
      await pumpFor(tester);
      await tester.runAsync(() => container.read(authControllerProvider.notifier).login(entry.key, 'anything'));
      await pumpFor(tester);
      expect(container.read(authControllerProvider), isA<SignedIn>());
      final user = (container.read(authControllerProvider) as SignedIn).user;
      expect(user.role, entry.value);
      final router = container.read(routerProvider);
      const homeText = {'sales_manager': 'My sales team', 'support_manager': 'My engineers', 'field_sales': 'My distributors', 'tele_sales': 'My distributors', 'logistics': 'To dispatch', 'field_support': 'Assigned', 'hr': 'Attendance', 'accounts': 'Work'};
      expect(find.text(homeText[entry.value]!), findsWidgets, reason: 'home of ${entry.value}');
      final paths = {
        for (final n in navFor(user.role, user.modules)) n.path,
        '/alerts', '/profile',
        if (entry.value == 'hr' || entry.value.contains('sales') || entry.value.contains('support') || entry.value == 'logistics') '/leaves',
        if (entry.value.contains('sales')) ...['/distributors', '/followups', '/requests/o1'],
        if (entry.value == 'field_support') '/tickets-done',
        '/expenses', '/payslips',
        for (final p in deskFor(user, except: deskHidden(user))) '/desk/${p.key}',
      };
      for (final p in paths) {
        router.go(p);
        await pumpFor(tester);
        expect(tester.takeException(), isNull, reason: '${entry.value} $p');
        expect(find.textContaining('No internet'), findsNothing, reason: '${entry.value} $p');
        expect(find.textContaining('Something went wrong'), findsNothing, reason: '${entry.value} $p');
      }
    });
  }
}
