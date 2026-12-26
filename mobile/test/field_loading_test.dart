import 'dart:async';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movement_tracking/api/api_client.dart';
import 'package:movement_tracking/api/api_service.dart';
import 'package:movement_tracking/models/app_notification.dart';
import 'package:movement_tracking/models/lead.dart';
import 'package:movement_tracking/models/tracking.dart';
import 'package:movement_tracking/screens/field/field_leads_screen.dart';
import 'package:movement_tracking/screens/field/field_notifications_screen.dart';
import 'package:movement_tracking/screens/field/field_profile_screen.dart';
import 'package:movement_tracking/screens/field/field_shift_screen.dart';
import 'package:movement_tracking/services/auth_service.dart';
import 'package:movement_tracking/services/notification_service.dart';
import 'package:movement_tracking/services/tracking_service.dart';
import 'package:movement_tracking/services/voice_note_service.dart';
import 'package:movement_tracking/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every read waits until the test answers it with [leads], [today] or [marked].
class _SlowApi extends ApiService {
  _SlowApi() : super(ApiClient());

  var leads = Completer<List<Lead>>();
  var today = Completer<AttendanceRecord?>();
  var marked = Completer<void>();

  @override
  Future<List<Lead>> fieldGetLeads({String? search, String? status}) => leads.future;
  @override
  Future<AttendanceRecord?> fieldAttendanceToday() => today.future;
  @override
  Future<void> fieldMarkNotificationRead(String id) => marked.future;
  @override
  Future<NotificationPage> fieldGetNotifications({int page = 1, int limit = 20, bool unreadOnly = false}) async => NotificationPage(
    items: [
      AppNotification.fromJson({'id': 'n1', 'event': 'admin_announcement', 'title': 'Office closed on Friday', 'body': '', 'isRead': false, 'createdAt': DateTime.now().toUtc().toIso8601String()}),
    ],
    total: 1,
    unread: 1,
    page: 1,
  );
}

Lead _lead(String name) => Lead.fromJson({
  '_id': name,
  'name': name,
  'contact': {'ownerName': 'Shyam', 'phone': '9876500000'},
  'location': {'city': 'Mathura'},
  'status': 'pending',
  'capturedAt': DateTime.now().toUtc().toIso8601String(),
});

const _offline = 'Cannot reach server. Please check internet connection.';

void main() {
  late _SlowApi api;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    VoiceNoteStore.instance.resetForTest();
    NotificationService.instance.setUnread(0);
  });

  Future<void> open(WidgetTester tester, Widget screen) async {
    // Made here, inside the test's own clock.
    api = _SlowApi();
    tester.view.physicalSize = const Size(400 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('moment/voice_notes'), (call) async => call.method == 'listFiles' ? <Object>[] : null);
    final auth = AuthService(api);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiService>.value(value: api),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<TrackingService>(create: (_) => TrackingService(api, auth, positionStream: (_) => const Stream.empty(), locationProblem: () async => null)),
        ],
        child: MaterialApp(theme: AppTheme.light, home: screen),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  group('My Leads', () {
    testWidgets('shows grey shapes first, then the leads; a refresh keeps them on the screen', (tester) async {
      await open(tester, const FieldLeadsScreen());
      expect(find.byType(SkeletonList), findsOneWidget);
      expect(find.text('Loading leads…'), findsOneWidget);
      expect(find.textContaining('No leads'), findsNothing);

      api.leads.complete([_lead('Radhe Guest House')]);
      await tester.pumpAndSettle();
      expect(find.byType(SkeletonList), findsNothing);
      expect(find.text('Radhe Guest House'), findsOneWidget);

      api.leads = Completer();
      await tester.tap(find.byTooltip('Refresh Leads'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Radhe Guest House'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      api.leads.completeError(ApiException(_offline));
      await tester.pumpAndSettle();
      expect(find.text('Radhe Guest House'), findsOneWidget, reason: 'a failed refresh does not empty the list');
      expect(find.textContaining(_offline), findsOneWidget);
    });

    testWidgets('without a connection it says so instead of "no leads", and tries again', (tester) async {
      await open(tester, const FieldLeadsScreen());
      api.leads.completeError(ApiException(_offline));
      await tester.pumpAndSettle();
      expect(find.text('Could not load your leads'), findsOneWidget);
      expect(find.text(_offline), findsOneWidget);
      expect(find.textContaining('No leads'), findsNothing);

      api.leads = Completer()..complete([_lead('Radhe Guest House')]);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Radhe Guest House'), findsOneWidget);
    });

    testWidgets('the search waits for a pause in the typing and forgets no lead', (tester) async {
      await open(tester, const FieldLeadsScreen());
      api.leads.complete([_lead('Radhe Guest House'), _lead('Gupta Traders')]);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'gupta');
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Radhe Guest House'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Radhe Guest House'), findsNothing);
      expect(find.text('Gupta Traders'), findsOneWidget);

      api.leads = Completer()..complete([_lead('Radhe Guest House'), _lead('Gupta Traders')]);
      await tester.tap(find.byTooltip('Refresh Leads'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Radhe Guest House'), findsOneWidget);
    });
  });

  group('My Shift', () {
    testWidgets('claims nothing about the shift until the server has answered', (tester) async {
      await open(tester, const FieldShiftScreen());
      expect(find.byType(Skeleton), findsWidgets);
      expect(find.text('NOT STARTED'), findsNothing);
      expect(find.text('Ready to begin your field shift?'), findsNothing);
      expect(find.text('0.00 km'), findsNothing);
      expect(find.text('₹0.00'), findsNothing);

      api.today.complete(null);
      await tester.pumpAndSettle();
      expect(find.byType(Skeleton), findsNothing);
      expect(find.text('0.00 km'), findsNWidgets(2));
      expect(find.text('₹0.00'), findsOneWidget);
      expect(find.text('NOT STARTED'), findsOneWidget);
      expect(find.text('Ready to begin your field shift?'), findsOneWidget);
    });

    testWidgets('says that it could not be loaded, and tries again', (tester) async {
      await open(tester, const FieldShiftScreen());
      api.today.completeError(ApiException(_offline));
      await tester.pumpAndSettle();
      expect(find.text('Your shift could not be loaded'), findsOneWidget);
      expect(find.text('NOT STARTED'), findsNothing);

      api.today = Completer()..complete(null);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Ready to begin your field shift?'), findsOneWidget);
    });
  });

  testWidgets('My Profile is there at once and only fills in the figures', (tester) async {
    await open(tester, const FieldProfileScreen());
    expect(find.text('Staff Information'), findsOneWidget);
    expect(find.text('Log Out'), findsOneWidget);
    expect(find.text('Loading your leads…'), findsOneWidget);
    expect(find.text('NOT STARTED'), findsNothing);
    expect(find.text('0.00 km'), findsNothing);
    api.today.complete(null);
    api.leads.complete([]);
    await tester.pumpAndSettle();
    expect(find.text('NOT STARTED'), findsNWidgets(2));
    expect(find.textContaining('Added by me: 0'), findsOneWidget);
  });

  group('Notifications', () {
    testWidgets('a tapped one counts as read at once, and is unread again when the server refuses', (tester) async {
      await open(tester, const FieldNotificationsScreen());
      await tester.pumpAndSettle();
      expect(find.text('Unread (1)'), findsOneWidget);

      await tester.tap(find.text('Office closed on Friday'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(NotificationService.instance.unread.value, 0, reason: 'before the server has answered');
      expect(find.text('Unread'), findsOneWidget);

      api.marked.completeError(ApiException(_offline));
      await tester.pumpAndSettle();
      expect(NotificationService.instance.unread.value, 1);
      expect(find.text('Unread (1)'), findsOneWidget);
    });
  });
}
