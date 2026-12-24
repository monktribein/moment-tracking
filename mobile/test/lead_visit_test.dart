import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movement_tracking/api/api_client.dart';
import 'package:movement_tracking/api/api_service.dart';
import 'package:movement_tracking/demo/demo_server.dart';
import 'package:movement_tracking/models/lead.dart';
import 'package:movement_tracking/models/lead_visit.dart';
import 'package:movement_tracking/screens/field/field_update_lead_screen.dart';
import 'package:movement_tracking/services/location_service.dart';
import 'package:provider/provider.dart';

Lead _lead({Map<String, dynamic>? visit}) => Lead.fromJson({
      '_id': 'L1',
      'name': 'Radhe Guest House',
      'status': 'pending',
      'capturedAt': '2026-12-20T05:00:00.000Z',
      'contact': {'ownerName': 'Shyam', 'phone': '9876543210'},
      'location': {'lat': 26.9124, 'lng': 75.7873},
      'visit': ?visit,
    });

Future<LocationResult> _atShop() async => LocationResult(latitude: 26.9124, longitude: 75.7873, accuracy: 8);
Future<LocationResult> _farAway() async => LocationResult(latitude: 26.9524, longitude: 75.7873, accuracy: 8);

void _quiet() {
  final onError = FlutterError.onError;
  FlutterError.onError = (d) {
    if (!d.exceptionAsString().contains('overflowed')) onError?.call(d);
  };
  addTearDown(() => FlutterError.onError = onError);
}

Future<void> _open(WidgetTester tester, Lead lead, {Future<LocationResult> Function()? locate, bool visit = true}) async {
  _quiet();
  tester.view.physicalSize = const Size(360, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(Provider<ApiService>.value(
    value: ApiService(ApiClient(baseUrl: 'https://demo.local/api', client: demoClient())),
    child: MaterialApp(home: FieldUpdateLeadScreen(lead: lead, visitCheckIn: visit, locate: locate ?? _atShop)),
  ));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  test('distance between two points', () {
    expect(metresBetween(26.9124, 75.7873, 26.9124, 75.7873), 0);
    expect(metresBetween(26.9124, 75.7873, 26.9524, 75.7873), closeTo(4448, 30));
  });

  test('a visit is open after check-in and finished after check-out', () {
    final v = LeadVisit.fromJson({'checkedInAt': '2026-12-22T05:00:00.000Z'});
    expect(v.open, true);
    expect(v.finished, false);
    final done = LeadVisit.fromJson({'checkedInAt': '2026-12-22T05:00:00.000Z', 'checkedOutAt': '2026-12-22T05:25:00.000Z'});
    expect(done.finished, true);
    expect(done.minutes, 25);
  });

  test('which visits still count: the own one that is open or ended today', () {
    LeadVisit visit(Duration ago, {bool out = false, String agent = 'a1'}) {
      final at = DateTime.now().subtract(ago).toUtc().toIso8601String();
      return LeadVisit.fromJson({'checkedInAt': at, 'checkedOutAt': out ? at : null, 'agentId': agent});
    }

    expect(visit(const Duration(minutes: 5)).countsFor('a1'), true);
    expect(visit(const Duration(minutes: 5)).countsFor('a2'), false); // a colleague is there
    expect(visit(const Duration(minutes: 5)).countsFor(null), true);
    expect(visit(const Duration(hours: 13)).countsFor('a1'), false); // never checked out
    expect(visit(Duration.zero, out: true).countsFor('a1'), true);
    expect(visit(const Duration(hours: 25), out: true).countsFor('a1'), false); // yesterday's
    expect(const LeadVisit().countsFor('a1'), false);
  });

  testWidgets('a visit from another day, or one nobody checked out of, asks for a new check-in', (tester) async {
    String at(Duration ago) => DateTime.now().subtract(ago).toUtc().toIso8601String();
    await _open(tester, _lead(visit: {'checkedInAt': at(const Duration(hours: 26)), 'checkedOutAt': at(const Duration(hours: 25))}));
    expect(find.text('Check in at the shop'), findsOneWidget);
    await _open(tester, _lead(visit: {'checkedInAt': at(const Duration(hours: 20))}));
    expect(find.text('Check in at the shop'), findsOneWidget);
    expect(find.text('Save & check out'), findsNothing);
  });

  testWidgets('before check-in the form is locked and the only action is Check in', (tester) async {
    await _open(tester, _lead());
    expect(find.text('Check in first'), findsOneWidget);
    expect(find.text('Check in at the shop'), findsOneWidget);
    expect(find.text('Save Update'), findsNothing);
    expect(find.byWidgetPredicate((w) => w is IgnorePointer && w.ignoring), findsWidgets);
  });

  testWidgets('check in opens the form and the button becomes Save & check out', (tester) async {
    await _open(tester, _lead());
    await tester.tap(find.text('Check in at the shop'));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Checked in at the shop'), findsOneWidget);
    expect(find.text('Save & check out'), findsOneWidget);
    expect(find.textContaining('from this shop'), findsNothing);
  });

  testWidgets('checking in far from the shop shows a warning but still works', (tester) async {
    await _open(tester, _lead(), locate: _farAway);
    await tester.tap(find.text('Check in at the shop'));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('from this shop'), findsOneWidget);
    expect(find.text('Save & check out'), findsOneWidget);
  });

  testWidgets('already checked in on opening: no second check-in is asked', (tester) async {
    await _open(tester, _lead(visit: {'checkedInAt': DateTime.now().subtract(const Duration(minutes: 12)).toUtc().toIso8601String()}));
    expect(find.text('Checked in at the shop'), findsOneWidget);
    expect(find.text('Check in at the shop'), findsNothing);
    expect(find.text('Save & check out'), findsOneWidget);
  });

  testWidgets('with the flag off the screen is the plain Save Update', (tester) async {
    await _open(tester, _lead(), visit: false);
    expect(find.text('Save Update'), findsOneWidget);
    expect(find.text('Check in first'), findsNothing);
  });

  testWidgets('save & check out saves the update, checks out and closes the screen', (tester) async {
    Lead? result;
    _quiet();
    tester.view.physicalSize = const Size(360, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Provider<ApiService>.value(
      value: ApiService(ApiClient(baseUrl: 'https://demo.local/api', client: demoClient())),
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => result = await Navigator.push<Lead>(
                context,
                MaterialPageRoute(builder: (_) => FieldUpdateLeadScreen(lead: _lead(visit: {'checkedInAt': DateTime.now().toUtc().toIso8601String()}), visitCheckIn: true, video: false, locate: _atShop)),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Update note'), 'Owner liked the offer');
    await tester.tap(find.text('Save & check out'));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 400)));
    await tester.pumpAndSettle();
    expect(find.text('Update Lead'), findsNothing);
    expect(result, isNotNull);
  });
}
