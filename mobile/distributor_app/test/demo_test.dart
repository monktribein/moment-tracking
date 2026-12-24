import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyapar_setu/data.dart';
import 'package:vyapar_setu/demo/demo_server.dart';
import 'package:vyapar_setu/main.dart';

void main() {
  testWidgets('demo server: sign in, every tab opens with sample records and no error', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = Session(Api(client: demoClient(), baseUrl: 'https://demo.local/api'), vault: DemoVault()..write('demo-token'), numbers: DemoBook());
    await tester.pumpWidget(DistributorApp(session: session));
    await session.restore();
    await tester.pumpAndSettle();
    expect(session.signedIn, isTrue);
    for (final tab in ['Home', 'Payments', 'Service', 'Connect', 'Profile']) {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
      expect(find.textContaining('Cannot reach'), findsNothing, reason: tab);
    }
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Service')));
    await tester.pumpAndSettle();
    expect(find.text('C-0101'), findsWidgets);
  });
}
