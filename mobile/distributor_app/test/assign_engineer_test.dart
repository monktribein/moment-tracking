import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vyapar_setu/data.dart';
import 'package:vyapar_setu/screens/service.dart';

final _posts = <(String, Map)>[];

Api _api() => Api(
      baseUrl: 'https://x.test/api',
      client: MockClient((req) async {
        http.Response ok(Object b) => http.Response(jsonEncode(b), 200, headers: {'content-type': 'application/json'});
        final path = req.url.path.replaceFirst('/api', '');
        if (req.method == 'POST') {
          _posts.add((path, jsonDecode(req.body) as Map));
          return ok({'data': {}});
        }
        if (path == '/v1/complaints/engineers') {
          return ok({'data': [
            {'engineerId': 'en1', 'name': 'Ravi Kumar', 'mobile': '9811100022', 'activeJobs': 2},
            {'engineerId': 'en2', 'name': 'Imran Khan', 'mobile': '9811100033', 'activeJobs': 0},
          ]});
        }
        return ok({'data': [
          {'id': 'c1', 'complaintNo': 'C-0001', 'status': 'open', 'category': 'inverter_not_working', 'customerName': 'Mohan', 'customerMobile': '9876543210', 'serviceAddress': '12 Station Road', 'model': 'T-1500', 'createdAt': '2026-12-10T10:00:00Z'},
          {'id': 'c2', 'complaintNo': 'C-0002', 'status': 'assigned', 'category': 'battery_not_charging', 'customerName': 'Sita', 'engineerName': 'Ravi Kumar', 'scheduledDate': '2026-12-26', 'assignmentNote': 'Call first', 'createdAt': '2026-12-09T10:00:00Z'},
        ]});
      }),
    );

Future<void> _open(WidgetTester tester, {required bool assign, required String no}) async {
  _posts.clear();
  await tester.pumpWidget(MaterialApp(home: ServiceScreen(api: _api(), assign: assign)));
  await tester.pumpAndSettle();
  await tester.tap(find.text(no));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('assign: the distributor picks an field agent, a day and a note, and the visit card shows them', (tester) async {
    await _open(tester, assign: true, no: 'C-0001');
    expect(find.text('No field agent is assigned yet.'), findsOneWidget);
    expect(find.text('12 Station Road'), findsOneWidget);
    await tester.tap(find.text('Assign field agent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Imran Khan'));
    await tester.enterText(find.widgetWithText(TextField, 'Note for the field agent (optional)'), 'Call before reaching');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Assign field agent').last);
    await tester.pumpAndSettle();
    expect(_posts, hasLength(1));
    expect(_posts.single.$1, '/v1/complaints/c1/assign');
    expect(_posts.single.$2, containsPair('engineerId', 'en2'));
    expect(_posts.single.$2, containsPair('note', 'Call before reaching'));
    expect(_posts.single.$2['scheduledDate'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    expect(find.text('Imran Khan'), findsOneWidget);
    expect(find.text('Call before reaching'), findsOneWidget);
    expect(find.text('Change field agent'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('assign: nothing is sent without an field agent', (tester) async {
    await _open(tester, assign: true, no: 'C-0001');
    await tester.tap(find.text('Assign field agent'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Assign field agent').last);
    await tester.pumpAndSettle();
    expect(find.text('Choose a field agent'), findsOneWidget);
    expect(_posts, isEmpty);
  });

  testWidgets('assign: changing the field agent needs a reason and uses the reassign route', (tester) async {
    await _open(tester, assign: true, no: 'C-0002');
    expect(find.text('Call first'), findsOneWidget);
    await tester.tap(find.text('Change field agent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Imran Khan'));
    await tester.tap(find.widgetWithText(FilledButton, 'Change field agent').last);
    await tester.pumpAndSettle();
    expect(find.text('Tell why the field agent is changed'), findsOneWidget);
    expect(_posts, isEmpty);
    await tester.enterText(find.widgetWithText(TextField, 'Why change the field agent?'), 'Ravi is on leave');
    await tester.tap(find.widgetWithText(FilledButton, 'Change field agent').last);
    await tester.pumpAndSettle();
    expect(_posts.single.$1, '/v1/complaints/c2/reassign');
    expect(_posts.single.$2, containsPair('reason', 'Ravi is on leave'));
  });

  testWidgets('assign: with the flag off the detail shows the visit but no assign button', (tester) async {
    await _open(tester, assign: false, no: 'C-0002');
    expect(find.text('Ravi Kumar'), findsOneWidget);
    expect(find.text('Call first'), findsOneWidget);
    expect(find.text('Change field agent'), findsNothing);
    expect(find.text('Assign field agent'), findsNothing);
  });
}
