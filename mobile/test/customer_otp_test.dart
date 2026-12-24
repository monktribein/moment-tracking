import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movement_tracking/api/api_client.dart';
import 'package:movement_tracking/api/api_service.dart';
import 'package:movement_tracking/config/lead_features.dart';
import 'package:movement_tracking/demo/demo_server.dart';
import 'package:movement_tracking/models/lead.dart';
import 'package:movement_tracking/screens/field/field_update_lead_screen.dart';
import 'package:movement_tracking/widgets/customer_otp_card.dart';
import 'package:provider/provider.dart';

Lead _lead({String phone = '9876543210', Map<String, dynamic>? visit}) => Lead.fromJson({'_id': 'L1', 'name': 'Radhe Guest House', 'status': 'pending', 'capturedAt': '2026-12-20T05:00:00.000Z', 'contact': {'ownerName': 'Shyam', 'phone': phone}, 'visit': ?visit});

Widget _app(Widget home) => Provider<ApiService>.value(
      value: ApiService(ApiClient(baseUrl: 'https://demo.local/api', client: demoClient())),
      child: MaterialApp(home: home),
    );

void main() {
  testWidgets('send OTP, a wrong code is refused, the right one verifies', (tester) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var verified = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CustomerOtpCard(
            phone: '9876543210',
            onSend: () async => 30,
            onVerify: (otp) async {
              if (otp != '123456') throw Exception('That OTP is not correct.');
            },
            onVerified: () => verified = true,
          ),
        ),
      ),
    ));
    expect(find.text('Customer OTP (required)'), findsOneWidget);
    expect(find.textContaining('98••••3210'), findsOneWidget);
    await tester.tap(find.text('Send OTP to customer'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Resend OTP in'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Verify OTP')).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '111111');
    await tester.pump();
    await tester.tap(find.text('Verify OTP'));
    await tester.pump();
    await tester.pump();
    expect(find.text('That OTP is not correct.'), findsOneWidget);
    expect(verified, false);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();
    await tester.tap(find.text('Verify OTP'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Customer OTP verified'), findsOneWidget);
    expect(verified, true);
  });

  testWidgets('Update Lead: saving is refused until the customer OTP is verified', (tester) async {
    tester.view.physicalSize = const Size(360, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(FieldUpdateLeadScreen(lead: _lead(), visitCheckIn: false, video: false, customerOtp: StepNeed.required)));
    expect(find.text('Customer OTP (required)'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Update note'), 'Met the owner');
    await tester.scrollUntilVisible(find.text('Save Update'), 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Save Update'));
    await tester.pump();
    expect(find.text("Get the customer's OTP and verify it first."), findsOneWidget);
    expect(find.text('Update Lead'), findsOneWidget);
  });

  Future<void> save(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(360, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(screen));
    await tester.enterText(find.widgetWithText(TextField, 'Update note'), 'Met the owner');
    await tester.scrollUntilVisible(find.byType(ElevatedButton).last, 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byType(ElevatedButton).last);
    await tester.pump();
  }

  testWidgets('optional: the OTP is offered but does not block saving', (tester) async {
    await save(tester, FieldUpdateLeadScreen(lead: _lead(), visitCheckIn: false, video: false, customerOtp: StepNeed.optional));
    expect(find.text('Customer OTP (optional)'), findsOneWidget);
    expect(find.text("Get the customer's OTP and verify it first."), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a server that cannot send OTPs: the app does not offer one', (tester) async {
    await save(tester, FieldUpdateLeadScreen(lead: _lead(), visitCheckIn: false, video: false));
    expect(find.byType(CustomerOtpCard), findsNothing);
    expect(find.text("Get the customer's OTP and verify it first."), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('required, but no mobile number on the lead: the update goes through, as that is how the number gets there', (tester) async {
    await save(tester, FieldUpdateLeadScreen(lead: _lead(phone: '0565 240'), visitCheckIn: false, video: false, customerOtp: StepNeed.required));
    expect(find.byType(CustomerOtpCard), findsNothing);
    expect(find.text("Get the customer's OTP and verify it first."), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an OTP verified earlier in this visit is not asked for again', (tester) async {
    final now = DateTime.now().toUtc();
    final visit = {'checkedInAt': now.subtract(const Duration(minutes: 20)).toIso8601String(), 'otpVerifiedAt': now.subtract(const Duration(minutes: 5)).toIso8601String()};
    await save(tester, FieldUpdateLeadScreen(lead: _lead(visit: visit), visitCheckIn: true, video: false, customerOtp: StepNeed.required));
    expect(find.text('Customer OTP verified'), findsOneWidget);
    expect(find.text("Get the customer's OTP and verify it first."), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
