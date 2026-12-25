import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:movement_tracking/api/api_client.dart';
import 'package:movement_tracking/api/api_service.dart';
import 'package:movement_tracking/demo/demo_server.dart';
import 'package:movement_tracking/models/lead.dart';
import 'package:movement_tracking/models/user.dart';
import 'package:movement_tracking/screens/field/field_shell.dart';
import 'package:movement_tracking/screens/field/lead_manage.dart';
import 'package:movement_tracking/services/auth_service.dart';
import 'package:movement_tracking/services/tracking_service.dart';
import 'package:movement_tracking/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Opens the signed-in app on the demo server and notes every write it is sent.
Future<List<String>> openAs(WidgetTester tester, String phone, {Key? key}) async {
  SharedPreferences.setMockInitialValues({});
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => Directory.systemTemp.path);
  // The phone's own streams, which a test has none of.
  for (final name in ['flutter.baseflow.com/geolocator_updates', 'moment/voice_notes/events']) {
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(EventChannel(name), MockStreamHandler.inline(onListen: (_, _) {}));
  }
  final writes = <String>[];
  final server = demoClient();
  final client = MockClient((req) async {
    if (req.method != 'GET' && !req.url.path.endsWith('/auth/login')) writes.add('${req.method} ${req.url.path.replaceFirst('/api/lead-collection', '')} ${req.body}');
    final sent = http.Request(req.method, req.url)
      ..headers.addAll(req.headers)
      ..body = req.body;
    return http.Response.fromStream(await server.send(sent));
  });
  final api = ApiService(ApiClient(baseUrl: 'https://demo.local/api', client: client));
  final auth = AuthService(api);
  await tester.runAsync(() => auth.loginField(phone, '1234'));
  await tester.pumpWidget(RepaintBoundary(
    key: key,
    child: MultiProvider(
      providers: [
        Provider<ApiService>.value(value: api),
        ChangeNotifierProvider<AuthService>.value(value: auth),
        ChangeNotifierProvider<TrackingService>(create: (_) => TrackingService(api, auth)),
      ],
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: AppTheme.light, home: const FieldShell()),
    ),
  ));
  await settle(tester);
  return writes;
}

Future<void> settle(WidgetTester tester, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Lead lead({String by = 'x', String status = 'pending'}) => Lead.fromJson({'_id': 'L1', 'name': 'Shop', 'status': status, 'capturedBy': by, 'location': <String, dynamic>{}, 'contact': <String, dynamic>{}});

UserSession person(String role, [String id = 'me']) => UserSession(token: 't', role: role, kind: 'field', id: id, name: 'Me');

void main() {
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1700);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  testWidgets('a supervisor lands on their team; a field agent has no Team tab', (tester) async {
    phone(tester);
    await openAs(tester, '9000000002');
    expect(find.text('My Team'), findsOneWidget);
    expect(find.text('2 of 5 on duty now'), findsOneWidget);
    expect(find.text('Imran Khan'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await openAs(tester, '9000000001');
    expect(find.text('Team'), findsNothing);
    expect(find.text('Shift'), findsWidgets);
  });

  testWidgets('a supervisor adds a member with the place of their own district', (tester) async {
    phone(tester);
    final writes = await openAs(tester, '9000000002');
    await tester.tap(find.text('Add member'));
    await settle(tester);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add member'));
    await tester.pump();
    expect(find.text('Enter the name'), findsOneWidget);
    expect(find.text('Use 4 to 6 characters'), findsOneWidget);
    expect(writes, isEmpty);
    await tester.enterText(find.widgetWithText(TextFormField, 'Full name'), 'Suresh Pal');
    await tester.enterText(find.widgetWithText(TextFormField, 'Mobile number'), '9811022334');
    await tester.enterText(find.widgetWithText(TextFormField, 'Password (4 to 6 characters)'), '4321');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add member'));
    await settle(tester);
    final body = jsonDecode(writes.single.replaceFirst('POST /supervisor/agents ', '')) as Map;
    expect(body, {'name': 'Suresh Pal', 'phone': '9811022334', 'role': 'field_agent', 'employeeCode': '', 'notes': '', 'password': '4321', 'state': 'Uttar Pradesh', 'district': 'Mathura'});
  });

  testWidgets('a member: suspend asks first, the new password is shown once, attendance opens', (tester) async {
    phone(tester);
    final writes = await openAs(tester, '9000000002');
    await tester.tap(find.text('Imran Khan'));
    await settle(tester);
    expect(find.text('Active'), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await settle(tester);
    await tester.tap(find.text('Suspend'));
    await settle(tester);
    expect(writes, isEmpty);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Suspend'));
    await settle(tester);
    expect(writes, ['PUT /supervisor/agents/t2 {"status":"suspended"}']);
    expect(find.text('Suspended'), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await settle(tester);
    await tester.tap(find.text('Reset password'));
    await settle(tester);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Reset'));
    await settle(tester);
    expect(find.text('482913'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await settle(tester);
    await tester.tap(find.text('Attendance'));
    await settle(tester, 10);
    expect(find.text('Days present'), findsOneWidget);
    expect(find.text('122.8 km'), findsOneWidget);
  });

  testWidgets('a supervisor gives a pending lead to an agent', (tester) async {
    phone(tester);
    final writes = await openAs(tester, '9000000002');
    await tester.tap(find.text('Imran Khan'));
    await settle(tester);
    await tester.tap(find.text('Krishna Residency'));
    await settle(tester);
    expect(find.text('Assigned to Imran Khan'), findsOneWidget);
    await tester.ensureVisible(find.text('Change agent'));
    await settle(tester);
    await tester.tap(find.text('Change agent'));
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Ravi Kumar').last);
    await settle(tester);
    expect(writes, ['POST /agent/leads/L3/assign {"agentId":"t1"}']);
    expect(find.text('Assigned to Ravi Kumar'), findsWidgets);
  });

  testWidgets('a supervisor corrects a lead of their agent: only the changes are sent', (tester) async {
    phone(tester);
    final writes = await openAs(tester, '9000000002');
    await tester.tap(find.text('Imran Khan'));
    await settle(tester);
    await tester.tap(find.text('Krishna Residency'));
    await settle(tester);
    await tester.ensureVisible(find.text('Edit lead'));
    await settle(tester);
    await tester.tap(find.text('Edit lead'));
    await settle(tester);
    expect(tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Nothing changed yet')).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextFormField, 'Phone number (10 digits)'), '12345');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save changes'));
    await settle(tester);
    expect(find.text('Enter a 10-digit mobile number'), findsOneWidget);
    expect(writes, isEmpty);
    // Leaving with changes asks first.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextFormField, 'Phone number (10 digits)'), '9811122233');
    await tester.enterText(find.widgetWithText(TextFormField, 'Shop / business name'), 'Krishna Grand');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save changes'));
    await settle(tester);
    expect(writes, ['PUT /agent/leads/L3 {"name":"Krishna Grand","contact":{"phone":"9811122233"}}']);
    expect(find.text('Edit lead'), findsOneWidget); // back on the lead
    expect(find.text('Krishna Grand'), findsWidgets);
    expect(find.text('9811122233'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('who may assign, edit and delete a lead', () {
    expect(LeadManage.canEdit(lead(), person('field_supervisor')), isTrue);
    expect(LeadManage.canEdit(lead(status: 'approved'), person('field_supervisor')), isFalse);
    expect(LeadManage.canEdit(lead(by: 'me'), person('field_agent')), isFalse);
    expect(LeadManage.canAssign(lead(), person('field_agent')), isFalse);
    expect(LeadManage.canAssign(lead(), person('lead_executive')), isTrue);
    expect(LeadManage.canAssign(lead(status: 'approved'), person('field_supervisor')), isFalse);
    expect(LeadManage.canDelete(lead(), person('field_agent')), isFalse);
    expect(LeadManage.canDelete(lead(by: 'me'), person('field_agent')), isTrue);
    expect(LeadManage.canDelete(lead(by: 'me', status: 'converted'), person('field_agent')), isFalse);
    expect(LeadManage.canDelete(lead(), person('field_supervisor')), isTrue);
  });
}
