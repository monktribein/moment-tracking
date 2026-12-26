import 'dart:async';

import 'package:eco_core/eco_core.dart';
import 'package:eco_pharma/main.dart';
import 'package:eco_pharma/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../mobile/eco_core/test/fake_server.dart';

final today = DateTime.parse(todayIst());
final yesterday = DateTime(today.year, today.month, today.day - 1);

String monthOf(DateTime d) => apiDay(d).substring(0, 7);
final thisMonth = monthOf(today), nextMonth = monthOf(DateTime(today.year, today.month + 1));
String monthName(String month) => DateFormat('MMMM yyyy', 'en_IN').format(DateTime.parse('$month-01'));

Map<String, dynamic> visit(String id, String day, String who) => {'id': id, 'visitDate': day, 'checkinAt': '${day}T05:00:00.000Z', 'partyType': 'doctor', 'partyName': who, 'employeeName': 'Asha Nair', 'distanceM': 40};

Map<String, dynamic> report(int i, {String status = 'approved'}) =>
    {'id': 'r$i', 'employeeId': 'e$i', 'employeeName': 'Person $i', 'reportDate': apiDay(DateTime(2026, 12, 20).subtract(Duration(days: i))), 'workType': 'field', 'area': 'Area $i', 'doctorCalls': 5, 'chemistCalls': 1, 'stockistCalls': 0, 'status': status};

Map<String, dynamic> plan(String month) => {
      'id': 'plan-$month', 'employeeId': 'e1', 'month': month, 'status': 'draft', 'names': {'d1': 'Dr Number 1'}, //
      'days': [{'planDate': '$month-02', 'workType': 'field', 'area': 'Area of $month', 'doctorIds': ['d1']}],
    };

/// The figures of the home screen.
final dashboard = {
  'today': {'visits': {'doctor': 4, 'chemist': 2, 'stockist': 0}}, 'approvals': {'dcrs': 40, 'tourPlans': 0}, 'doctorCoverage': {'percent': 62}, //
  'trend': [for (var i = 13; i >= 0; i--) {'date': apiDay(today.subtract(Duration(days: i))), 'visits': 3 + i % 4}],
};

/// The company's server, as far as these screens ask it.
class Company {
  final doctors = [for (var i = 1; i <= 120; i++) {'id': 'd$i', 'name': 'Dr Number $i', 'specialization': 'Cardiology', 'city': 'Agra', 'isActive': true}];

  /// Reports of the team that wait for the manager.
  late final waiting = [for (var i = 1; i <= 40; i++) report(i, status: 'submitted')];

  List<Map<String, dynamic>> _found(List<Map<String, dynamic>> all, Object? search) => [for (final d in all) if ('$d'.toLowerCase().contains('${search ?? ''}'.toLowerCase())) d];

  late final server = FakeServer((r) {
    final q = r.queryParameters;
    return switch (r.path) {
      '/v1/pharma/doctors' => pageOf(_found(doctors, q['search']), r),
      '/v1/pharma/stockists' => pageOf(_found([for (var i = 1; i <= 120; i++) {'id': 's$i', 'firmName': 'Medico $i', 'kind': 'stockist'}], q['search']), r),
      '/v1/pharma/chemists' => pageOf(const [], r),
      '/v1/pharma/products' => pageOf(_found([for (var i = 1; i <= 120; i++) {'id': 'p$i', 'name': 'Tablet $i', 'strength': '500 mg'}], q['search']), r),
      '/v1/pharma/joint-partners' => {'success': true, 'data': [{'id': 'e2', 'name': 'Meera Nair', 'role': 'asm'}]},
      '/v1/pharma/visits' => pageOf([visit('v1', '${q['from'] ?? '2026-12-01'}', 'Dr of ${q['from']}')], r),
      '/v1/pharma/dcr/day' => {
          'success': true,
          'data': {'date': q['date'], 'counts': {'doctorCalls': 1}, 'visits': [visit('v1', '${q['date']}', 'Dr of ${q['date']}')], 'canSubmit': true},
        },
      '/v1/pharma/dcr' => pageOf(q['toReview'] == 'true' ? waiting : [for (var i = 1; i <= 40; i++) report(i)], r),
      // The server says only when it is asked for a plan whether it can be changed, not after saving it.
      '/v1/pharma/tour-plans/mine' when r.method == 'PUT' => {'success': true, 'data': plan('${(r.data as Map)['month']}')},
      '/v1/pharma/tour-plans/mine' => {'success': true, 'data': {...plan('${q['month']}'), 'editable': true}},
      '/v1/pharma/dashboard' => {'success': true, 'data': dashboard},
      '/v1/notifications' => pageOf(const [], r, {'unread': 0}),
      '/v1/expenses' || '/v1/leaves' || '/v1/payroll' || '/v1/attendance/history' => pageOf(const [], r),
      '/v1/holidays' => {'success': true, 'data': const []},
      '/v1/attendance/today' => {'success': true, 'data': {'checkedIn': false}},
      _ => {'success': true, 'data': const {}},
    };
  });

  Iterable<Object?> asked(String path, String about) => [for (final c in server.to(path)) c.queryParameters[about]];
}

const _modules = ['pharma_doctors', 'pharma_trade', 'pharma_products', 'pharma_visits', 'pharma_dcr', 'pharma_tour_plans', 'hr'];
const mr = {
  'id': 'u1', 'role': 'mr', 'name': 'Asha Nair', 'employeeId': 'e1', 'industry': 'pharma', 'modules': _modules, //
  'permissions': ['doctors.view', 'doctors.manage', 'chemists.view', 'chemists.manage', 'stockists.view', 'pharma_visits.view', 'pharma_visits.record', 'dcr.submit', 'tour_plans.submit'],
};
const manager = {
  'id': 'u2', 'role': 'asm', 'name': 'Meera Nair', 'employeeId': 'e2', 'industry': 'pharma', 'modules': _modules, //
  'permissions': ['doctors.view', 'pharma_visits.view', 'dcr.submit', 'dcr.approve', 'tour_plans.submit', 'tour_plans.approve', 'expenses.approve', 'leaves.approve'],
};

Future<GoRouter> open(WidgetTester tester, Company company, [Map<String, dynamic> user = mr]) {
  SharedPreferences.setMockInitialValues({});
  return openApp(tester, company.server, const EcoPharmaApp(), routerProvider, user: user);
}

/// Chooses yesterday in the calendar behind the button "Today".
Future<void> chooseYesterday(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(AppBar, 'Today').last);
  await tester.tap(find.descendant(of: find.byType(AppBar), matching: find.text('Today')).last);
  await turn(tester);
  if (yesterday.month != today.month) {
    await tester.tap(find.byTooltip('Previous month'));
    await turn(tester);
  }
  await tester.tap(find.descendant(of: find.byType(DatePickerDialog), matching: find.text('${yesterday.day}')).last);
  await tester.pump();
  await tester.tap(find.text('OK'));
  await turn(tester);
}

/// The phone's position and its permission, as if both were given.
void giveGps(WidgetTester tester) {
  void answer(String channel, Object? Function(String method) with_) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(channel), (call) async => with_(call.method));
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(channel), null));
  }

  answer('flutter.baseflow.com/permissions/methods', (_) => 1);
  answer('flutter.baseflow.com/geolocator', (method) => switch (method) {
        'isLocationServiceEnabled' => true,
        'getCurrentPosition' => {'latitude': 27.18, 'longitude': 78.01, 'accuracy': 8.0, 'timestamp': 1766640000000},
        _ => 3,
      });
}

/// Where each text stands.
Map<String, double> places(WidgetTester tester) => {
      for (final e in find.byType(Text).evaluate())
        if ((e.widget as Text).data case final text?) text: tester.getTopLeft(find.byElementPredicate((x) => x == e)).dy,
    };

/// Presses something that may still be below the edge of the screen.
Future<void> press(WidgetTester tester, Finder it) async {
  await tester.ensureVisible(it);
  // The field with the cursor scrolls itself back into view; nothing can be pressed meanwhile.
  await settle(tester);
  await tester.tap(it);
  await turn(tester);
}

/// Types into the search of the open sheet.
Future<void> search(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).last, text);
  await tester.pump(const Duration(milliseconds: 450));
  await settle(tester);
}

void main() {
  setUpAll(() => initializeDateFormatting('en_IN'));

  testWidgets('the home screen stands at once, and nothing moves when the figures arrive', (tester) async {
    final company = Company(), answer = company.server.answer, gate = Completer<void>();
    company.server.answer = (r) => gate.future.then((_) => answer(r));
    await open(tester, company);
    expect(find.text('Asha Nair'), findsOneWidget);
    expect(find.text('My visits, last 14 days'), findsOneWidget);
    expect(find.text('Not checked in yet'), findsNothing);
    expect(find.text('0'), findsNothing);
    final before = places(tester);
    gate.complete();
    await settle(tester);
    expect(find.text('62%'), findsOneWidget);
    expect(find.text('Not checked in yet'), findsOneWidget);
    final after = places(tester);
    for (final text in ['Doctor calls today', 'My visits, last 14 days', 'Quick actions']) {
      expect(after[text], moreOrLessEquals(before[text]!, epsilon: .6), reason: text);
    }
  });

  testWidgets('a figure the server did not give is a dash, not a nought', (tester) async {
    final company = Company(), answer = company.server.answer;
    company.server.answer = (r) => r.path == '/v1/pharma/dashboard' || r.path == '/v1/attendance/today' ? answerWith({'message': 'busy'}, 500) : answer(r);
    await open(tester, company);
    expect(find.text('—'), findsNWidgets(3));
    expect(find.text('Not checked in yet'), findsNothing);
  });

  testWidgets('all reports that wait can be reached, and one that is decided leaves the list at once', (tester) async {
    final company = Company(), answer = company.server.answer, gate = Completer<void>(), decision = Completer<void>();
    final router = await open(tester, company, manager);
    router.push('/approvals');
    await turn(tester);
    await tester.scrollUntilVisible(find.textContaining('Person 40'), 600, scrollable: find.byType(Scrollable).last, maxScrolls: 40);
    await tester.scrollUntilVisible(find.textContaining('Person 1 '), -600, scrollable: find.byType(Scrollable).last, maxScrolls: 40);
    await tester.tap(find.textContaining('Person 1 '));
    await turn(tester);
    company.server.answer = (r) async {
      await (r.method == 'POST' ? decision : gate).future;
      return answer(r);
    };
    await tester.tap(find.text('Approve'));
    await tester.pump();
    await tester.tap(find.text('Approve'));
    decision.complete();
    await turn(tester);
    expect(company.server.to('/v1/pharma/dcr/r1/approve'), hasLength(1));
    expect(find.textContaining('Person 1 '), findsNothing);
    expect(find.textContaining('Person 2 '), findsOneWidget);
    company.waiting.removeAt(0);
    gate.complete();
    await settle(tester);
    expect(find.textContaining('Person 1 '), findsNothing);
  });

  testWidgets('a visit is sent with the products, samples and the manager that were chosen', (tester) async {
    giveGps(tester);
    final company = Company();
    final router = await open(tester, company);
    router.push('/visits/new?type=doctor&party=d7&name=Dr%20Number%207');
    await turn(tester);

    await tester.tap(find.text('Choose'));
    await turn(tester);
    await tester.tap(find.text('Tablet 1 500 mg'));
    await search(tester, 'Tablet 120');
    await tester.tap(find.text('Tablet 120 500 mg'));
    await tester.pump();
    await tester.tap(find.text('Done (2)'));
    await turn(tester);
    expect(find.byType(InputChip), findsNWidgets(2));

    await tester.tap(find.text('Add'));
    await turn(tester);
    await search(tester, 'Tablet 119');
    await tester.tap(find.text('Tablet 119 500 mg'));
    await turn(tester);
    await tester.enterText(find.byType(TextField).last, '0');
    await tester.tap(find.text('Add').last);
    await turn(tester);
    expect(find.text('From 1 to 10,000'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '3');
    await tester.tap(find.text('Add').last);
    await turn(tester);
    expect(find.text('Quantity 3'), findsOneWidget);

    await press(tester, find.text('Joint working with'));
    await tester.tap(find.text('Meera Nair').last);
    await turn(tester);
    await press(tester, find.text('Save visit here (GPS)'));
    final sent = company.server.to('/v1/pharma/visits').singleWhere((c) => c.method == 'POST').data as Map;
    expect(sent['partyId'], 'd7');
    expect(sent['productIds'], ['p1', 'p120']);
    expect(sent['samples'], [{'productId': 'p119', 'quantity': 3}]);
    expect(sent['jointEmployeeId'], 'e2');
    expect((sent['lat'], sent['lng']), (27.18, 78.01));
  });

  testWidgets('a plan that was saved as a draft can still be changed and sent', (tester) async {
    final company = Company();
    final router = await open(tester, company);
    router.push('/tour-plan');
    await turn(tester);
    await tester.tap(find.textContaining('Area of $thisMonth'));
    await turn(tester);
    await tester.enterText(find.byType(TextField).first, 'Sadar');
    await tester.scrollUntilVisible(find.text('Done'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Done'));
    await turn(tester);
    await tester.tap(find.text('Save draft'));
    await turn(tester);
    final saved = company.server.calls.singleWhere((c) => c.method == 'PUT').data as Map;
    expect(((saved['days'] as List).single as Map)['area'], 'Sadar');
    await tester.tap(find.text('Submit'));
    await turn(tester);
    expect(company.server.to('/v1/pharma/tour-plans/plan-$thisMonth/submit'), hasLength(1));
  });

  testWidgets('a doctor far down in a long list can be planned for a day', (tester) async {
    final company = Company();
    final router = await open(tester, company);
    router.push('/tour-plan');
    await turn(tester);
    await tester.tap(find.textContaining('Area of $thisMonth'));
    await turn(tester);
    await tester.tap(find.text('Doctors (1)'));
    await turn(tester);
    await search(tester, 'Number 120');
    await tester.tap(find.text('Dr Number 120'));
    await tester.pump();
    await tester.tap(find.text('Done (2)'));
    await turn(tester);
    expect(find.text('Dr Number 1, Dr Number 120'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Done'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Done'));
    await turn(tester);
    await tester.tap(find.text('Save draft'));
    await turn(tester);
    final saved = company.server.calls.singleWhere((c) => c.method == 'PUT').data as Map;
    expect(((saved['days'] as List).single as Map)['doctorIds'], ['d1', 'd120']);
  });

  testWidgets('the buttons in the blue bar can be read', (tester) async {
    Color? colorOf(String text) => tester.widget<RichText>(find.descendant(of: find.descendant(of: find.byType(AppBar), matching: find.text(text)), matching: find.byType(RichText)).last).text.style?.color;
    final router = await open(tester, Company());
    router.push('/dcr-page');
    await turn(tester);
    expect(colorOf('Today'), Colors.white);
    router.push('/tour-plan');
    await turn(tester);
    await tester.tap(find.textContaining('Area of $thisMonth'));
    await turn(tester);
    expect(colorOf('Clear day'), Colors.white);
  });

  testWidgets('a form for a new chemist opens at once, and any stockist can be chosen', (tester) async {
    final company = Company();
    final router = await open(tester, company);
    router.push('/party/chemists/new');
    await turn(tester);
    expect(find.text('Store name *'), findsOneWidget);
    expect(company.server.to('/v1/pharma/stockists'), isEmpty);
    await tester.enterText(find.byType(TextFormField).first, 'Gupta Medical');
    await tester.scrollUntilVisible(find.text('Supplied by (stockist)'), 200, scrollable: find.byType(Scrollable).first);
    await press(tester, find.text('Supplied by (stockist)'));
    await search(tester, 'dico 120');
    await tester.tap(find.text('Medico 120'));
    await turn(tester);
    expect(find.text('Medico 120'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Save'), 200, scrollable: find.byType(Scrollable).first);
    await press(tester, find.text('Save'));
    final sent = company.server.to('/v1/pharma/chemists').singleWhere((c) => c.method == 'POST').data as Map;
    expect((sent['firmName'], sent['stockistId']), ('Gupta Medical', 's120'));
  });

  testWidgets('expenses, leave and payslips are the person\'s own, also for someone who approves those of others', (tester) async {
    final company = Company();
    final router = await open(tester, company, manager);
    for (final (page, path) in [('/expenses', '/v1/expenses'), ('/leaves', '/v1/leaves'), ('/payslips', '/v1/payroll')]) {
      router.push(page);
      await turn(tester);
      expect(company.asked(path, 'employeeId').toSet(), {'e2'}, reason: page);
    }
  });

  testWidgets('another day shows the visits of that day', (tester) async {
    final company = Company();
    final router = await open(tester, company);
    router.go('/visits');
    await turn(tester);
    expect(find.text('Dr of ${apiDay(today)}'), findsOneWidget);
    await chooseYesterday(tester);
    expect(company.asked('/v1/pharma/visits', 'from').last, apiDay(yesterday));
    expect(find.text('Dr of ${apiDay(yesterday)}'), findsOneWidget);
    expect(find.text('Dr of ${apiDay(today)}'), findsNothing);
  });

  testWidgets('a report is sent for the day whose visits it shows', (tester) async {
    final company = Company();
    final router = await open(tester, company);
    router.go('/dcr');
    await turn(tester);
    await chooseYesterday(tester);
    expect(company.asked('/v1/pharma/dcr/day', 'date').last, apiDay(yesterday));
    expect(find.text('Dr of ${apiDay(yesterday)}'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Submit report'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Submit report'));
    await turn(tester);
    expect((company.server.to('/v1/pharma/dcr').single.data as Map)['date'], apiDay(yesterday));
  });

  testWidgets('a doctor far down in a long list can be chosen for a visit', (tester) async {
    final company = Company();
    final router = await open(tester, company);
    router.push('/visits/new');
    await turn(tester);
    await tester.tap(find.text('Tap to choose'));
    await turn(tester);
    await tester.enterText(find.byType(TextField).last, 'Number 120');
    await tester.pump(const Duration(milliseconds: 450));
    await settle(tester);
    await tester.tap(find.text('Dr Number 120'));
    await turn(tester);
    expect(find.text('Dr Number 120'), findsOneWidget);
    expect(find.text('Tap to choose'), findsNothing);
  });

  testWidgets('all earlier reports can be reached', (tester) async {
    final company = Company();
    final router = await open(tester, company);
    router.push('/dcr/history');
    await turn(tester);
    await tester.scrollUntilVisible(find.textContaining('Area 40'), 600, scrollable: find.byType(Scrollable).last, maxScrolls: 40);
    expect(company.asked('/v1/pharma/dcr', 'employeeId').toSet(), {'e1'});
  });

  testWidgets('while another month is loading, the plan of the last one cannot be sent', (tester) async {
    final company = Company(), answer = company.server.answer, gate = Completer<void>();
    final router = await open(tester, company);
    router.push('/tour-plan');
    await turn(tester);
    expect(find.textContaining('Area of $thisMonth'), findsOneWidget);
    company.server.answer = (r) => r.queryParameters['month'] == nextMonth ? gate.future.then((_) => answer(r)) : answer(r);
    await tester.tap(find.text(monthName(nextMonth)));
    await turn(tester);
    await tester.tap(find.text('Submit'), warnIfMissed: false);
    await turn(tester);
    expect(company.server.calls.where((c) => c.method == 'POST'), isEmpty);

    // Back to the first month; the answer for the other one comes too late.
    await tester.tap(find.text(monthName(thisMonth)));
    await turn(tester);
    gate.complete();
    await settle(tester);
    expect(find.textContaining('Area of $thisMonth'), findsOneWidget);
    expect(find.textContaining('Area of $nextMonth'), findsNothing);
  });

  testWidgets('after another month could not be loaded, the plan of the last one cannot be sent', (tester) async {
    final company = Company(), answer = company.server.answer;
    final router = await open(tester, company);
    router.push('/tour-plan');
    await turn(tester);
    company.server.answer = (r) => r.queryParameters['month'] == nextMonth ? answerWith({'message': 'Please try again'}, 503) : answer(r);
    await tester.tap(find.text(monthName(nextMonth)));
    await turn(tester);
    expect(find.text('Please try again'), findsOneWidget);
    await tester.tap(find.text('Submit'), warnIfMissed: false);
    await turn(tester);
    expect(company.server.calls.where((c) => c.method == 'POST'), isEmpty);
  });

  testWidgets('doctors are searched for while the person types', (tester) async {
    final company = Company();
    final router = await open(tester, company);
    router.go('/doctors');
    await turn(tester);
    await tester.enterText(find.byType(TextField).first, 'Number 77');
    await tester.pump(const Duration(milliseconds: 450));
    await settle(tester);
    expect(find.text('Dr Number 77'), findsOneWidget);
    expect(find.text('Dr Number 1'), findsNothing);
  });
}
