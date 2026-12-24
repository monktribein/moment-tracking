import 'package:flutter_test/flutter_test.dart';

import 'app_test.dart' as base;

void main() {
  testWidgets('home bell shows the unread count and opens the notifications', (tester) async {
    final (calls, _) = await base.start(tester);
    expect(find.text('1'), findsWidgets);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('Order approved'), findsOneWidget);
    expect(find.text('PR-o1 is approved'), findsOneWidget);
    expect(find.text('Mark all read'), findsOneWidget);
    await tester.tap(find.text('Order approved'));
    await tester.pumpAndSettle();
    expect(calls, contains('POST /v1/notifications/n1/read'));
    expect(find.text('Mark all read'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
