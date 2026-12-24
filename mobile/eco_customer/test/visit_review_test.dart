import 'package:eco_core/eco_core.dart';
import 'package:eco_customer/config/visit_review.dart';
import 'package:eco_customer/main.dart';
import 'package:eco_customer/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> pumpFor(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A session that is signed in from the start, as the server described the user.
class _SignedInAs extends AuthController {
  _SignedInAs(super.api, super.config, Map<String, dynamic> user) {
    state = SignedIn(EcoUser(user));
  }
}

void main() {
  test('visit reviews show only when the server lists them for the customer', () {
    bool shown(Map<String, dynamic> extra) {
      const config = AuthConfig(allowedRoles: {'customer'}, wrongAppMessage: 'wrong app', tokenKey: 'demo', app: 'customer');
      final container = ProviderContainer(overrides: [
        authControllerProvider.overrideWith((ref) => _SignedInAs(ApiClient(TokenStore(inMemory: true), adapter: DemoAdapter()), config, {'id': 'u1', 'role': 'customer', ...extra})),
      ]);
      addTearDown(container.dispose);
      return container.read(visitReviewEnabledProvider);
    }

    expect(shown({'features': ['visit_reviews']}), isTrue);
    expect(shown({'features': <String>[]}), isFalse);
    // An older server sends no list.
    expect(shown({}), isFalse);
  });

  testWidgets('visit review: rate, ask for the OTP, a wrong OTP is refused, the right one saves the review', (tester) async {
    final onError = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('overflowed')) onError?.call(d);
    };
    addTearDown(() => FlutterError.onError = onError);
    tester.view.physicalSize = const Size(360, 1400);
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

    // Home shows the banner with the number waiting.
    expect(find.text('2 visits waiting for your review'), findsOneWidget);

    final router = container.read(routerProvider);
    router.go('/visit-reviews');
    await pumpFor(tester);
    expect(find.text('Radhe Guest House'), findsOneWidget);
    expect(find.text('Hotel Sagar'), findsOneWidget);
    expect(find.text('Review now'), findsNWidgets(2));

    // Given through the WhatsApp link: saved, but no OTP was used.
    await tester.tap(find.text('Hotel Sagar'));
    await pumpFor(tester);
    expect(find.text('You reviewed this visit'), findsOneWidget);
    expect(find.text('Review verified with OTP'), findsNothing);
    router.pop();
    await pumpFor(tester, 14);

    await tester.tap(find.text('Radhe Guest House'));
    await pumpFor(tester);
    // Step 2 is locked until the visit is rated.
    expect(find.text('Rate the visit first'), findsOneWidget);
    expect(find.text('Send OTP'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Submit verified review')).onPressed, isNull);

    await tester.tap(find.byTooltip('4 stars'));
    await pumpFor(tester, 2);
    expect(find.text('Good'), findsOneWidget);
    await tester.tap(find.text('Send OTP'));
    await pumpFor(tester);
    expect(find.textContaining('We sent a 6-digit OTP'), findsOneWidget);
    expect(find.textContaining('Resend OTP in'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, '111111');
    await tester.pump();
    await tester.tap(find.text('Submit verified review'));
    await pumpFor(tester);
    expect(find.textContaining('That OTP is not correct'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.pump();
    await tester.tap(find.text('Submit verified review'));
    await pumpFor(tester);
    expect(find.text('Review verified with OTP'), findsOneWidget);

    // Back to the list, as the customer would.
    router.pop();
    await pumpFor(tester, 14);
    expect(find.text('Review now'), findsOneWidget);
    // Let the OTP timer finish so no timer is left over.
    await tester.pump(const Duration(seconds: 31));
  });
}
