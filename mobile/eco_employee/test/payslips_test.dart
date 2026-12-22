import 'package:eco_core/eco_core.dart';
import 'package:eco_employee/screens/payslips_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Api extends ApiClient {
  _Api(this.rows) : super(TokenStore());

  final List<Map<String, dynamic>> rows;
  String? asked;

  @override
  Future<Paged> page(String path, {Map<String, dynamic>? query}) async {
    asked = path;
    return Paged(items: rows, page: 1, limit: 24, total: rows.length);
  }
}

Map<String, dynamic> slip(String month, num net, {num adj = 0}) => {
      'id': month, 'month': month, 'fixedSalary': 30000, 'calcDays': 31, 'payableDays': 29.5, 'unpaidLeaveDays': 1.5, 'adjustments': adj,
      'adjustmentNote': adj == 0 ? null : 'Festival bonus', 'netPayable': net, 'status': 'finalized', 'finalizedAt': '2026-12-02T05:00:00.000Z',
    };

Future<_Api> open(WidgetTester tester, List<Map<String, dynamic>> rows) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _Api(rows);
  await tester.pumpWidget(ProviderScope(overrides: [apiClientProvider.overrideWithValue(api)], child: MaterialApp(theme: ecoTheme(), home: const PayslipsScreen())));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  test('month labels', () {
    expect(monthLabel('2026-12'), 'Dec 2026');
    expect(monthLabel('2026-01-15'), 'Jan 2026');
    expect(monthLabel('oops'), 'oops');
  });

  testWidgets('the newest month is on top, and a payslip opens with its breakdown', (tester) async {
    final api = await open(tester, [slip('2026-10', 28000), slip('2026-12', 29500, adj: 1000), slip('2026-11', 29000)]);
    expect(api.asked, '/v1/payroll');
    expect(find.text('Net pay · Dec 2026'), findsOneWidget);
    expect(find.text('29.5 paid days of 31'), findsOneWidget);
    await tester.tap(find.text('Nov 2026'));
    await tester.pumpAndSettle();
    expect(find.text('Payslip · Nov 2026'), findsOneWidget);
    expect(find.text('Unpaid leave days'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an addition and its note are shown; no payslips shows an explanation', (tester) async {
    await open(tester, [slip('2026-12', 30500, adj: 1000)]);
    await tester.tap(find.text('Dec 2026').last);
    await tester.pumpAndSettle();
    expect(find.text('Addition'), findsOneWidget);
    expect(find.text('Festival bonus'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await open(tester, []);
    expect(find.text('No payslips yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
