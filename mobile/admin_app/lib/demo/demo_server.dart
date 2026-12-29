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

const _companies = [
  {'id': 'c1', 'name': 'Eco Sor (demo)', 'status': 'active', 'industry': 'marketing', 'logo': ''},
  {'id': 'c2', 'name': 'Shree Power (demo)', 'status': 'active', 'industry': 'marketing', 'logo': ''},
];

const _permissions = {
  'users.manage': 'Create and disable staff logins', 'dashboard.view': 'Open the dashboard for your role', 'reports.view': 'Open operational reports', 'reports.export': 'Export reports to CSV',
  'distributors.view': 'See distributors', 'distributors.manage': 'Add, edit and assign distributors', 'visits.view': 'See sales visits', 'visits.assign': 'Assign and reschedule sales visits',
  'visits.checkin': 'GPS check-in to an assigned visit', 'calls.log': 'Log distributor calls', 'followups.manage': 'Create and complete follow-ups', 'targets.view': 'See monthly sales targets and order progress',
  'products.view': 'See active products', 'purchases.view': 'See purchase requests', 'purchases.create': 'Create and submit purchase requests', 'purchases.approve': 'Approve or reject requests',
  'payments.verify': 'Verify or reject payments', 'logistics.view': 'See shipments of approved orders', 'logistics.manage': 'Dispatch, deliver, reject, transfer and cancel shipments',
  'complaints.view': 'See complaints', 'complaints.assign': 'Assign engineers to complaints', 'complaints.close': "Close a complaint with the customer's rating and OTP", 'customers.manage': 'Manage customers and their products',
  'attendance.own': 'Check in/out and see own attendance', 'attendance.view': "See everyone's attendance", 'leaves.apply': 'Apply for leave', 'leaves.approve': 'Approve or reject leave', 'expenses.submit': 'Submit expenses',
  'expenses.approve': 'Approve, reject and reimburse expenses', 'holidays.manage': 'Maintain the holiday calendar', 'employees.manage': 'Manage employee records', 'payroll.manage': 'Generate, approve and finalize payroll',
};
const _common = ['attendance.own', 'expenses.submit', 'leaves.apply', 'dashboard.view'];

Map<String, dynamic> _role(String id, String code, String name, String? parent, int members, List<String> grants, {bool system = true, String about = ''}) => {
      'id': id, 'code': code, 'name': name, 'description': about, 'isSystem': system, 'isActive': true, 'parentRoleId': parent, 'memberCount': members, 'permissions': grants, 'staff': true,
    };

List<Map<String, dynamic>> _demoRoles() => [
      _role('r0', 'admin', 'Admin', null, 1, [..._permissions.keys]),
      _role('r1', 'sales_manager', 'Sales Manager', 'r0', 1, [..._common, 'distributors.view', 'distributors.manage', 'visits.view', 'visits.assign', 'followups.manage', 'targets.view', 'purchases.view', 'reports.view'], about: 'Runs the sales team'),
      _role('r2', 'field_sales', 'Field Sales', 'r1', 3, [..._common, 'distributors.view', 'visits.view', 'visits.checkin', 'followups.manage', 'calls.log', 'purchases.view', 'purchases.create', 'products.view']),
      _role('r3', 'tele_sales', 'Tele Sales', 'r1', 1, [..._common, 'distributors.view', 'calls.log', 'followups.manage']),
      _role('r4', 'support_manager', 'Support Manager', 'r0', 1, [..._common, 'complaints.view', 'complaints.assign', 'complaints.close', 'customers.manage']),
      _role('r5', 'field_support', 'Field Support', 'r4', 2, [..._common, 'complaints.view', 'complaints.close']),
      _role('r6', 'accounts', 'Accounts', 'r0', 0, [..._common, 'purchases.view', 'payments.verify', 'payroll.manage'], system: false, about: 'Checks payments and prepares salaries'),
    ];

Map<String, dynamic> _admin(String email, [String companyId = 'c1']) => {
      'id': 'adm1', 'name': 'Demo Admin', 'email': email, 'role': 'super_admin',
      'companies': _companies,
      'company': {
        ..._companies.firstWhere((c) => c['id'] == companyId),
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

const _leadStatuses = ['pending', 'converted', 'pending', 'rejected'];

/// A lead in the state it has after a visit: checked in and out, completed with photos, and reviewed.
Map<String, dynamic> _lead(int i, List<String> statuses) {
  final full = _row(i, statuses);
  // Only what a lead has on the server.
  final row = <String, dynamic>{
    for (final k in ['_id', 'status', 'contact', 'location', 'createdAt']) k: full[k],
    'name': _firms[i % 8], 'assignedAgentName': _people[(i + 1) % 8], 'capturedByName': _people[(i + 1) % 8], 'interest': i.isEven ? 'Interested' : 'Follow-up Required', 'notes': 'Wants the price list for inverters and batteries.',
  };
  if (i % 4 == 3) return row;
  final day = '${row['createdAt']}'.substring(0, 10);
  final at = {'lat': 27.49 + (i % 8) * 0.02, 'lng': 77.67 + (i % 8) * 0.02, 'accuracy': 12};
  final done = i.isOdd;
  return {
    ...row,
    'visit': {'checkedInAt': '${day}T06:10:00.000Z', 'checkedOutAt': done ? '${day}T06:48:00.000Z' : null, 'agentId': 'd2', 'agentName': _people[(i + 1) % 8], 'checkInLocation': at, 'checkOutLocation': done ? at : null, 'distanceFromShopM': 40 + i * 60, 'otpVerifiedAt': done ? '${day}T06:40:00.000Z' : null},
    'review': {'requestedAt': '${day}T06:30:00.000Z', 'requestedByName': _people[(i + 1) % 8], 'phone': '9876543210', 'rating': done ? 4 : null, 'comment': done ? 'Explained everything clearly and came on time.' : '', 'reviewedAt': done ? '${day}T06:40:00.000Z' : null, 'otpVerified': true},
    if (done) 'completion': {'completedAt': '${day}T06:47:00.000Z', 'byName': _people[(i + 1) % 8], 'byCode': 'AG-10${i + 1}', 'location': at, 'images': const <String>[], 'note': 'Shop board and counter checked. Owner wants a demo next week.'},
  };
}

/// The in-memory server. Reads return sample records; writes are accepted and not kept, except roles.
http.Client demoClient() {
  final roles = _demoRoles();
  var companyId = 'c1';
  return MockClient((req) async {
      http.Response json(Object? body, [int code = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), code, headers: {'content-type': 'application/json'});
      final path = req.url.path.replaceFirst(RegExp(r'^/api'), '');
      if (path == '/auth/login') {
        final body = jsonDecode(req.body) as Map;
        return json({'success': true, 'data': {'token': 'demo-token', 'admin': _admin('${body['email'] ?? 'demo@example.test'}')}});
      }
      if (path == '/auth/me') return json({'success': true, 'data': _admin('demo@example.test', companyId)});
      if (path == '/auth/switch-company') {
        companyId = '${(jsonDecode(req.body) as Map)['companyId']}';
        return json({'success': true, 'data': {'token': 'demo-token', 'admin': _admin('demo@example.test', companyId)}});
      }
      if (req.method != 'GET' && path != '/v1/roles/reporting-line' && path.startsWith('/v1/roles')) {
        final body = req.body.isEmpty ? <String, dynamic>{} : Map<String, dynamic>.from(jsonDecode(req.body) as Map);
        final parts = path.split('/');
        final role = parts.length > 3 ? roles.where((r) => r['id'] == parts[3]).firstOrNull : null;
        if (req.method == 'POST' && parts.length == 3) {
          final from = roles.where((r) => r['id'] == body['copyFromRoleId']).firstOrNull;
          roles.add(_role('r${roles.length + 10}', 'custom_${roles.length}', '${body['name']}', body['parentRoleId'] as String?, 0, [...?(from?['permissions'] as List?)?.cast<String>(), if (from == null) ..._common], system: false, about: '${body['description'] ?? ''}'));
        } else if (req.method == 'PATCH') {
          role?.addAll(body);
        } else if (req.method == 'PUT') {
          role?['permissions'] = body['permissions'];
        } else if (req.method == 'DELETE') {
          if ((role?['memberCount'] as num? ?? 0) > 0) return json({'message': '${role?['name']} is still assigned to ${role?['memberCount']} account(s). Move them to another role first.'}, 400);
          roles.remove(role);
        }
        return json({'success': true, 'data': role ?? <String, dynamic>{}});
      }
      if (req.method != 'GET') return json({'success': true, 'data': <String, dynamic>{}});
      Map<String, dynamic> paged(List<Map<String, dynamic>> rows) => {'success': true, 'data': rows, 'meta': {'page': 1, 'limit': 25, 'total': rows.length}};

      if (path == '/v1/dashboard/admin') {
        return json({'data': {'employees': 24, 'presentToday': 18, 'visitsToday': 21, 'distributors': 86, 'customers': 412, 'pendingLeaves': 3, 'complaints': {'open': 9, 'closed': 64}, 'purchaseRequests': {'submitted': 7, 'approved': 31}, 'trend': [
          {'month': '2026-07', 'requests': 12}, {'month': '2026-08', 'requests': 18}, {'month': '2026-09', 'requests': 15}, {'month': '2026-10', 'requests': 24}, {'month': '2026-11', 'requests': 29}, {'month': '2026-12', 'requests': 34},
        ], 'topDistributors': [{'firmName': 'Sharma Traders', 'units': 120}, {'firmName': 'Gupta Electricals', 'units': 96}, {'firmName': 'Radhe Power House', 'units': 74}]}});
      }
      if (path == '/v1/dashboard/orders') {
        const months = [('2026-07', 12, 9), ('2026-08', 18, 14), ('2026-09', 15, 13), ('2026-10', 24, 19), ('2026-11', 29, 25), ('2026-12', 34, 22)];
        return json({'data': {
          'requestsByStatus': {'draft': 2, 'submitted': 7, 'under_review': 3, 'correction_required': 2, 'approved': 31, 'processed': 78, 'rejected': 6, 'cancelled': 3}, 'totalUnits': 1284,
          'payments': {'verifiedCount': 102, 'pendingCount': 8, 'rejectedCount': 5, 'verifiedAmount': 4840500, 'pendingAmount': 312000},
          'trend': [for (final m in months) {'month': m.$1, 'requests': m.$2, 'verifiedPayments': m.$3}],
          'paymentsByMethod': [{'key': 'upi', 'n': 61, 'amount': 2240000}, {'key': 'bank_transfer', 'n': 38, 'amount': 2690000}, {'key': 'cheque', 'n': 11, 'amount': 222500}],
          'topDistributors': [for (var i = 0; i < 5; i++) {'id': 'd${i + 1}', 'firmName': _firms[i], 'city': _cities[i], 'units': 210 - i * 34, 'requests': 14 - i * 2}],
          'recentRequests': [for (var i = 0; i < 5; i++) {for (final k in ['id', 'requestNo', 'status', 'paymentStatus', 'createdAt', 'distributorName']) k: _row(i, ['submitted', 'approved', 'under_review', 'processed', 'rejected'])[k], 'units': 4 + i * 2}],
        }});
      }
      if (path.endsWith('/leads/stats')) return json({'data': {'total': 240, 'pending': 38, 'approved': 112, 'rejected': 29, 'interested': 140, 'converted': 61, 'capturedLast7Days': 27}});
      if (path.endsWith('/attendance/summary')) {
        return json({'data': {
          'summaryMap': {for (var i = 0; i < 8; i++) 'd${i + 1}': {'daysPresent': 22 - i, 'totalHours': '${176 - i * 8}.0', 'lastAttendanceDate': '2026-12-21'}},
          'todayMap': {for (var i = 0; i < 6; i++) 'd${i + 1}': {'checkedIn': true, 'checkedOut': i > 3, 'checkInTime': '2026-12-22T04:0$i:00.000Z', if (i > 3) ...{'checkOutTime': '2026-12-22T12:3$i:00.000Z', 'totalWorkingMinutes': 480 + i * 7}, 'distanceKm': 8.4 + i * 3.1}},
        }});
      }
      if (path.startsWith('/lead-collection/admin/attendance/agent/')) {
        return json({'data': {'summary': {'totalDaysPresent': 22, 'totalDistanceKm': 318.4}, 'records': [
          for (var i = 0; i < 6; i++)
            {'_id': 's$i', 'date': '2026-12-${21 - i}', 'checkInTime': '2026-12-${21 - i}T04:0$i:00.000Z', 'checkOutTime': '2026-12-${21 - i}T12:3$i:00.000Z', 'totalWorkingMinutes': 480 + i * 7, 'distanceKm': 14.2 + i * 3, 'status': 'present'},
        ]}});
      }
      if (path.endsWith('/tracking/history')) {
        return json({'data': [for (var i = 0; i < 8; i++) {'date': '2026-12-${(21 - i).toString().padLeft(2, '0')}', 'totalKm': [14.2, 22.6, 9.8, 31.4, 18.0, 26.3, 12.1, 20.7][i], 'fixes': 160 + i * 9, 'firstAt': '2026-12-20T04:00:00.000Z', 'lastAt': '2026-12-20T12:30:00.000Z'}]});
      }
      if (path == '/lead-collection/admin/regions') {
        return json({'data': [for (final d in _cities.take(6)) {'state': 'Uttar Pradesh', 'district': d, 'source': 'custom'}, {'state': 'Delhi', 'district': 'New Delhi', 'source': 'builtin'}, {'state': 'Rajasthan', 'district': 'Bharatpur', 'source': 'custom'}]});
      }
      if (path == '/v1/holidays') {
        return json({'data': [for (final h in const [('Christmas', '2026-12-25', false), ('New Year', '2027-01-01', true), ('Republic Day', '2027-01-26', false), ('Holi', '2027-03-22', false)]) {'id': 'h${h.$2}', 'name': h.$1, 'holidayDate': h.$2, 'isOptional': h.$3}]});
      }
      if (path == '/v1/leaves') {
        return json(paged([for (var i = 0; i < 6; i++) _row(i, ['pending', 'approved', 'pending', 'rejected'], extra: {'leaveType': ['casual', 'sick', 'earned'][i % 3], 'reason': ['Family function', 'Fever', 'Going to home town'][i % 3]})]));
      }
      if (RegExp(r'^/v1/leaves/.+/messages$').hasMatch(path)) return json({'data': [{'id': 'm1', 'senderName': 'Pooja Singh', 'message': 'Please share your handover before you go.', 'createdAt': '2026-12-18T06:00:00.000Z'}]});
      if (path == '/v1/attendance') {
        return json(paged([for (var i = 0; i < 8; i++) {'id': 'at$i', 'agentName': _people[i], 'date': '2026-12-21', 'checkInTime': '2026-12-21T04:0$i:00.000Z', 'checkOutTime': i < 3 ? null : '2026-12-21T12:3$i:00.000Z', 'status': i < 3 ? 'checked_in' : 'present', 'formattedWorkingHours': i < 3 ? 'On duty' : '8h ${20 + i}m'}]));
      }
      if (path == '/v1/customer-products') {
        const kinds = [
          {'warrantyStatus': 'pending', 'warrantyState': 'pending', 'warrantyReason': 'bill_review'},
          {'warrantyStatus': 'eligible', 'warrantyState': 'active', 'warrantyDaysLeft': 653, 'warrantyEndDate': '2028-10-12'},
          {'warrantyStatus': 'pending', 'warrantyState': 'pending'},
          {'warrantyStatus': 'eligible', 'warrantyState': 'active', 'warrantyDaysLeft': 12, 'warrantyEndDate': '2027-01-09'},
          {'warrantyStatus': 'eligible', 'warrantyState': 'expired', 'warrantyDaysLeft': 0, 'warrantyEndDate': '2026-10-03'},
          {'warrantyStatus': 'not_eligible', 'warrantyState': 'not_covered', 'warrantyReason': 'claim_window_closed'},
        ];
        final q = req.url.queryParameters;
        return json(paged([
          for (var i = 0; i < kinds.length; i++)
            if ((q['warrantyState'] ?? kinds[i]['warrantyState']) == kinds[i]['warrantyState'] && (q['warrantyReason'] ?? kinds[i]['warrantyReason']) == kinds[i]['warrantyReason'])
              _row(i, ['active'], extra: {'category': i.isEven ? 'inverter' : 'battery', 'purchaseDate': '2026-10-12', ...kinds[i]}),
        ]));
      }
      if (path == '/v1/notifications') {
        const notes = [
          ('lead_created', 'New lead', 'Radhe Power House · by Ravi Kumar', 'lead'),
          ('warranty_bill_submitted', 'Warranty bill to check', 'A customer sent a bill for an inverter.', 'customer_product'),
          ('admin_alert', 'New complaint: C-0121', 'Battery not charging', 'complaint'),
          ('lead_completed', 'Lead completed', 'Gupta Electricals · by Ravi Kumar', 'lead'),
        ];
        return json({
          ...paged([
            for (var i = 0; i < notes.length; i++)
              {'id': 'n$i', 'event': notes[i].$1, 'title': notes[i].$2, 'body': notes[i].$3, 'data': {'entity': notes[i].$4, 'entityId': 'd1'}, 'isRead': i > 1, 'createdAt': '2026-12-2${2 - i ~/ 2}T0${8 - i}:15:00.000Z'},
          ]),
          'unread': 2,
        });
      }
      if (path == '/v1/roles') return json({'data': {'roles': roles, 'catalogue': _permissions}});
      if (path == '/v1/roles/hierarchy') {
        return json({'data': {'roles': roles, 'catalogue': _permissions, 'employees': [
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
        final q = req.url.queryParameters;
        final all = path.endsWith('/leads') ? [for (var i = 0; i < 8; i++) _lead(i, _leadStatuses)] : [for (var i = 0; i < 8; i++) {..._row(i, ['active', 'active', 'active', 'suspended']), 'role': i % 4 == 2 ? 'field_supervisor' : 'field_agent', 'leadCount': 22 - i * 2}];
        final rows = [
          for (final r in all)
            if (['status', 'interest', 'role'].every((k) => q[k] == null || r[k] == q[k]) && jsonEncode([r['name'], r['contact'], r['location'], r['phone']]).toLowerCase().contains((q['search'] ?? '').toLowerCase())) r,
        ];
        return json({'data': {'items': rows, 'total': rows.length}});
      }
      if (RegExp(r'^/lead-collection/admin/leads/d\d+$').hasMatch(path)) return json({'data': _lead(int.parse(path.split('/d').last) - 1, _leadStatuses)});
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
}
