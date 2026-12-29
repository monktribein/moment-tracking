import 'dart:convert';

import 'package:admin_app/core/api.dart';
import 'package:admin_app/core/session.dart';
import 'package:admin_app/main.dart';
import 'package:admin_app/demo/demo_server.dart';
import 'package:admin_app/screens/field.dart';
import 'package:admin_app/screens/field_reports.dart';
import 'package:admin_app/screens/menu.dart';
import 'package:admin_app/screens/orders_summary.dart';
import 'package:admin_app/screens/roles.dart';
import 'package:admin_app/screens/structure.dart';
import 'package:admin_app/screens/system.dart';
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

/// The visit, its proof and the customer's review, as the server keeps them on a lead.
const visited = {
  'visit': {'checkedInAt': '2026-12-10T06:00:00.000Z', 'checkedOutAt': '2026-12-10T06:45:00.000Z', 'agentName': 'Ravi Kumar', 'checkInLocation': {'lat': 27.4, 'lng': 77.6}, 'distanceFromShopM': 80, 'otpVerifiedAt': '2026-12-10T06:40:00.000Z'},
  'completion': {'completedAt': '2026-12-10T06:44:00.000Z', 'byName': 'Ravi Kumar', 'byCode': 'AG-1', 'images': ['https://img.test/1.jpg'], 'note': 'Counter checked'},
  'review': {'requestedAt': '2026-12-10T06:30:00.000Z', 'phone': '9876500000', 'rating': 4, 'comment': 'Very helpful', 'reviewedAt': '2026-12-10T06:40:00.000Z', 'otpVerified': true},
};

class FakeServer {
  FakeServer({this.role = 'super_admin', this.industry = 'marketing'});

  final String role;
  final String industry;
  final calls = <String>[];
  final bodies = <String, Object?>{};
  String status = 'pending';
  String companyId = 'c1';

  Map<String, dynamic> get admin => {
        'id': 'adm1', 'name': 'Priya Verma', 'email': 'admin@example.test', 'role': role,
        'companies': role == 'platform_owner' ? const <Object>[] : const [{'id': 'c1', 'name': 'Eco Sor', 'status': 'active'}, {'id': 'c2', 'name': 'Shree Power', 'status': 'active'}, {'id': 'c3', 'name': 'Old Firm', 'status': 'suspended'}],
        'company': role == 'platform_owner'
            ? null
            : {
                'id': companyId, 'name': companyId == 'c1' ? 'Eco Sor' : 'Shree Power', 'industry': industry,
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
          if (path == '/auth/switch-company') {
            companyId = '${(jsonDecode(req.body) as Map)['companyId']}';
            return _json({'data': {'token': 't2', 'admin': admin}});
          }
          if (req.method != 'GET') return _json({'success': true, 'data': {}});
          if (path == '/lead-collection/admin/leads/visited') return _json({'data': {...row(status), '_id': 'visited', ...visited}});
          if (path.endsWith('/tracking/history')) return _json({'data': [{'date': '2026-12-20', 'totalKm': 12.5, 'fixes': 90}]});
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
              {'id': 'r1', 'code': 'sales_manager', 'name': 'Sales Manager', 'parentRoleId': null, 'memberCount': 1, 'isSystem': true, 'permissions': ['leaves.approve']},
              {'id': 'r2', 'code': 'field_sales', 'name': 'Field Sales', 'parentRoleId': 'r1', 'memberCount': 1, 'isSystem': false, 'permissions': ['visits.view']},
            ], 'catalogue': {'leaves.approve': 'Approve or reject leave', 'visits.view': 'See sales visits', 'dcr.submit': 'Submit your Daily Call Report', 'brand.new': 'Something newer than the app'}, 'employees': [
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

  test('a completed lead can be reopened before it is approved or rejected', () {
    final reopen = leadsResource().actions.firstWhere((a) => a.label == 'Reopen');
    expect(reopen.when!({'status': 'pending'}), isFalse);
    expect(reopen.when!({'status': 'pending', 'completion': const {'byName': 'Ravi'}}), isTrue);
    expect(reopen.when!({'status': 'pending', 'completion': null, '_extra': const {'completion': {'byName': 'Ravi'}}}), isTrue);
    expect(reopen.when!({'status': 'rejected'}), isTrue);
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

  testWidgets('a role is created under another one, and top level is sent as null', (tester) async {
    final (server, _) = await start(tester);
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute(builder: (_) => const RolesScreen()));
    await settle(tester);
    expect(find.text('Your roles (1)'), findsOneWidget);
    expect(find.text('Built-in roles (1)'), findsOneWidget);
    await tester.tap(find.text('New role'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Area Head');
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await settle(tester);
    await tester.tap(find.text('Nobody (top level)').last);
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Create role'));
    await settle(tester);
    expect(server.bodies['POST /v1/roles'], {'name': 'Area Head', 'parentRoleId': null});
    expect(tester.takeException(), isNull);
  });

  testWidgets('permissions are grouped, saved as a list, and a built-in role cannot be deleted', (tester) async {
    final (server, _) = await start(tester);
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute(builder: (_) => const RolesScreen()));
    await settle(tester);
    await tester.tap(find.text('Sales Manager'));
    await settle(tester);
    expect(find.byTooltip('Delete role'), findsNothing);
    expect(find.text('Save permissions'), findsNothing); // nothing changed yet
    expect(find.text('Sales (0/1)'), findsOneWidget);
    expect(find.text('HR (1/1)'), findsOneWidget);
    expect(find.text('Other (0/1)'), findsOneWidget);
    expect(find.text('Submit your Daily Call Report'), findsNothing); // not a pharma company
    await tester.tap(find.text('See sales visits'));
    await settle(tester);
    // Leaving with a change asks first.
    await tester.pageBack();
    await settle(tester);
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    await tester.tap(find.text('Save permissions'));
    await settle(tester);
    expect((server.bodies['PUT /v1/roles/r1/permissions'] as Map)['permissions'], unorderedEquals(['leaves.approve', 'visits.view']));
    await tester.tap(find.text('Field Sales'));
    await settle(tester);
    await tester.tap(find.byTooltip('Delete role'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await settle(tester);
    expect(server.calls, contains('DELETE /v1/roles/r2'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Super Admin with more companies switches from My account', (tester) async {
    final (server, session) = await start(tester);
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute(builder: (_) => const AccountScreen()));
    await settle(tester);
    expect(find.text('You are here'), findsOneWidget);
    expect(find.text('Suspended'), findsOneWidget);
    await tester.tap(find.text('Shree Power'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Switch'));
    await tester.pumpAndSettle();
    expect(server.bodies['POST /auth/switch-company'], {'companyId': 'c2'});
    expect(session.companyName, 'Shree Power');
    expect(session.api.token, 't2');
    expect((session.vault as MemoryVault).token, 't2');
    expect(find.byType(AccountScreen), findsNothing); // back on a fresh home page
    expect(tester.takeException(), isNull);
  });

  testWidgets('a lead shows the visit, the proof and the review as cards', (tester) async {
    await start(tester);
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute(builder: (_) => RecordScreen(resource: leadsResource(), row: {...row('pending'), '_id': 'visited'})));
    await settle(tester);
    for (final text in ['Shop visit', '80 m', 'Completed with', 'Counter checked', 'Customer review', '4 / 5', '“Very helpful”']) {
      await tester.scrollUntilVisible(find.text(text), 150, scrollable: find.byType(Scrollable).last);
    }
    expect(find.textContaining('45m'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a field agent shows the distance of each day', (tester) async {
    await start(tester);
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute(builder: (_) => AgentScreen(agent: row('active'))));
    await settle(tester);
    expect(find.text('Distance by day'), findsOneWidget);
    expect(find.text('12.5 km'), findsOneWidget);
  });

  Future<List<Uri>> openDemo(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(600, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final asked = <Uri>[];
    final demo = demoClient();
    final api = Api(baseUrl: 'https://demo.local/api', client: MockClient((req) async {
      asked.add(req.url);
      return http.Response.fromStream(await demo.send(http.Request(req.method, req.url)));
    }));
    final session = Session(api, vault: MemoryVault()..token = 't');
    await tester.pumpWidget(AdminApp(session: session));
    await session.restore();
    await tester.pumpAndSettle();
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute(builder: (_) => screen));
    await settle(tester);
    asked.clear();
    return asked;
  }

  testWidgets('the orders summary shows the pipeline, and a status opens its orders', (tester) async {
    final asked = await openDemo(tester, const OrdersSummaryScreen());
    expect(find.text('132'), findsOneWidget); // all orders
    expect(find.text('109'), findsOneWidget); // approved + processed
    expect(find.text('8 payments to verify'), findsOneWidget);
    expect(find.text('BANK TRANSFER'), findsOneWidget);
    expect(find.text('Jul'), findsOneWidget);
    await tester.tap(find.text('Correction required'));
    await settle(tester);
    expect(asked.first.path, endsWith('/v1/purchase-requests'));
    expect(asked.first.queryParameters['status'], 'correction_required');
    expect(tester.takeException(), isNull);
  });

  testWidgets('field reports: leads are filtered by the server, agents by duty', (tester) async {
    final asked = await openDemo(tester, const FieldReportsScreen());
    expect(find.text('8 leads'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Rejected'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Rejected'));
    await settle(tester);
    expect(asked.single.queryParameters['status'], 'rejected');
    expect(find.text('2 leads match'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'nothing like this');
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    expect(asked.last.queryParameters['search'], 'nothing like this');
    expect(find.textContaining('No lead matches'), findsOneWidget);
    await tester.tap(find.text('Field agents').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('8 people'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Checked out'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 people'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('CSV cells are quoted, and a formula stays text', () {
    expect(toCsv(['Shop', 'Phone'], [['Sharma, "A"', '+9198'], ['=1+1', null]]), 'Shop,Phone\r\n"Sharma, ""A""",\'+9198\r\n\'=1+1,\r\n');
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
