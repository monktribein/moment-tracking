import 'package:admin_app/core/api.dart';
import 'package:admin_app/core/session.dart';
import 'package:admin_app/demo/demo_server.dart';
import 'package:admin_app/main.dart';
import 'package:admin_app/screens/menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Vault implements TokenVault {
  String? t = 'demo-token';
  @override
  Future<String?> read() async => t;
  @override
  Future<void> write(String v) async => t = v;
  @override
  Future<void> clear() async => t = null;
}

void main() {
  testWidgets('demo server: every menu screen opens with sample records and no error', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = Session(Api(client: demoClient(), baseUrl: 'https://demo.local/api'), vault: _Vault());
    await tester.pumpWidget(AdminApp(session: session));
    await session.restore();
    await tester.pumpAndSettle();
    expect(session.signedIn, isTrue);
    expect(find.text('Demo Admin'), findsWidgets);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    var opened = 0;
    for (final item in [for (final g in adminMenu(session)) ...g.items]) {
      navigator.push(MaterialPageRoute(builder: (_) => item.build()));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(tester.takeException(), isNull, reason: item.label);
      expect(find.textContaining('Cannot reach'), findsNothing, reason: item.label);
      navigator.popUntil((r) => r.isFirst);
      await tester.pump(const Duration(milliseconds: 200));
      opened++;
    }
    expect(opened, greaterThan(25));
  });
}
