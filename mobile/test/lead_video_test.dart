import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:camera/camera.dart';
import 'package:movement_tracking/api/api_client.dart';
import 'package:movement_tracking/api/api_service.dart';
import 'package:movement_tracking/config/lead_video.dart';
import 'package:movement_tracking/demo/demo_server.dart';
import 'package:movement_tracking/models/lead.dart';
import 'package:movement_tracking/screens/field/field_create_lead_screen.dart';
import 'package:movement_tracking/screens/field/field_update_lead_screen.dart';
import 'package:movement_tracking/screens/field/lead_details_sheet.dart';
import 'package:movement_tracking/screens/field/video_capture_screen.dart';
import 'package:movement_tracking/widgets/lead_video_field.dart';
import 'package:provider/provider.dart';

Lead _lead() => Lead.fromJson({'_id': 'L1', 'name': 'Radhe Guest House', 'status': 'pending', 'capturedAt': '2026-12-20T05:00:00.000Z', 'contact': {'ownerName': 'Shyam', 'phone': '9876543210'}});

Widget _app(Widget home) => Provider<ApiService>.value(
      value: ApiService(ApiClient(baseUrl: 'https://demo.local/api', client: demoClient())),
      child: MaterialApp(home: home),
    );

void main() {
  requiredTests();
  test('a video is told from a photo by its ending', () {
    expect(isVideoUrl('https://x.com/a/b.mp4'), true);
    expect(isVideoUrl('https://x.com/a/b.MOV?token=1'), true);
    expect(isVideoUrl('https://x.com/a/b.jpg'), false);
    expect(leadVideoMaxSeconds, 30);
  });

  testWidgets('record, see it listed, remove it', (tester) async {
    final video = LeadVideo();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: LeadVideoField(video: video, record: (c) async => VideoClip(XFile('v.mp4'), 28))),
    ));
    expect(find.text('Record video'), findsOneWidget);
    expect(find.textContaining('max 30 sec'), findsOneWidget);
    await tester.tap(find.text('Record video'));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    expect(find.textContaining('Video recorded · 0:28'), findsOneWidget);
    expect(find.text('Record again'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove video'));
    await tester.pump();
    expect(video.isEmpty, true);
    expect(find.text('Record video'), findsOneWidget);
  });

  testWidgets('Update Lead shows the video card when on, not when off', (tester) async {
    tester.view.physicalSize = const Size(360, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(FieldUpdateLeadScreen(lead: _lead(), visitCheckIn: false, video: true)));
    expect(find.text('Video (required)'), findsOneWidget);
    await tester.pumpWidget(_app(FieldUpdateLeadScreen(lead: _lead(), visitCheckIn: false, video: false)));
    await tester.pump();
    expect(find.text('Video (required)'), findsNothing);
  });

  testWidgets('Add New Lead has no video', (tester) async {
    tester.view.physicalSize = const Size(360, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final onError = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('overflowed')) onError?.call(d);
    };
    addTearDown(() => FlutterError.onError = onError);
    await tester.pumpWidget(_app(const FieldCreateLeadScreen()));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Video (required)'), findsNothing);
    expect(find.text('Record video'), findsNothing);
  });

  testWidgets('a video in a lead shows as a Video tile, photos stay photos', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LeadPhotoStrip(urls: ['https://x.com/a.mp4']))));
    expect(find.text('Video'), findsOneWidget);
  });
}

void requiredTests() {
  testWidgets('saving an update without a video is refused', (tester) async {
    tester.view.physicalSize = const Size(360, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(FieldUpdateLeadScreen(lead: _lead(), visitCheckIn: false, video: true)));
    await tester.enterText(find.widgetWithText(TextField, 'Update note'), 'Met the owner');
    await tester.scrollUntilVisible(find.text('Save Update'), 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Save Update'));
    await tester.pump();
    expect(find.text('Record a video (up to 30 seconds). It is required.'), findsOneWidget);
    expect(find.text('Update Lead'), findsOneWidget);
  });
}
