import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_test.dart' as base;

void main() {
  testWidgets('home: the order search narrows the list by order number and says when nothing matches', (tester) async {
    await base.start(tester);
    final box = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Search by order number');
    await tester.scrollUntilVisible(box, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.enterText(box, 'o2');
    await tester.pump(const Duration(milliseconds: 400)); // the search waits for the typing to stop
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('PR-o2'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('PR-o2'), findsOneWidget);
    expect(find.text('PR-o1'), findsNothing);
    await tester.scrollUntilVisible(box, -200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(box, 'zzz');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('No order matches "zzz".'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payments: bills sit under their month with what was paid that month', (tester) async {
    await base.start(tester);
    await base.tab(tester, 'Payments');
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.textContaining('paid'), findsWidgets);
    expect(find.text('PR-o1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
