import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyapar_setu/ui.dart';

import 'app_test.dart' as base;

void main() {
  testWidgets('service: the customers\' requests are listed with their stage and can be filtered', (tester) async {
    await base.start(tester);
    await base.tab(tester, 'Service');
    expect(find.text('C-0001'), findsOneWidget);
    expect(find.text('Engineer assigned'), findsOneWidget);
    expect(find.text('Battery not charging'), findsOneWidget);
    final closed = find.descendant(of: find.byType(ChipRow), matching: find.text('Closed'));
    await tester.ensureVisible(closed);
    await tester.tap(closed);
    await tester.pumpAndSettle();
    expect(find.text('C-0001'), findsNothing);
    expect(find.text('C-0002'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('service: a request is raised for a customer, and a missing field is refused', (tester) async {
    base.raised.clear();
    await base.start(tester);
    await base.tab(tester, 'Service');
    await tester.tap(find.text('Raise request'));
    await tester.pumpAndSettle();
    final list = find.descendant(of: find.byType(Form), matching: find.byType(Scrollable)).first;
    Future<Finder> reach(Finder f) async {
      await tester.scrollUntilVisible(f, 250, scrollable: list);
      await tester.pumpAndSettle();
      return f;
    }
    final send = find.widgetWithText(FilledButton, 'Raise request');
    await tester.tap(await reach(send));
    await tester.pumpAndSettle();
    expect(base.raised, isEmpty);
    await tester.scrollUntilVisible(find.text('Name is needed'), -400, scrollable: list);
    expect(find.text('Name is needed'), findsOneWidget);
    Future<void> type(String label, String text) async => tester.enterText(await reach(find.widgetWithText(TextFormField, label)), text);
    await type('Customer name', 'Mohan Lal');
    await type('WhatsApp number', '9876543210');
    await type('Service address', 'Shop 4, Main Road, Mathura');
    await type('Model', 'T-1500');
    await type('Serial number', 'SN123');
    await type('Describe the problem', 'Does not charge');
    await tester.tap(await reach(find.byType(DropdownButtonFormField<String>)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inverter not working').last);
    await tester.pumpAndSettle();
    await tester.tap(await reach(send));
    await tester.pumpAndSettle();
    expect(base.raised, hasLength(1));
    expect(base.raised.single, containsPair('customerMobile', '9876543210'));
    expect(base.raised.single, containsPair('category', 'inverter_not_working'));
    expect(base.raised.single, containsPair('productCategory', 'inverter'));
    expect(tester.takeException(), isNull);
  });
}
