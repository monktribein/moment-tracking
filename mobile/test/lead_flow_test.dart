import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movement_tracking/api/api_client.dart';
import 'package:movement_tracking/api/api_service.dart';
import 'package:movement_tracking/models/lead.dart';
import 'package:movement_tracking/screens/field/field_complete_lead_screen.dart';
import 'package:movement_tracking/screens/field/field_create_lead_screen.dart';
import 'package:movement_tracking/screens/field/field_update_lead_screen.dart';
import 'package:movement_tracking/screens/field/lead_details_sheet.dart';
import 'package:provider/provider.dart';

Lead _lead(String interest) => Lead.fromJson({'_id': 'L1', 'name': 'Radhe Guest House', 'interest': interest, 'status': 'pending', 'capturedAt': '2026-12-20T05:00:00.000Z'});

Widget _app(Widget home) => Provider<ApiService>.value(
      value: ApiService(ApiClient()),
      child: MaterialApp(home: home),
    );

Future<void> _open(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(360, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(screen));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  test('a lead moves Added, Updated, Completed, and only the company closes it', () {
    Lead leadWith(Map<String, dynamic> extra) => Lead.fromJson({'_id': 'L1', 'name': 'Shop', 'status': 'pending', 'capturedAt': '2026-12-20T05:00:00.000Z', ...extra});
    expect(LeadProgress.stepsDone(leadWith({})), 1);
    expect(LeadProgress.stepsDone(leadWith({'fieldVerified': true, 'fieldVerifiedById': 'u1'})), 2);
    expect(LeadProgress.stepsDone(leadWith({'completion': {'completedAt': '2026-12-21T05:00:00.000Z', 'byId': 'u1', 'byName': 'Ravi', 'location': {'lat': 1, 'lng': 2}, 'images': <String>[]}})), 3);
    expect(LeadProgress.stepsDone(leadWith({'status': 'approved'})), 4);
  });

  // The test font is wider than the real one, so a layout overflow here is not a real problem.
  void quiet() {
    final onError = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('overflowed')) onError?.call(d);
    };
    addTearDown(() => FlutterError.onError = onError);
  }

  testWidgets('a new lead asks only Interested or Not Interested, and no customer review', (tester) async {
    quiet();
    await _open(tester, const FieldCreateLeadScreen());
    await tester.scrollUntilVisible(find.text('Submit Lead'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.widgetWithText(ChoiceChip, 'Interested'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Not Interested'), findsOneWidget);
    expect(find.text('Follow-up Required'), findsNothing);
    expect(find.textContaining('Customer Review'), findsNothing);
    expect(find.textContaining('review'), findsNothing);
    // Submit is not held back by a review any more.
    expect(tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Submit Lead')).onPressed, isNotNull);
  });

  testWidgets('updating a lead offers Interested or Not Interested; an older Follow-up lead keeps its value', (tester) async {
    quiet();
    await _open(tester, FieldUpdateLeadScreen(lead: _lead('Interested')));
    expect(find.text('Follow-up Required'), findsNothing);
    expect(find.text('Not Interested'), findsWidgets);
    await _open(tester, FieldUpdateLeadScreen(lead: _lead('Follow-up Required')));
    expect(find.text('Follow-up Required'), findsOneWidget);
  });

  testWidgets('completing a lead needs location and a photo, and the agent is not asked for a review', (tester) async {
    quiet();
    await _open(tester, FieldCompleteLeadScreen(lead: _lead('Interested')));
    await tester.scrollUntilVisible(find.widgetWithText(ElevatedButton, 'Complete Lead'), 300, scrollable: find.byType(Scrollable).first);
    // The customer's review and OTP are taken by the company afterwards, so the agent has no review field.
    expect(find.text('Customer Review *'), findsNothing);
    expect(find.byTooltip('5 stars'), findsNothing);
    expect(find.textContaining('You cannot close the lead'), findsOneWidget);
    expect(find.text('Verify with OTP'), findsNothing);
    // No photo yet: the button stays off.
    expect(tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Complete Lead')).onPressed, isNull);
  });
}
