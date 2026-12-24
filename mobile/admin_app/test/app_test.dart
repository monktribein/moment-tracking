import 'dart:convert';

import 'package:admin_app/core/api.dart';
import 'package:admin_app/core/session.dart';
import 'package:admin_app/main.dart';
import 'package:admin_app/screens/field.dart';
import 'package:admin_app/screens/menu.dart';
import 'package:admin_app/screens/structure.dart';
import 'package:admin_app/ui/form.dart';
import 'package:admin_app/ui/resource.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class MemoryVault implements TokenVault {
  String? token;
  @override
  Future<String?> read() async => token;
  @override
  Future<void> write(String t) async => token = t;
  @override
  Future<void> clear() async => token = null;
}

/// A record that has the fields every list and detail screen reads, in every
/// status, so action buttons show up.
Map<String, dynamic> row(String status) => {
      'id': 'a1', '_id': 'a1', 'requestId': 'r1', 'status': status, 'paymentStatus': 'pending',
      'name': 'Radhe Guest House With A Rather Long Business Name', 'firmName': 'Sharma Traders', 'employeeName': 'Priya Verma',
      'agentName': 'Ravi', 'distributorName': 'Sharma Traders', 'customerName': 'Mohan', 'title': 'Office closed', 'body': 'Holiday on Friday',
      'requestNo': 'PR-0001', 'complaintNo': 'C-0001', 'role': 'field_sales', 'mobile': '9876543210', 'phone': '9876543210',
      'city': 'Mathura', 'state': 'Uttar Pradesh', 'district': 'Mathura', 'amount': 125000, 'netPayable': 22000, 'month': '2026-12',
      'visitDate': '2026-12-10', 'fromDate': '2026-12-10', 'toDate': '2026-12-12', 'dueDate': '2026-12-11', 'expenseDate': '2026-12-01',
      'holidayDate': '2026-12-25', 'createdAt': '2026-12-08T05:00:00.000Z', 'isActive': true, 'portalAccess': false,
      'location': {'city': 'Mathura', 'district': 'Mathura', 'coordinates': {'lat': 27.49, 'lng': 77.67}},
      'contact': {'ownerName': 'Shyam', 'phone': '9876500000'},
      'items': [{'productName': 'Battery 150Ah', 'quantity': 4}], 'weeklyOff': ['sunday'],
      'counts': {'staff': 4, 'leads': 12}, 'lat': 27.49, 'lng': 77.67, 'minutesAgo': 3, 'productId': 'p1',
    };

class FakeServer {
  FakeServer({this.role = 'super_admin', this.industry = 'marketing'});

  final String role;
  final String industry;
  final calls = <String>[];
  final bodies = <String, Object?>{};
  String status = 'pending';

  Map<String, dynamic> get admin => {
        'id': 'adm1', 'name': 'Priya Verma', 'email': 'admin@example.test', 'role': role,
        'company': role == 'platform_owner'
            ? null
            : {
                'id': 'c1', 'name': 'Eco Sor', 'industry': industry,
                'modules': industry == 'pharma'
                    ? ['pharma_doctors', 'pharma_trade', 'pharma_products', 'pharma_visits', 'pharma_dcr', 'pharma_tour_plans', 'hr']
                    : ['sales', 'orders', 'service', 'hr', 'field_tracking'],
              },
      };

  http.Response _json(Object? body, [int code = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), code, headers: {'content-type': 'application/json'});

  Api api() => Api(
        baseUrl: 'https://api.test/api',
        client: MockClient((req) async {
          final path = req.url.path.replaceFirst('/api', '');
          calls.add('${req.method} $path');
          if (req.body.isNotEmpty && req.method != 'GET') bodies['${req.method} $path'] = jsonDecode(req.body);
          if (path == '/auth/login') {
            final body = jsonDecode(req.body) as Map;
            if (body['password'] != 'right') return _json({'success': false, 'message': 'Invalid email or password'}, 401);
            return _json({'success': true, 'data': {'token': 't1', 'admin': admin}});
          }
          if (path == '/auth/me') return _json({'success': true, 'data': admin});
          if (req.method != 'GET') return _json({'success': true, 'data': {}});
          final rows = [row(status)];
          final paged = {'success': true, 'data': rows, 'meta': {'page': 1, 'limit': 25, 'total': 1}};
          if (path.endsWith('/leads/stats')) return _json({'data': {'total': 12, 'pending': 3, 'converted': 2, 'capturedLast7Days': 5}});
          if (path == '/v1/dashboard/admin') {
            return _json({'data': {'employees': 9, 'presentToday': 6, 'visitsToday': 4, 'distributors': 15, 'customers': 40, 'pendingLeaves': 1, 'complaints': {'open': 2, 'closed': 5}, 'purchaseRequests': {'submitted': 3, 'approved': 7}, 'trend': [{'month': '2026-11', 'requests': 5}], 'topDistributors': [{'firmName': 'Sharma Traders', 'units': 30}]}});
          }
          if (path == '/v1/pharma/dashboard') return _json({'data': {'visitsToday': 4, 'activeMrs': 6}});
          if (path.endsWith('/attendance/summary')) return _json({'data': {'summaryMap': {}, 'todayMap': {}}});
          if (path.startsWith('/lead-collection/admin/attendance/agent/')) return _json({'data': {'summary': {}, 'records': [row('present')]}});
          if (path == '/v1/roles/hierarchy') {
            return _json({'data': {'roles': [
              {'id': 'r1', 'name': 'Sales Manager', 'parentRoleId': null, 'memberCount': 1},
              {'id': 'r2', 'name': 'Field Sales', 'parentRoleId': 'r1', 'memberCount': 1},
            ], 'employees': [
              {'id': 'e1', 'name': 'Asha Mehta', 'roleId': 'r1', 'managerId': null, 'isActive': true},
              {'id': 'e2', 'name': 'Ravi Kumar', 'roleId': 'r2', 'managerId': null, 'isActive': true},
            ]}});
          }
          if (path == '/v1/roles') return _json({'data': {'roles': [{'id': 'r1', 'code': 'hr', 'name': 'HR', 'permissions': ['x']}], 'catalogue': {'leaves.approve': 'Approve leave'}}});
          if (path.startsWith('/v1/reports/')) return _json({'data': {'rows': [row('pending')], 'total': 1, 'summary': {'total': 1}}});
          if (path == '/v1/performance/weekly') {
            return _json({
              'data': {
                'from': '2026-12-15', 'to': '2026-12-21', 'threshold': 50, 'lowCount': 1, 'noTargetCount': 1,
                'rows': [
                  {'employeeId': 'e1', 'employeeName': 'Ravi Kumar', 'roleName': 'Field Sales', 'role': 'field_sales', 'pct': 30, 'low': true, 'hasTarget': true,
                   'metrics': ['visits', 'calls'], 'monthlyTarget': {'visits': 20}, 'results': [{'metric': 'visits', 'target': 20, 'actual': 6, 'pct': 30}], 'process': {'daysPresent': 4, 'visitsDone': 6, 'calls': 9, 'leaveDays': 1}},
                  {'employeeId': 'e2', 'employeeName': 'Neha Gupta', 'roleName': 'Tele Sales', 'role': 'tele_sales', 'pct': null, 'low': false, 'hasTarget': false, 'results': [], 'process': {}},
                ],
              },
            });
          }
          if (path == '/v1/settings/payroll') return _json({'data': {'calcDaysMode': 'calendar', 'halfDayEnabled': true}});
          if (path == '/v1/sales/targets') return _json({'data': {'month': '2026-12', 'orders': [{'distributorName': 'Not a target'}], 'rows': [{'employeeName': 'Ravi', 'targetUnits': 10, 'actualUnits': 4}]}});
          if (path == '/lead-collection/admin/leads' || path == '/lead-collection/admin/users') return _json({'data': {'items': rows, 'total': 1}});
          // A single record: /something/a1
          if (path.endsWith('/a1')) return _json({'data': row(status)});
          return _json(paged);
        }),
      );
}

Future<(FakeServer, Session)> start(WidgetTester tester, {String role = 'super_admin', String industry = 'marketing', bool signedIn = true}) async {
  tester.view.physicalSize = const Size(360, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final server = FakeServer(role: role, industry: industry);
  final vault = MemoryVault()..token = signedIn ? 't1' : null;
  final session = Session(server.api(), vault: vault);
  await tester.pumpWidget(AdminApp(session: session));
  await session.restore();
  await tester.pumpAndSettle();
  return (server, session);
}

/// Lets requests finish without waiting for endless animations (map tiles).
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

void main() {
  testWidgets('login: a wrong password is explained, the right one opens the dashboard', (tester) async {
    final (server, _) = await start(tester, signedIn: false);
    await tester.enterText(find.byType(TextField).first, 'admin@example.test');
    await tester.enterText(find.byType(TextField).last, 'wrong');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid email or password'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'right');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Priya Verma'), findsOneWidget);
    expect(find.text('Total leads'), findsOneWidget);
    expect(server.calls, contains('GET /v1/dashboard/admin'));
  });

  testWidgets('bottom tabs open without errors', (tester) async {
    await start(tester);
    for (final tab in ['Leads', 'Approvals', 'Team', 'More', 'Home']) {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
  });

  for (final industry in ['marketing', 'pharma']) {
    testWidgets('$industry: every screen in the menu opens, and so does a record in each list', (tester) async {
      final (server, session) = await start(tester, industry: industry);
      final items = [for (final g in adminMenu(session)) ...g.items];
      expect(items.length, greaterThan(12));
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      for (final item in items) {
        navigator.push(MaterialPageRoute(builder: (_) => item.build()));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '$industry / ${item.label}');
        if (find.byType(RecordTile).evaluate().isNotEmpty) {
          await tester.tap(find.byType(RecordTile).first);
          await settle(tester);
          expect(tester.takeException(), isNull, reason: '$industry / ${item.label} detail');
          expect(find.byType(RecordScreen), findsOneWidget, reason: item.label);
        }
        navigator.popUntil((r) => r.isFirst);
        await settle(tester);
      }
      expect(server.calls.length, greaterThan(items.length));
    });
  }

  testWidgets('every add and action form opens', (tester) async {
    final (server, session) = await start(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    var forms = 0;
    for (final status in ['pending', 'submitted', 'approved', 'draft', 'open', 'scheduled']) {
      server.status = status;
      for (final item in [for (final g in adminMenu(session)) ...g.items]) {
        final screen = item.build();
        if (screen is! ResourceScreen) continue;
        final r = screen.resource;
        final all = [if (r.createFields != null) r.createFields!, for (final a in [...r.actions, ...r.listActions]) if (a.fields != null) a.fields!];
        for (final fields in all) {
          navigator.push(MaterialPageRoute(builder: (_) => FormScreen(title: item.label, fields: fields, row: row(status), submit: (_) async => null)));
          await settle(tester);
          expect(tester.takeException(), isNull, reason: item.label);
          navigator.popUntil((r) => r.isFirst);
          await settle(tester);
          forms++;
        }
      }
      if (status != 'pending') break;
    }
    expect(forms, greaterThan(30));
  });

  testWidgets('approving a lead from the inbox calls the right endpoint', (tester) async {
    final (server, _) = await start(tester);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Approvals')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Leads to review'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Approve').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Looks good');
    await tester.tap(find.widgetWithText(FilledButton, 'Approve').last);
    await tester.pumpAndSettle();
    expect(server.bodies['POST /lead-collection/admin/leads/a1/approve'], {'note': 'Looks good'});
  });

  testWidgets('Approvals lists every order at the top', (tester) async {
    final (server, _) = await start(tester);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Approvals')));
    await tester.pumpAndSettle();
    expect(server.calls, contains('GET /v1/purchase-requests'));
    expect(tester.getTopLeft(find.text('Orders (1)')).dy, lessThan(tester.getTopLeft(find.textContaining('Leads to review')).dy));
  });

  testWidgets('weekly performance lists people worst first, with targets and the low count', (tester) async {
    final (server, session) = await start(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    final item = [for (final g in adminMenu(session)) ...g.items].firstWhere((i) => i.label == 'Weekly performance');
    navigator.push(MaterialPageRoute(builder: (_) => item.build()));
    await settle(tester);
    expect(find.text('Ravi Kumar'), findsOneWidget);
    expect(find.text('30%'), findsOneWidget);
    expect(find.text('6 / 20'), findsOneWidget);
    expect(find.text('No target'), findsOneWidget);
    expect(find.text('Below 50%'), findsOneWidget);
    expect(server.calls, contains('GET /v1/performance/weekly'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a person sets this month\'s target', (tester) async {
    final (server, session) = await start(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    final item = [for (final g in adminMenu(session)) ...g.items].firstWhere((i) => i.label == 'Weekly performance');
    navigator.push(MaterialPageRoute(builder: (_) => item.build()));
    await settle(tester);
    await tester.tap(find.text('Ravi Kumar'));
    await tester.pumpAndSettle();
    expect(find.text('Target for Ravi Kumar'), findsOneWidget);
    expect(find.widgetWithText(TextField, '20'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '15');
    await tester.tap(find.text('Save target'));
    await tester.pumpAndSettle();
    expect(server.calls, contains('POST /v1/performance/targets'));
    expect(server.bodies['POST /v1/performance/targets'], allOf(containsPair('employeeId', 'e1'), containsPair('month', '2026-12'), containsPair('targetVisits', 20), containsPair('targetCalls', 15)));
    expect(find.text('Target for Ravi Kumar'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live map shows freshness chips and filters the list', (tester) async {
    final (server, _) = await start(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    navigator.push(MaterialPageRoute(builder: (_) => fieldLiveScreen()));
    await settle(tester);
    expect(server.calls, contains('GET /lead-collection/admin/tracking/live'));
    expect(find.widgetWithText(FilterChip, 'Live 1'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'Live 1'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilterChip, 'Live 1'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('team structure shows the role tree and saves a reporting line', (tester) async {
    final (server, _) = await start(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    navigator.push(MaterialPageRoute(builder: (_) => const StructureScreen()));
    await settle(tester);
    expect(server.calls, contains('GET /v1/roles/hierarchy'));
    expect(find.text('Sales Manager'), findsOneWidget);
    expect(find.text('Field Sales'), findsOneWidget);
    await tester.tap(find.text('Reporting'));
    await settle(tester);
    expect(find.text('Reports to nobody'), findsNWidgets(2));
    await tester.tap(find.text('Ravi Kumar'));
    await settle(tester);
    await tester.tap(find.text('Asha Mehta').last);
    await settle(tester);
    expect(server.bodies['POST /v1/roles/reporting-line'], {'employeeId': 'e2', 'managerId': 'e1'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('Team switches between employees and the field team only', (tester) async {
    final (server, _) = await start(tester);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Team')));
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNWidgets(2));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Field team'));
    await tester.pumpAndSettle();
    expect(server.calls, contains('GET /lead-collection/admin/users'));
    expect(find.byType(ChoiceChip), findsNWidgets(2));
    expect(find.byType(FloatingActionButton), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Employee'));
    await tester.pumpAndSettle();
    expect(find.text('Employees'), findsOneWidget);
  });

  testWidgets('the Leads and Team tabs have no add button', (tester) async {
    await start(tester);
    for (final tab in ['Leads', 'Team']) {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingActionButton), findsNothing, reason: tab);
    }
  });

  testWidgets('the platform owner sees companies only', (tester) async {
    final (server, _) = await start(tester, role: 'platform_owner');
    expect(find.text('Companies'), findsWidgets);
    expect(find.text('Leads'), findsNothing);
    expect(server.calls, contains('GET /platform/companies'));
    await tester.tap(find.byType(RecordTile).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('an expired login returns to the sign-in screen with the reason', (tester) async {
    final (_, session) = await start(tester);
    await session.signOut(reason: 'Your session has expired');
    await tester.pumpAndSettle();
    expect(find.text('Your session has expired'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
  });

  test('every list shape the server uses is read', () {
    expect(Paged.from({'data': [{'a': 1}], 'meta': {'total': 9}}).total, 9);
    expect(Paged.from({'data': {'items': [{'a': 1}], 'total': 4}}).total, 4);
    expect(Paged.from({'data': [{'a': 1}], 'pagination': {'total': 3}}).total, 3);
    expect(Paged.from({'data': [{'a': 1}]}).items, hasLength(1));
    expect(Paged.from(null).items, isEmpty);
  });
}
