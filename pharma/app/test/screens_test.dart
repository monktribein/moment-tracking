import 'dart:io';

import 'package:eco_core/eco_core.dart';
import 'package:eco_pharma/demo/demo_server.dart';
import 'package:eco_pharma/main.dart';
import 'package:eco_pharma/roles.dart';
import 'package:eco_pharma/router.dart';
import 'package:eco_pharma/screens/pharma/dcr_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> pumpFor(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<ProviderContainer> openApp(WidgetTester tester, String role, {Key? key}) async {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => Directory.systemTemp.path);
  SharedPreferences.setMockInitialValues({});
  late ProviderContainer container;
  await tester.pumpWidget(RepaintBoundary(
    key: key,
    child: ProviderScope(
      overrides: [
        authConfigProvider.overrideWithValue(const AuthConfig(allowedRoles: pharmaRoles, allowedIndustries: {'pharma'}, customRoles: true, wrongAppMessage: 'wrong app', tokenKey: 't', app: 'employee')),
        tokenStoreProvider.overrideWithValue(TokenStore(inMemory: true)),
        apiClientProvider.overrideWith((ref) => ApiClient(ref.watch(tokenStoreProvider), adapter: PharmaDemoAdapter())),
      ],
      child: Consumer(builder: (context, ref, _) {
        container = ProviderScope.containerOf(context);
        return const EcoPharmaApp();
      }),
    ),
  ));
  await pumpFor(tester);
  await tester.runAsync(() => container.read(authControllerProvider.notifier).login(pharmaDemoLogins.entries.firstWhere((e) => e.value == role).key, 'x'));
  await pumpFor(tester);
  return container;
}

/// The test font is wider than the real one, so a layout overflow here is not a real problem.
void ignoreOverflow() {
  final onError = FlutterError.onError;
  FlutterError.onError = (d) {
    if (!d.exceptionAsString().contains('overflowed')) onError?.call(d);
  };
  addTearDown(() => FlutterError.onError = onError);
}

void main() {
  setUpAll(() => initializeDateFormatting('en_IN'));

  testWidgets('demo: a manager approves a waiting report and it leaves the list', (tester) async {
    ignoreOverflow();
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = await openApp(tester, 'asm');
    c.read(routerProvider).go('/approvals');
    await pumpFor(tester);
    final before = find.byType(DcrTile).evaluate().length;
    expect(before, greaterThan(1));
    await tester.tap(find.byType(DcrTile).first);
    await pumpFor(tester);
    await tester.scrollUntilVisible(find.text('Approve'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Approve'));
    await pumpFor(tester);
    expect(find.byType(DcrTile).evaluate().length, before - 1);
    expect(tester.takeException(), isNull);
  });

  const desk = {
    'mr': <String>[],
    'asm': ['expenses', 'leaves', 'live', 'attendance'],
    'hr': ['expenses', 'leaves', 'live', 'attendance', 'employees', 'holidays', 'payroll', 'payroll-rules', 'reports'],
  };
  for (final role in desk.keys) {
    testWidgets('$role: home, tabs and work screens open', (tester) async {
      ignoreOverflow();
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = await openApp(tester, role);
      final me = (c.read(authControllerProvider) as SignedIn).user;
      expect([for (final p in deskFor(me)) p.key], desk[role]);
      final tabs = [for (final n in navFor(me)) n.path];
      expect(tabs.contains('/work'), role != 'mr');
      expect(tabs.contains('/doctors'), role == 'mr');
      for (final p in ['/', if (role != 'mr') '/work', '/attendance-page', '/expenses', '/leaves', '/payslips', '/profile', '/alerts', if (role != 'hr') ...['/visits', '/doctors-page', '/chemists', '/stockists', '/party/doctors/d1', '/party/chemists/c1', '/party/stockists/s1', '/party/chemists/c1/edit', '/visits/new', '/visits/v100', '/dcr-page', '/dcr/history', '/tour-plan'], if (role == 'asm') ...['/approvals', '/approvals/plan/tp2'], for (final k in desk[role]!) '/desk/$k']) {
        c.read(routerProvider).go(p);
        await pumpFor(tester);
        expect(tester.takeException(), isNull, reason: '$role $p');
        expect(find.textContaining('No internet'), findsNothing, reason: '$role $p');
        expect(find.textContaining('Something went wrong'), findsNothing, reason: '$role $p');
        expect(find.textContaining('not open for your role'), findsNothing, reason: '$role $p');
      }
    });
  }
}
