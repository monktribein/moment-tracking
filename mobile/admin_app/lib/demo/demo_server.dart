import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Demo mode: `flutter run --dart-define=DEMO=true`. The app talks to this in-memory server instead of the
/// live API, so every screen shows sample records and nothing is read from or written to the real data.
/// Live builds leave DEMO off and never use this file.
const demoMode = bool.fromEnvironment('DEMO');

const _people = ['Ravi Kumar', 'Neha Gupta', 'Amit Sharma', 'Priya Verma', 'Sanjay Yadav', 'Pooja Singh', 'Vikas Jain', 'Anita Rao'];
const _firms = ['Sharma Traders', 'Gupta Electricals', 'Radhe Power House', 'Jain Battery Mart', 'Shree Ram Sales', 'Verma Solar', 'Kanha Enterprises', 'Om Sai Traders'];
const _cities = ['Mathura', 'Agra', 'Aligarh', 'Hathras', 'Firozabad', 'Etah', 'Bharatpur', 'Delhi'];
const _roles = ['field_sales', 'tele_sales', 'sales_manager', 'field_support', 'support_manager', 'hr', 'logistics', 'field_sales'];
const _products = ['Inverter PS1100', 'Battery 150Ah', 'Inverter PS1500', 'Battery 200Ah', 'Solar Inverter 3kVA', 'Battery 100Ah', 'Inverter PS900', 'Tall Tubular Battery'];

Map<String, dynamic> _admin(String email) => {
      'id': 'adm1', 'name': 'Demo Admin', 'email': email, 'role': 'super_admin',
      'company': {
        'id': 'c1', 'name': 'Eco Sor (demo)', 'industry': 'marketing',
        'modules': ['sales', 'orders', 'service', 'hr', 'field_tracking'],
      },
    };

/// A record with every field the list and detail screens read, varied by [i].
Map<String, dynamic> _row(int i, List<String> statuses, {Map<String, dynamic> extra = const {}}) {
  final n = i % 8;
  final day = 1 + (i * 3) % 27;
  final d = '2026-12-${day.toString().padLeft(2, '0')}';
  return {
    'id': 'd${i + 1}', '_id': 'd${i + 1}', 'requestId': 'r${i + 1}', 'status': statuses[i % statuses.length], 'paymentStatus': statuses[i % statuses.length],
    'name': _people[n], 'firmName': _firms[n], 'employeeName': _people[n], 'agentName': _people[(n + 1) % 8], 'distributorName': _firms[n],
    'customerName': _people[(n + 3) % 8], 'engineerName': _people[(n + 2) % 8], 'assignedName': _people[(n + 4) % 8],
    'title': ['Office closed on Friday', 'New price list from 1 Jan', 'Diwali offer for dealers', 'Service camp in Agra'][i % 4],
    'body': 'Please share this with your team and confirm.',
    'requestNo': 'PR-${(45 + i).toString().padLeft(4, '0')}', 'complaintNo': 'C-${(120 + i).toString().padLeft(4, '0')}',
    'shipmentNo': 'SH-${(30 + i).toString().padLeft(4, '0')}', 'employeeCode': 'EMP${(100 + i)}', 'distributorCode': 'DST${(200 + i)}',
    'role': _roles[n], 'roleName': _roles[n].replaceAll('_', ' '), 'designation': 'Executive', 'department': 'Sales',
    'mobile': '98765${(43210 + i * 37).toString().padLeft(5, '0')}', 'phone': '98765${(43210 + i * 37).toString().padLeft(5, '0')}',
    'city': _cities[n], 'state': 'Uttar Pradesh', 'district': _cities[n], 'distributorCity': _cities[n],
    'amount': 25000 + i * 13500, 'netPayable': 18000 + i * 1200, 'totalAmount': 60000 + i * 9000, 'totalQuantity': 4 + i * 2, 'month': '2026-12',
    'visitDate': d, 'fromDate': d, 'toDate': '2026-12-${(day + 2).clamp(1, 28).toString().padLeft(2, '0')}', 'dueDate': d, 'expenseDate': d,
    'holidayDate': ['2026-12-25', '2027-01-01', '2027-01-26', '2027-03-14'][i % 4], 'createdAt': '2026-12-${day.toString().padLeft(2, '0')}T05:30:00.000Z',
    'isActive': i != 5, 'portalAccess': i.isEven,
    'location': {'city': _cities[n], 'district': _cities[n], 'coordinates': {'lat': 27.49 + n * 0.02, 'lng': 77.67 + n * 0.02}},
    'contact': {'ownerName': _people[n], 'phone': '98765${(43210 + i * 37).toString().padLeft(5, '0')}'},
    'items': [
      {'productName': _products[n], 'quantity': 4, 'productSnapshot': {'name': _products[n], 'model': 'M${n + 1}'}},
      {'productName': _products[(n + 1) % 8], 'quantity': 2 + i, 'productSnapshot': {'name': _products[(n + 1) % 8], 'model': 'M${n + 2}'}},
    ],
    'weeklyOff': ['sunday'], 'counts': {'staff': 4 + i, 'leads': 12 + i},
    'lat': 27.49 + n * 0.02, 'lng': 77.67 + n * 0.02, 'minutesAgo': [2, 4, 9, 18, 35, 90, 3, 12][n], 'productId': 'p${n + 1}',
    'category': ['inverter_not_working', 'battery_not_charging', 'inverter_beeping', 'battery_backup_low'][i % 4], 'productCategory': i.isEven ? 'inverter' : 'battery',
    'model': _products[n], 'serialNo': 'SN${700000 + i * 13}', 'sku': 'SKU-${100 + i}', 'price': 8000 + i * 1500, 'quantity': 3 + i,
    ...extra,
  };
}

List<Map<String, dynamic>> _rows(List<String> statuses, {int count = 8, Map<String, dynamic> extra = const {}}) => [for (var i = 0; i < count; i++) _row(i, statuses, extra: extra)];

/// The in-memory server. Reads return sample records; writes are accepted and not kept.
http.Client demoClient() => MockClient((req) async {
      http.Response json(Object? body, [int code = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), code, headers: {'content-type': 'application/json'});
      final path = req.url.path.replaceFirst(RegExp(r'^/api'), '');
      if (path == '/auth/login') {
        final body = jsonDecode(req.body) as Map;
        return json({'success': true, 'data': {'token': 'demo-token', 'admin': _admin('${body['email'] ?? 'demo@example.test'}')}});
      }
      if (path == '/auth/me') return json({'success': true, 'data': _admin('demo@example.test')});
      if (req.method != 'GET') return json({'success': true, 'data': <String, dynamic>{}});
      Map<String, dynamic> paged(List<Map<String, dynamic>> rows) => {'success': true, 'data': rows, 'meta': {'page': 1, 'limit': 25, 'total': rows.length}};

      if (path == '/v1/dashboard/admin') {
        return json({'data': {'employees': 24, 'presentToday': 18, 'visitsToday': 21, 'distributors': 86, 'customers': 412, 'pendingLeaves': 3, 'complaints': {'open': 9, 'closed': 64}, 'purchaseRequests': {'submitted': 7, 'approved': 31}, 'trend': [
          {'month': '2026-07', 'requests': 12}, {'month': '2026-08', 'requests': 18}, {'month': '2026-09', 'requests': 15}, {'month': '2026-10', 'requests': 24}, {'month': '2026-11', 'requests': 29}, {'month': '2026-12', 'requests': 34},
        ], 'topDistributors': [{'firmName': 'Sharma Traders', 'units': 120}, {'firmName': 'Gupta Electricals', 'units': 96}, {'firmName': 'Radhe Power House', 'units': 74}]}});
      }
      if (path.endsWith('/leads/stats')) return json({'data': {'total': 240, 'pending': 38, 'converted': 61, 'capturedLast7Days': 27}});
      if (path.endsWith('/attendance/summary')) return json({'data': {'summaryMap': {}, 'todayMap': {}}});
      if (path.startsWith('/lead-collection/admin/attendance/agent/')) return json({'data': {'summary': {}, 'records': _rows(['present', 'present', 'absent'])}});
      if (path == '/v1/roles') {
        return json({'data': {'roles': [for (var i = 0; i < 7; i++) {'id': 'r${i + 1}', 'code': _roles[i], 'name': _roles[i].replaceAll('_', ' '), 'permissions': ['leaves.approve']}], 'catalogue': {'leaves.approve': 'Approve leave', 'expenses.approve': 'Approve expenses'}}});
      }
      if (path == '/v1/roles/hierarchy') {
        return json({'data': {'roles': [
          {'id': 'r1', 'name': 'Sales Manager', 'parentRoleId': null, 'memberCount': 2},
          {'id': 'r2', 'name': 'Field Sales', 'parentRoleId': 'r1', 'memberCount': 3},
          {'id': 'r3', 'name': 'Tele Sales', 'parentRoleId': 'r1', 'memberCount': 2},
          {'id': 'r4', 'name': 'Support Manager', 'parentRoleId': null, 'memberCount': 1},
          {'id': 'r5', 'name': 'Field Support', 'parentRoleId': 'r4', 'memberCount': 2},
        ], 'employees': [
          for (var i = 0; i < 8; i++) {'id': 'e${i + 1}', 'name': _people[i], 'roleId': 'r${[1, 2, 2, 3, 4, 5, 5, 2][i]}', 'managerId': [null, 'e1', 'e1', 'e1', null, 'e5', 'e5', 'e1'][i], 'isActive': true, 'employeeCode': 'EMP${100 + i}'},
        ]}});
      }
      if (path.startsWith('/v1/reports/')) return json({'data': {'rows': _rows(['pending', 'approved', 'closed']), 'total': 8, 'summary': {'total': 8}}});
      if (path == '/v1/performance/weekly') {
        return json({'data': {'from': '2026-12-15', 'to': '2026-12-21', 'threshold': 50, 'lowCount': 2, 'noTargetCount': 1, 'rows': [
          for (var i = 0; i < 6; i++)
            {'employeeId': 'e${i + 1}', 'employeeName': _people[i], 'roleName': 'Field Sales', 'role': 'field_sales', 'pct': i == 5 ? null : [92, 74, 30, 55, 41, null][i], 'low': i == 2 || i == 4, 'hasTarget': i != 5,
             'metrics': ['visits', 'calls'], 'monthlyTarget': {'visits': 20}, 'results': [{'metric': 'visits', 'target': 20, 'actual': [18, 14, 6, 11, 8, 0][i], 'pct': [90, 70, 30, 55, 40, 0][i]}],
             'process': {'daysPresent': 4 + i % 2, 'visitsDone': 6 + i, 'calls': 9 + i * 2, 'leaveDays': i % 2}},
        ]}});
      }
      if (path == '/v1/settings/payroll') return json({'data': {'calcDaysMode': 'calendar', 'halfDayEnabled': true}});
      if (path == '/v1/sales/targets') {
        return json({'data': {'month': '2026-12', 'orders': [], 'rows': [for (var i = 0; i < 6; i++) {'employeeName': _people[i], 'targetUnits': 40 + i * 5, 'actualUnits': 12 + i * 6}]}});
      }
      if (path == '/lead-collection/admin/leads' || path == '/lead-collection/admin/users') {
        final rows = _rows(['pending', 'converted', 'pending', 'rejected']);
        return json({'data': {'items': rows, 'total': rows.length}});
      }
      if (path == '/v1/logistics/awaiting') return json({'data': [for (var i = 0; i < 3; i++) {'id': 'q${i + 1}', 'requestNo': 'PR-${(50 + i).toString().padLeft(4, '0')}', 'distributorName': _firms[i], 'approvedAt': '2026-12-${18 + i}T06:00:00.000Z'}]});
      if (path == '/v1/logistics/staff') return json({'data': [for (var i = 0; i < 3; i++) {'id': 'l${i + 1}', 'name': _people[i + 2], 'roleName': 'Logistics', 'openShipments': i}]});
      if (path.endsWith('/live') || path.endsWith('/tracking/live')) return json(paged(_rows(['live'])));

      final statuses = path.contains('complaint')
          ? ['open', 'assigned', 'in_progress', 'resolved', 'closed']
          : path.contains('shipment')
              ? ['pending', 'dispatched', 'delivered', 'rejected']
              : path.contains('purchase') || path.contains('payment')
                  ? ['submitted', 'approved', 'under_review', 'processed', 'rejected']
                  : path.contains('leave') || path.contains('expense') || path.contains('correction')
                      ? ['pending', 'approved', 'rejected']
                      : path.contains('visit')
                          ? ['scheduled', 'checked_in', 'report_submitted']
                          : path.contains('payroll')
                              ? ['draft', 'processed', 'paid']
                              : ['active', 'active', 'active', 'inactive'];
      // A single record: /something/d1
      if (RegExp(r'/d\d+$').hasMatch(path)) return json({'data': _row(int.parse(path.split('/d').last) - 1, statuses)});
      return json(paged(_rows(statuses)));
    });
