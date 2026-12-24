import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movement_tracking/api/api_client.dart';
import 'package:movement_tracking/api/api_service.dart';
import 'package:movement_tracking/config/lead_features.dart';
import 'package:movement_tracking/demo/demo_server.dart';
import 'package:movement_tracking/models/lead.dart';
import 'package:movement_tracking/models/lead_review.dart';
import 'package:movement_tracking/screens/field/field_complete_lead_screen.dart';
import 'package:movement_tracking/widgets/customer_review_request_card.dart';
import 'package:provider/provider.dart';

Lead _lead() => Lead.fromJson({'_id': 'L1', 'name': 'Radhe Guest House', 'status': 'pending', 'capturedAt': '2026-12-20T05:00:00.000Z', 'contact': {'ownerName': 'Shyam', 'phone': '9876543210'}});

void _quiet() {
  final onError = FlutterError.onError;
  FlutterError.onError = (d) {
    if (!d.exceptionAsString().contains('overflowed')) onError?.call(d);
  };
  addTearDown(() => FlutterError.onError = onError);
}

void main() {
  test('the phone is shown with its middle hidden', () {
    expect(maskPhone('9876543210'), '98••••3210');
    expect(maskPhone('+91 98765 43210'), '98••••3210');
  });

  testWidgets('complete screen with the customer review: two steps, the review locked until proof is given, no typing by the agent', (tester) async {
    _quiet();
    tester.view.physicalSize = const Size(360, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Provider<ApiService>.value(
      value: ApiService(ApiClient(baseUrl: 'https://demo.local/api', client: demoClient())),
      child: MaterialApp(home: FieldCompleteLeadScreen(lead: _lead(), customerReview: StepNeed.required)),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Visit proof'), findsOneWidget);
    expect(find.text('Customer review'), findsOneWidget);
    expect(find.text('Finish step 1 first'), findsOneWidget);
    expect(find.text('Verify with OTP'), findsNothing);
    expect(find.textContaining('You cannot close the lead'), findsOneWidget);
    await tester.scrollUntilVisible(find.widgetWithText(ElevatedButton, 'Complete Lead'), 300, scrollable: find.byType(Scrollable).first);
    expect(tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Complete Lead')).onPressed, isNull);
  });

  testWidgets('review card: send the request, wait for the customer, then show the verified review', (tester) async {
    var sent = 0;
    var checks = 0;
    LeadReviewStatus? got;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CustomerReviewRequestCard(
          phone: '9876543210',
          onSend: () async {
            sent++;
            return 30;
          },
          onCheck: () async {
            checks++;
            // Asked on opening, by "Check now", and then by itself.
            return checks >= 3 ? const LeadReviewStatus(done: true, rating: 4, comment: 'Quick and polite', otpVerified: true) : const LeadReviewStatus(done: false);
          },
          onDone: (s) => got = s,
        ),
      ),
    ));
    expect(find.textContaining('98••••3210'), findsOneWidget);
    expect(find.byType(TextField), findsNothing); // the agent types nothing
    await tester.tap(find.text('Send review request'));
    await tester.pump();
    await tester.pump();
    expect(sent, 1);
    expect(find.text('Waiting for the customer...'), findsOneWidget);
    expect(find.text('Send again in 30s'), findsOneWidget);
    await tester.tap(find.text('Check now'));
    await tester.pump();
    await tester.pump();
    expect(got, isNull);
    await tester.pump(const Duration(seconds: 5)); // the next automatic check
    await tester.pump();
    expect(got?.rating, 4);
    expect(find.text('OTP verified'), findsOneWidget);
    expect(find.textContaining('Quick and polite'), findsOneWidget);
    expect(find.textContaining('their own phone'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  Future<LeadReviewStatus?> openCard(WidgetTester tester, LeadReviewStatus status) async {
    LeadReviewStatus? got;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CustomerReviewRequestCard(phone: '9876543210', onSend: () async => 30, onCheck: () async => status, onDone: (s) => got = s))));
    await tester.pump();
    return got;
  }

  testWidgets('a review given while the screen was closed is there on opening it again', (tester) async {
    final got = await openCard(tester, const LeadReviewStatus(done: true, requested: true, rating: 3, comment: 'Fine'));
    expect(got?.rating, 3);
    expect(find.text('Send review request'), findsNothing);
    expect(find.textContaining('Fine'), findsOneWidget);
    expect(find.text('OTP verified'), findsNothing); // given through the link: there is no OTP
  });

  testWidgets('a request sent before is still waited for', (tester) async {
    expect(await openCard(tester, const LeadReviewStatus(done: false, requested: true)), isNull);
    expect(find.text('Waiting for the customer...'), findsOneWidget);
    expect(find.text('Send again'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the review step is hidden when the server has none, and says so when it is optional', (tester) async {
    _quiet();
    Future<void> open(StepNeed? need) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(Provider<ApiService>.value(
        value: ApiService(ApiClient(baseUrl: 'https://demo.local/api', client: demoClient())),
        child: MaterialApp(home: FieldCompleteLeadScreen(lead: _lead(), customerReview: need)),
      ));
      await tester.pump(const Duration(milliseconds: 300));
    }

    await open(null);
    expect(find.textContaining('Customer review'), findsNothing);
    await open(StepNeed.optional);
    expect(find.text('Customer review (optional)'), findsOneWidget);
  });

  test('a review given after the lead was completed is read from the lead', () {
    Lead lead(Map<String, dynamic>? review) => Lead.fromJson({'_id': 'L1', 'completion': {'completedAt': '2026-12-20T05:00:00.000Z'}, 'review': ?review});
    expect(lead(null).review, isNull);
    expect(lead({'phone': '9876543210', 'rating': null}).review?.done, false);
    final late = lead({'rating': 4, 'comment': 'Explained it well', 'otpVerified': true}).review!;
    expect([late.done, late.rating, late.comment, late.otpVerified], [true, 4, 'Explained it well', true]);
  });

  test('server calls: the request is sent, the review is waiting, then done, and the completion keeps it', () async {
    final api = ApiService(ApiClient(baseUrl: 'https://demo.local/api', client: demoClient()));
    expect(await api.fieldSendLeadReviewRequest('L1'), 30);
    expect((await api.fieldLeadReviewStatus('L1')).done, isFalse);
    expect((await api.fieldLeadReviewStatus('L1')).done, isFalse);
    final status = await api.fieldLeadReviewStatus('L1');
    expect(status.done, isTrue);
    expect(status.rating, 5);
    expect(status.otpVerified, isTrue);
    final done = await api.fieldCompleteLead('L1', latitude: 27.49, longitude: 77.67, images: ['https://x/y.jpg']);
    expect(done.completion?.reviewRating, 5);
    expect(done.completion?.otpVerified, isTrue);
    expect(done.status, 'pending');
  });
}
