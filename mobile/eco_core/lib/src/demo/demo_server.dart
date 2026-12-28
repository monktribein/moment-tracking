import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Demo mode: `flutter run --dart-define=DEMO=true`. The apps talk to this in-memory server instead of the
/// live API, so every screen shows sample records and nothing is read from or written to the real data.
/// Live builds leave DEMO off and never use this file.
const ecoDemo = bool.fromEnvironment('DEMO');

/// Demo sign-in: the mobile number picks the role, any password works.
/// 9000000001 field sales, ...02 tele sales, ...03 sales manager, ...04 field support, ...05 support manager,
/// ...06 HR, ...07 logistics, ...08 accounts (a role the Super Admin added), ...10 customer. Anything else signs in as field sales.
const demoLogins = {
  '9000000001': 'field_sales', '9000000002': 'tele_sales', '9000000003': 'sales_manager', '9000000004': 'field_support',
  '9000000005': 'support_manager', '9000000006': 'hr', '9000000007': 'logistics', '9000000008': 'accounts', '9000000010': 'customer',
};

const _people = ['Ravi Kumar', 'Neha Gupta', 'Amit Sharma', 'Priya Verma', 'Sanjay Yadav', 'Pooja Singh', 'Vikas Jain', 'Anita Rao'];
const _firms = ['Sharma Traders', 'Gupta Electricals', 'Radhe Power House', 'Jain Battery Mart', 'Shree Ram Sales', 'Verma Solar', 'Kanha Enterprises', 'Om Sai Traders'];
const _cities = ['Mathura', 'Agra', 'Aligarh', 'Hathras', 'Firozabad', 'Etah', 'Bharatpur', 'Delhi'];
const _products = [
  ('Inverter PS900', 'PS900', 'inverter'), ('Inverter PS1100', 'PS1100', 'inverter'), ('Inverter PS1500', 'PS1500', 'inverter'), ('Solar Inverter 3kVA', 'SI3000', 'inverter'),
  ('Tall Tubular Battery 100Ah', 'TT100', 'battery'), ('Tall Tubular Battery 150Ah', 'TT150', 'battery'), ('Tall Tubular Battery 200Ah', 'TT200', 'battery'), ('Solar Battery 12V 150Ah', 'SB150', 'battery'),
];
const _common = ['attendance.own', 'expenses.submit', 'leaves.apply', 'notifications.view', 'dashboard.view'];

/// What each role may do: the server's own defaults, so demo mode shows the same buttons.
const _grants = {
  'sales_manager': ['products.view', 'distributors.view', 'distributors.manage', 'visits.view', 'visits.assign', 'followups.manage', 'calls.log', 'leads.view', 'leads.create', 'leads.assign', 'targets.view', 'targets.manage', 'complaints.raise', 'purchases.view', 'purchases.create', 'purchases.review', 'reports.view', 'reports.export', 'expenses.approve', 'leaves.approve', 'attendance.view'],
  'tele_sales': ['products.view', 'distributors.view', 'distributors.manage', 'calls.log', 'followups.manage', 'visits.view', 'leads.view', 'leads.create', 'leads.assign', 'targets.view', 'complaints.raise', 'purchases.view', 'purchases.create'],
  'field_sales': ['products.view', 'distributors.view', 'visits.view', 'visits.checkin', 'visits.report', 'followups.manage', 'calls.log', 'leads.view', 'leads.create', 'targets.view', 'purchases.view', 'purchases.create'],
  'support_manager': ['complaints.view', 'complaints.assign', 'complaints.close', 'complaints.raise', 'customers.manage', 'leads.view', 'reports.view', 'reports.export', 'expenses.approve', 'leaves.approve', 'attendance.view'],
  'field_support': ['complaints.view', 'complaints.service', 'complaints.close'],
  'logistics': ['logistics.view', 'logistics.manage', 'purchases.view', 'products.view', 'distributors.view', 'reports.view'],
  'hr': ['employees.manage', 'users.manage', 'attendance.view', 'attendance.correct', 'expenses.approve', 'leaves.approve', 'holidays.manage', 'payroll.manage', 'reports.view', 'reports.export'],
  // A role the Super Admin added.
  'accounts': ['payments.verify', 'purchases.view', 'purchases.process', 'expenses.approve', 'reports.view'],
};

String _d(int day) => '2026-12-${day.clamp(1, 28).toString().padLeft(2, '0')}';
String _t(int day, [int hour = 10]) => '${_d(day)}T${hour.toString().padLeft(2, '0')}:15:00.000Z';

Map<String, dynamic> _user(String role) => {
      'id': 'u-$role', 'name': role == 'customer' ? 'Mohan Lal' : _people[role.hashCode.abs() % 8], 'phone': role == 'customer' ? '9000000010' : '9000000001', 'email': 'demo@example.test', 'role': role,
      'employeeId': role == 'customer' ? null : 'e1', 'customerId': role == 'customer' ? 'cu1' : null, 'industry': 'marketing',
      'company': {'name': 'Eco Sor (demo)', 'industry': 'marketing'}, 'permissions': role == 'customer' ? ['complaints.view', 'complaints.create', 'customers.self', 'notifications.view'] : [..._common, ...?_grants[role]], 'modules': ['sales', 'orders', 'service', 'hr', 'field_tracking'],
      'features': [if (role == 'customer') 'visit_reviews'],
    };

Map<String, dynamic> _order(int i) {
  const states = [('submitted', 'pending'), ('approved', 'verified'), ('processed', 'verified'), ('under_review', 'pending'), ('rejected', 'pending'), ('correction_required', 'pending')];
  final s = states[i % states.length];
  final p = _products[i % 8];
  final q = _products[(i + 3) % 8];
  return {
    'id': 'o${i + 1}', 'requestNo': 'PR-${(1040 + i).toString().padLeft(4, '0')}', 'status': s.$1, 'paymentStatus': s.$2, 'createdAt': _t(20 - i * 2), 'version': 1,
    'distributorName': _firms[i % 8], 'distributorId': 'd${i % 8 + 1}', 'itemCount': 2, 'totalQuantity': 8 + i, 'remarks': 'Deliver before Friday please.',
    if (s.$1 == 'rejected' || s.$1 == 'correction_required') 'rejectionReason': 'Payment proof was not clear. Please send it again.',
    'items': [
      {'productId': 'p${i % 8 + 1}', 'productSnapshot': {'name': p.$1, 'model': p.$2, 'sku': 'SKU-${100 + i}'}, 'quantity': 6 + i},
      {'productId': 'p${(i + 3) % 8 + 1}', 'productSnapshot': {'name': q.$1, 'model': q.$2, 'sku': 'SKU-${103 + i}'}, 'quantity': 2},
    ],
    'payment': {'status': s.$2 == 'verified' ? 'verified' : 'pending', 'amount': 18000 + i * 6500, 'method': 'upi', 'utrRaw': 'UTR${640000 + i * 17}', 'paymentDate': _d(21 - i * 2)},
  };
}

Map<String, dynamic> _shipment(int i) {
  const st = ['pending', 'dispatched', 'delivered', 'rejected', 'dispatched', 'pending'];
  final status = st[i % st.length];
  return {
    'id': 's${i + 1}', 'shipmentNo': 'SH-${(30 + i).toString().padLeft(4, '0')}', 'requestNo': 'PR-${(1040 + i).toString().padLeft(4, '0')}', 'status': status,
    'distributorName': _firms[i % 8], 'distributorCity': _cities[i % 8], 'distributorMobile': '98765${(43210 + i * 37).toString().padLeft(5, '0')}', 'distributorAddress': '${12 + i} Civil Lines, ${_cities[i % 8]}',
    'distributorContact': _people[(i + 2) % 8], 'itemCount': 2, 'totalQuantity': 8 + i, 'assignedName': 'Amit Sharma', 'expectedDate': _d(24 + i % 3),
    if (status != 'pending') ...{'transporter': 'VRL Logistics', 'trackingNo': 'LR${77000 + i}', 'vehicleNo': 'UP80 AB ${1200 + i}', 'driverName': 'Ramesh', 'driverPhone': '9876500099'},
    if (status == 'delivered') ...{'receivedBy': 'Suresh Jain', 'deliveredAt': _t(22)},
    if (status == 'rejected') 'rejectReason': 'Boxes were damaged',
    'items': [
      {'productSnapshot': {'name': _products[i % 8].$1, 'model': _products[i % 8].$2}, 'quantity': 6 + i},
      {'productSnapshot': {'name': _products[(i + 3) % 8].$1, 'model': _products[(i + 3) % 8].$2}, 'quantity': 2},
    ],
    'logs': [
      {'toStatus': 'pending', 'action': 'created', 'at': _t(18), 'actorName': 'Admin'},
      if (status != 'pending') {'toStatus': 'dispatched', 'action': 'dispatched', 'at': _t(20), 'actorName': 'Amit Sharma'},
    ],
  };
}

Map<String, dynamic> _complaint(int i) {
  const st = ['open', 'assigned', 'in_progress', 'resolved', 'closed', 'closed', 'reopened', 'assigned'];
  final status = st[i % st.length];
  final prod = _products[(i * 2) % 8];
  return {
    'id': 'c${i + 1}', 'complaintNo': 'C-${(101 + i).toString().padLeft(4, '0')}', 'status': status, 'category': i.isEven ? 'inverter_not_working' : 'battery_not_charging',
    'productCategory': prod.$3, 'model': prod.$2, 'serialNo': 'SN${700000 + i * 13}', 'description': 'It switches off after a few minutes of power cut.',
    'customerName': ['Mohan Lal', 'Sita Devi', 'Rakesh Gupta', 'Anjali Verma', 'Dinesh Kumar', 'Meena Sharma', 'Harish Goyal', 'Kavita Rao'][i % 8], 'customerMobile': '98765${(10010 + i * 31).toString().padLeft(5, '0')}',
    'serviceAddress': '${5 + i} Gandhi Nagar, ${_cities[i % 8]}', 'city': _cities[i % 8], 'pin': '28100${i % 9}', 'state': 'Uttar Pradesh', 'warrantyStatus': i % 3 == 2 ? 'pending' : 'eligible',
    ...const [{'warrantyState': 'active', 'warrantyDaysLeft': 120, 'warrantyEndDate': '2027-04-27'}, {'warrantyState': 'expired', 'warrantyDaysLeft': 0, 'warrantyEndDate': '2026-10-03'}, {'warrantyState': 'pending'}][i % 3],
    'engineerName': status == 'open' ? null : 'Ravi Kumar', 'engineerMobile': status == 'open' ? null : '9876500033', 'assignedName': status == 'open' ? null : 'Ravi Kumar',
    'createdAt': _t(21 - i * 2), 'scheduledDate': _d(22 + i % 3), 'assignmentNote': status == 'open' ? null : 'Call before reaching. Shop is next to the bus stand.', 'awaitingRating': status == 'resolved', 'closedAt': status == 'closed' ? _t(20) : null,
    if (status == 'closed') ...{'feedbackRating': 5, 'feedbackComment': 'Quick and polite service.'},
    'timeline': [
      {'type': 'created', 'at': _t(21 - i * 2)},
      if (status != 'open') {'type': 'assigned', 'at': _t(21 - i * 2, 12), 'engineer': 'Ravi Kumar', 'scheduledDate': _d(22 + i % 3), 'reason': 'Call before reaching. Shop is next to the bus stand.'},
      if (['in_progress', 'resolved', 'closed'].contains(status)) {'type': 'engineer_check_in', 'at': _t(22 - i, 9), 'engineer': 'Ravi Kumar'},
      if (['resolved', 'closed'].contains(status)) {'type': 'service_report', 'at': _t(22 - i, 11), 'engineer': 'Ravi Kumar'},
    ],
    'report': ['resolved', 'closed'].contains(status) ? {'diagnosis': 'Loose battery terminal', 'actionTaken': 'Tightened and tested', 'furtherAction': 'None'} : null,
  };
}

/// The in-memory server for both employee and customer apps.
class DemoAdapter implements HttpClientAdapter {
  final _read = <String>{};

  /// Visits to review, by id. The demo OTP is 123456. v3 was reviewed through the WhatsApp link (no OTP).
  final _visits = <String, Map<String, dynamic>>{
    'v1': {'id': 'v1', 'shopName': 'Radhe Guest House', 'agentName': 'Rakesh Meena', 'visitedAt': '2026-12-22T09:40:00.000Z', 'minutes': 24, 'status': 'waiting', 'phoneMasked': '98••••3210', 'otpVerified': false},
    'v2': {'id': 'v2', 'shopName': 'Sharma Electric', 'agentName': 'Rakesh Meena', 'visitedAt': '2026-12-21T06:15:00.000Z', 'minutes': 18, 'status': 'waiting', 'phoneMasked': '91••••5612', 'otpVerified': false},
    'v3': {'id': 'v3', 'shopName': 'Hotel Sagar', 'agentName': 'Imran Khan', 'visitedAt': '2026-12-19T11:00:00.000Z', 'minutes': 31, 'status': 'done', 'phoneMasked': '99••••4488', 'rating': 5, 'comment': 'Agent was polite and explained everything.', 'reviewedAt': '2026-12-19T12:10:00.000Z', 'otpVerified': false},
  };

  @override
  void close({bool force = false}) {}

  ResponseBody _json(Object? body, [int code = 200]) => ResponseBody.fromString(jsonEncode(body), code, headers: {
        Headers.contentTypeHeader: ['application/json'],
      });

  Map<String, dynamic> _paged(List<Map<String, dynamic>> rows, Map<String, dynamic> q, [Map<String, dynamic> extra = const {}]) {
    final limit = int.tryParse('${q['limit'] ?? ''}') ?? rows.length;
    final page = int.tryParse('${q['page'] ?? ''}') ?? 1;
    return {'success': true, 'data': rows.skip((page - 1) * limit).take(limit).toList(), 'meta': {'page': page, 'limit': limit, 'total': rows.length}, ...extra};
  }

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.path.replaceFirst(RegExp(r'^/api'), '');
    final q = options.queryParameters;
    final auth = '${options.headers['Authorization'] ?? ''}';
    final role = auth.startsWith('Bearer demo-') ? auth.substring(12) : 'field_sales';
    var body = options.data;
    if (body is String) {
      try {
        body = jsonDecode(body);
      } catch (_) {}
    }

    if (path == '/v1/auth/login') {
      final id = '${(body is Map ? body['identifier'] : '') ?? ''}'.trim();
      final r = demoLogins[id] ?? 'field_sales';
      return _json({'success': true, 'data': {'token': 'demo-$r', 'user': _user(r)}});
    }
    if (path == '/v1/auth/me') return _json({'success': true, 'data': _user(role)});
    if (path.startsWith('/v1/visit-reviews')) {
      final parts = path.split('/');
      final row = parts.length > 3 ? _visits[parts[3]] : null;
      if (parts.length == 3) return _json(_paged(_visits.values.toList(), q));
      if (row == null) return _json({'success': false, 'message': 'Visit not found.'}, 404);
      if (parts.length == 4) return _json({'success': true, 'data': row});
      if (parts[4] == 'send-otp') return _json({'success': true, 'data': {'sent': true, 'resendAfterSeconds': 30, 'phoneMasked': row['phoneMasked']}});
      if (parts[4] == 'submit') {
        final b = body is Map ? body : const {};
        if ('${b['otp']}' != '123456') return _json({'success': false, 'message': 'That OTP is not correct. Please try again.'}, 400);
        row
          ..['status'] = 'done'
          ..['rating'] = b['rating']
          ..['comment'] = b['comment'] ?? ''
          ..['reviewedAt'] = DateTime.now().toUtc().toIso8601String()
          ..['otpVerified'] = true;
        return _json({'success': true, 'data': row});
      }
    }
    if (options.method != 'GET') {
      if (RegExp(r'^/v1/(leaves|expenses|payroll|sales/followups|sales/visits|sales/leads|purchase-requests|holidays)/[^/]+(/|$)').hasMatch(path)) _decided[path.split('/').sublist(0, path.startsWith('/v1/sales') ? 5 : 4).join('/')] = _outcome(path, body);
      if (path.startsWith('/v1/notifications/') && path.endsWith('/read')) _read.add(path.split('/')[3]);
      if (path == '/v1/notifications/read-all') _read.addAll(['n1', 'n2', 'n3']);
      if (path == '/v1/uploads') return _json({'success': true, 'data': {'key': 'demo/photo.jpg', 'url': ''}});
      if (path == '/v1/complaints' || path == '/v1/purchase-requests' || path == '/v1/sales/visits') return _json({'success': true, 'data': {'id': 'new1', 'complaintNo': 'C-0199', 'requestNo': 'PR-1099'}});
      return _json({'success': true, 'data': {'ok': true}});
    }

    Object? ok(Object? data) => {'success': true, 'data': data};
    ResponseBody paged(List<Map<String, dynamic>> rows, [Map<String, dynamic> extra = const {}]) => _json(_paged(rows, q, extra));

    // ----- attendance / HR
    if (path == '/v1/attendance/today') {
      return _json(ok({'checkedIn': true, 'checkedOut': false, 'checkInTime': _t(22, 4), 'checkOutTime': null, 'totalWorkingMinutes': 0, 'distanceKm': 12.4, 'date': _d(22), 'onDuty': true}));
    }
    if (path == '/v1/attendance/history') {
      return paged([for (var i = 0; i < 12; i++) {'id': 'a$i', 'date': _d(21 - i), 'status': i % 6 == 5 ? 'absent' : 'present', 'checkInTime': _t(21 - i, 4), 'checkOutTime': _t(21 - i, 12), 'totalWorkingMinutes': 480 - i * 5, 'distanceKm': 10.0 + i}]);
    }
    if (path == '/v1/attendance/tracking') return _json(ok({'consent': {'granted': true}, 'onDuty': false, 'today': {'totalKm': 12.4, 'lastPointAt': _t(22, 9)}}));
    if (_manages(role)) {
      final team = _team(path, q, role);
      if (team != null) return team is ResponseBody ? team : _json(ok(team));
    }
    if (path == '/v1/leaves') {
      const st = ['pending', 'approved', 'rejected', 'approved'];
      return paged([for (var i = 0; i < 4; i++) {'id': 'l$i', 'leaveType': ['casual', 'sick', 'casual', 'earned'][i], 'fromDate': _d(24 + i), 'toDate': _d(24 + i + (i == 1 ? 1 : 0)), 'status': st[i], 'createdAt': _t(18 - i), 'reason': 'Family function', if (i == 2) 'decisionNote': 'Busy week, please plan another day.'}]);
    }
    if (path == '/v1/holidays') return _json(ok([{'id': 'h1', 'name': 'Christmas', 'holidayDate': '2026-12-25'}, {'id': 'h2', 'name': 'New Year', 'holidayDate': '2027-01-01'}, {'id': 'h3', 'name': 'Republic Day', 'holidayDate': '2027-01-26'}]));
    if (path == '/v1/payroll') {
      return paged([for (var i = 0; i < 4; i++) {'id': 'm$i', 'month': '2026-${(11 - i).toString().padLeft(2, '0')}', 'fixedSalary': 30000, 'calcDays': 30, 'payableDays': 29.0 - i % 2, 'unpaidLeaveDays': i % 2, 'adjustments': i == 0 ? 1500 : 0, 'adjustmentNote': i == 0 ? 'Festival bonus' : null, 'netPayable': 29000 - i * 500, 'status': 'finalized', 'finalizedAt': _t(2)}]);
    }
    if (path == '/v1/expenses') {
      const st = ['submitted', 'approved', 'rejected', 'approved'];
      return paged([for (var i = 0; i < 4; i++) {'id': 'x$i', 'category': ['travel', 'food', 'fuel', 'other'][i], 'amount': 450 + i * 320, 'claimedAmount': 450 + i * 320, 'expenseDate': _d(20 - i * 2), 'status': st[i], 'notes': 'Client visit', 'description': 'Client visit', 'createdAt': _t(20 - i * 2)}]);
    }

    // ----- notifications
    if (path == '/v1/notifications') {
      final rows = [
        for (final n in [
          ('n1', 'purchase.approved', 'Order approved', 'PR-1041 is approved and will be sent to logistics.', 21),
          ('n2', 'leave.approved', 'Leave approved', 'Your leave on 25 Dec is approved.', 20),
          ('n3', 'complaint.assigned', 'New service request', 'C-0102 was assigned to you.', 19),
          ('n4', 'announcement', 'Office closed on Friday', 'Holiday on Friday. Plan your visits.', 15),
        ])
          {'id': n.$1, 'event': n.$2, 'title': n.$3, 'body': n.$4, 'isRead': _read.contains(n.$1) || n.$1 == 'n4', 'createdAt': _t(n.$5)},
      ];
      final unread = rows.where((r) => r['isRead'] == false).length;
      return paged(rows, {'unread': unread});
    }

    // ----- sales
    if (path == '/v1/dashboard/tele-sales') return _json(ok({'assignedDistributors': 14, 'visitsToday': 3, 'followupsDueToday': 5, 'overdueFollowups': 2, 'callsToday': 7, 'callsLast7Days': 31, 'myPurchaseRequests': {'submitted': 2, 'approved': 5}}));
    if (path == '/v1/dashboard/sales-manager') {
      return _json(ok({'visitsToday': 9, 'overdueFollowups': 4, 'pendingFollowups': 18, 'callsLast7Days': 112, 'purchaseRequestsToReview': 6, 'assignedDistributors': 62,
        'team': [for (var i = 0; i < 5; i++) {'employeeId': 'e${i + 1}', 'name': _people[i], 'distributors': 10 + i, 'visitsLast7Days': 8 + i * 2, 'overdueFollowups': i % 3}],
        'trend': _trend({'visits': 60, 'requests': 24}), 'upcomingVisits': [for (var i = 0; i < 3; i++) {'id': 'v${i + 1}', 'visitDate': _d(23 + i), 'purpose': 'Collect order', 'distributorName': _firms[i], 'city': _cities[i], 'employeeName': _people[i]}],
        'recentRequests': [for (var i = 0; i < 3; i++) {'id': 'o${i + 1}', 'requestNo': 'PR-${1040 + i}', 'status': _order(i)['status'], 'createdAt': _t(20 - i), 'distributorName': _firms[i], 'units': 8 + i}]}));
    }
    if (path == '/v1/dashboard/support-manager') {
      return _json(ok({'awaitingAssignment': 4, 'reopenedEver': 3, 'closedLast7Days': 21, 'complaints': {'open': 4, 'assigned': 6, 'in_progress': 5, 'closed': 40},
        'engineers': [for (var i = 0; i < 4; i++) {'engineerId': 'g${i + 1}', 'name': _people[i + 2], 'activeJobs': 2 + i, 'reportsLast30Days': 12 + i * 3}],
        'trend': _trend({'received': 22, 'closed': 18}), 'avgHoursToClose': 31.5, 'todaysAssignments': [for (var i = 0; i < 3; i++) {'engineerId': 'g${i + 1}', 'name': _people[i + 2], 'visits': 4, 'completed': 1 + i, 'inProgress': i == 0 ? 1 : 0}],
        'recentComplaints': [for (var i = 0; i < 4; i++) _complaint(i)]}));
    }
    if (path == '/v1/distributors') {
      final text = '${q['search'] ?? ''}'.toLowerCase();
      final rows = [for (var i = 0; i < 8; i++) _distributor(i)].where((r) => '${q['active'] ?? 'true'}' == 'true' && r.values.join(' ').toLowerCase().contains(text)).toList();
      return paged(rows, {'summary': {'total': 62, 'active': 58, 'assigned': 55, 'unassigned': 7}});
    }
    if (RegExp(r'^/v1/distributors/[^/]+$').hasMatch(path)) return _json(ok(_distributor(int.tryParse(path.split('/').last.replaceFirst('d', '')) == null ? 0 : int.parse(path.split('/').last.replaceFirst('d', '')) - 1)));
    if (path == '/v1/products') return paged([for (var i = 0; i < _products.length; i++) {'id': 'p${i + 1}', 'name': _products[i].$1, 'model': _products[i].$2, 'sku': 'SKU-${100 + i}', 'category': _products[i].$3}]);
    if (path == '/v1/purchase-requests') return paged([for (var i = 0; i < 8; i++) _order(i)]);
    if (path.endsWith('/history')) return _json(ok({'statusLog': [{'toStatus': 'submitted', 'at': _t(12)}, {'toStatus': 'under_review', 'at': _t(12, 14)}, {'toStatus': 'approved', 'at': _t(13, 9)}], 'versions': []}));
    if (path.startsWith('/v1/purchase-requests/')) return _json(ok(_order((int.tryParse(path.split('/')[3].replaceFirst('o', '')) ?? 1) - 1)));
    if (path == '/v1/sales/visits') {
      const st = ['scheduled', 'checked_in', 'report_submitted', 'scheduled'];
      return paged([for (var i = 0; i < 6; i++) _visit(i, st[i % st.length])]);
    }
    if (path.startsWith('/v1/sales/visits/')) return _json(ok(_visit(0, 'scheduled')));
    if (path == '/v1/sales/followups') {
      return paged([for (var i = 0; i < 5; i++) {'id': 'f$i', 'distributorName': _firms[i], 'distributorId': 'd${i + 1}', 'dueDate': _d(21 + i), 'status': 'pending', 'notes': 'Call about the new price list', 'contactPerson': _people[i], 'distributorMobile': '98765${(43210 + i * 37).toString().padLeft(5, '0')}'}]);
    }
    if (path == '/v1/sales/call-logs') return paged([for (var i = 0; i < 5; i++) {'id': 'k$i', 'distributorName': _firms[i], 'createdAt': _t(21 - i), 'notes': 'Asked for a callback', 'outcome': 'interested'}]);

    // ----- logistics
    if (path == '/v1/logistics/summary') return _json(ok({'pending': 3, 'dispatched': 4, 'delivered': 18, 'rejected': 1, 'cancelled': 0, 'overdue': 1, 'today': 2, 'deliveredToday': 2}));
    if (path == '/v1/logistics/shipments') {
      final status = q['status'];
      final rows = [for (var i = 0; i < 6; i++) _shipment(i)].where((s) => status == null || s['status'] == status).toList();
      return paged(rows);
    }
    if (path.startsWith('/v1/logistics/shipments/')) return _json(ok(_shipment((int.tryParse(path.split('/')[4].replaceFirst('s', '')) ?? 1) - 1)));

    // ----- service (employee and customer)
    if (path == '/v1/complaints') {
      var rows = [for (var i = 0; i < 8; i++) _complaint(i)];
      final status = q['status'];
      if (status != null) rows = rows.where((c) => c['status'] == status).toList();
      if (q['scheduledDate'] != null) rows = rows.where((c) => c['status'] != 'closed').take(3).toList();
      if (role == 'customer') rows = rows.take(5).toList();
      return paged(rows);
    }
    if (path.startsWith('/v1/complaints/')) return _json(ok(_complaint((int.tryParse(path.split('/')[3].replaceFirst('c', '')) ?? 1) - 1)));

    // ----- customer
    if (path == '/v1/customers/me') {
      return _json(ok({'id': 'cu1', 'name': 'Mohan Lal', 'mobile': '9000000010', 'email': 'mohan@example.test', 'address': '5 Gandhi Nagar', 'city': 'Mathura', 'state': 'Uttar Pradesh', 'pin': '281001', 'mobileVerified': true, 'products': 3, 'openComplaints': 2, 'complaints': 5}));
    }
    if (path == '/v1/customer-products/distributors') return _json(ok([for (var i = 0; i < 4; i++) {'id': 'd${i + 1}', 'firmName': _firms[i], 'city': _cities[i], 'name': _firms[i]}]));
    if (path == '/v1/customer-products') {
      final prods = <Map<String, dynamic>>[
        for (var i = 0; i < 3; i++)
          {'id': 'cp${i + 1}', 'category': _products[i * 2].$3, 'productCategory': _products[i * 2].$3, 'model': _products[i * 2].$2, 'serialNo': 'SN${700100 + i * 11}', 'purchaseDate': '2026-0${i + 4}-1${i + 2}', 'warrantyStatus': ['eligible', 'eligible', 'pending'][i], 'distributorName': _firms[i],
           'product': {'name': _products[i * 2].$1, 'model': _products[i * 2].$2}, 'name': _products[i * 2].$1},
      ];
      for (final p in prods) {
        final active = p['warrantyStatus'] == 'eligible';
        p['warrantyState'] = active ? 'active' : 'pending';
        p['warrantyDaysLeft'] = active ? 120 : null;
        p['warrantyEndDate'] = active ? '2027-04-27' : null;
      }
      final w = q['warranty'] ?? q['warrantyStatus'];
      final state = q['warrantyState'];
      return paged(prods.where((p) => (w == null || p['warrantyStatus'] == w) && (state == null || p['warrantyState'] == state)).toList());
    }

    return _json(ok(<String, dynamic>{}));
  }

  // ----- the work desk of managers, HR and office staff
  /// Decisions made in this demo, by record path, so lists change after a tap.
  final _decided = <String, String>{};

  static bool _manages(String role) => const {'sales_manager', 'support_manager', 'hr', 'accounts', 'tele_sales', 'field_sales'}.contains(role);

  static String _outcome(String path, Object? body) {
    if (body is Map && body['status'] != null) return '${body['status']}';
    return switch (path.split('/').last) {
      'approve' => 'approved', 'reject' => 'rejected', 'reimburse' => 'reimbursed', 'finalize' => 'finalized', 'complete' => path.contains('followups') ? 'done' : 'completed', //
      'cancel' => 'cancelled', 'reschedule' => 'rescheduled', 'process' => 'processed', _ => '',
    };
  }

  String _state(String path, String now) => (_decided[path] ?? '').isEmpty ? now : _decided[path]!;

  static List<Map<String, dynamic>> _trend(Map<String, int> keys) => [
        for (var i = 0; i < 6; i++) {'month': '2026-${(7 + i).toString().padLeft(2, '0')}', for (final k in keys.entries) k.key: k.value + (i * 7 + k.key.length * 3) % (k.value ~/ 2 + 2)},
      ];

  Object? _team(String path, Map<String, dynamic> q, String role) {
    List<Map<String, dynamic>> only(List<Map<String, dynamic>> rows) {
      final s = q['status'];
      final text = '${q['search'] ?? ''}'.toLowerCase();
      return rows.where((r) => (s == null || s == '' || r['status'] == s) && (text.isEmpty || r.values.join(' ').toLowerCase().contains(text))).toList();
    }

    ResponseBody paged(List<Map<String, dynamic>> rows, [Map<String, dynamic> extra = const {}]) => _json(_paged(rows, q, extra));
    final staff = role != 'tele_sales' && role != 'field_sales';
    const designations = ['Field Sales', 'Tele-Sales', 'Field Sales', 'Field Support Engineer', 'Field Support Engineer', 'Tele-Sales', 'Logistics', 'Field Sales'];
    Map<String, dynamic> person(int i) => {
          'id': 'e${i + 2}', 'employeeCode': 'EMP-${(101 + i)}', 'name': _people[i], 'mobile': '98765${(20110 + i * 41).toString().padLeft(5, '0')}', 'email': 'staff${i + 1}@example.test', 'address': '${8 + i} Station Road, ${_cities[i]}', //
          'role': ['field_sales', 'tele_sales', 'field_sales', 'field_support', 'field_support', 'tele_sales', 'logistics', 'field_sales'][i], 'roleName': designations[i], 'designation': i.isEven ? 'Executive' : 'Senior Executive', 'department': i == 3 || i == 4 ? 'Service' : 'Sales',
          'managerId': 'e1', 'managerName': 'Anita Rao', 'joiningDate': '2025-0${i + 1}-15', 'fixedSalary': 24000 + i * 1500, 'weeklyOff': ['sunday'], 'isActive': i != 7,
        };
    if (path == '/v1/leaves' && staff) {
      const st = ['pending', 'pending', 'approved', 'rejected', 'pending', 'approved'];
      return paged(only([
        for (var i = 0; i < 6; i++)
          {'id': 'tl$i', 'employeeId': 'e${i + 2}', 'employeeName': _people[i], 'leaveType': ['casual', 'sick', 'earned', 'casual', 'earned', 'sick'][i], 'fromDate': _d(23 + i % 4), 'toDate': _d(23 + i % 4 + i % 3), 'reason': ['Family function at home', 'Fever, doctor advised rest', 'Going to native place', 'Personal work', 'Sister\'s wedding', 'Medical check-up'][i], 'status': _state('/v1/leaves/tl$i', st[i]), 'createdAt': _t(20 - i), if (i == 3) 'decisionNote': 'Month end, please plan another day.'},
      ]));
    }
    if (path.startsWith('/v1/leaves/') && path.endsWith('/messages')) return path.contains('tl1') ? [{'id': 'm1', 'title': 'Leave message · Anita Rao', 'message': 'Please send the doctor\'s prescription.', 'createdAt': _t(21, 6)}] : <Object>[];
    if (path == '/v1/expenses' && staff) {
      const st = ['submitted', 'submitted', 'approved', 'reimbursed', 'rejected', 'submitted'];
      return paged(only([
        for (var i = 0; i < 6; i++)
          {'id': 'tx$i', 'employeeId': 'e${i + 2}', 'employeeName': _people[i], 'category': ['travel', 'food', 'fuel', 'lodging', 'other', 'fuel'][i], 'claimedAmount': 640 + i * 385, 'amount': 640 + i * 385 - (i == 2 ? 210 : 0), 'remainingAmount': i == 2 ? 210 : 0, if (i == 2) 'approvalReason': 'Fuel is paid up to 60 km', 'expenseDate': _d(21 - i), 'description': ['Bus to Agra and back', 'Lunch with dealer', 'Petrol, 92 km', 'Hotel, one night', 'Printing', 'Petrol, 40 km'][i], 'status': _state('/v1/expenses/tx$i', st[i]), if (i == 4) 'rejectionReason': 'No bill attached', if (i == 3) ...{'reimbursedAt': _t(19), 'reimbursementRef': 'NEFT 88120'}, 'createdAt': _t(21 - i, 12)},
      ]));
    }
    if (path == '/v1/employees') return paged(only([for (var i = 0; i < 8; i++) if (q['active'] == null || '${q['active']}' == '${i != 7}') person(i)]));
    if (path.startsWith('/v1/employees/')) return person((int.tryParse(path.split('/').last.replaceFirst('e', '')) ?? 2) - 2);
    if (path == '/v1/sales/leads/agents') return [for (final i in [0, 1, 2, 5]) person(i)];
    if (path == '/v1/attendance') {
      return paged(only([
        for (var i = 0; i < 7; i++)
          {'id': 'ta$i', 'agentName': _people[i], 'employeeId': 'e${i + 2}', 'employeeCode': 'EMP-${101 + i}', 'date': _d(22), 'checkInTime': i == 5 ? null : '2026-12-22T0${3 + i % 2}:${20 + i}:00.000Z', 'checkOutTime': i < 3 ? '2026-12-22T12:${30 + i}:00.000Z' : null, 'formattedWorkingHours': i < 3 ? '${8 + i % 2}h ${10 + i * 7}m' : null, 'distanceKm': i == 5 ? null : 14.2 + i * 3, 'status': i == 5 ? 'absent' : (i < 3 ? 'checked_out' : 'checked_in')},
      ]));
    }
    if (path == '/v1/attendance/live') {
      return [
        for (var i = 0; i < 5; i++)
          {'attendanceId': 'ta$i', 'employeeId': 'e${i + 2}', 'name': _people[i], 'employeeCode': 'EMP-${101 + i}', 'role': person(i)['role'], 'checkInTime': _t(22, 4), 'lat': i == 4 ? null : 27.4924 - i * 0.06, 'lng': i == 4 ? null : 77.6737 + i * 0.09, 'source': i == 3 ? 'check_in' : 'route', 'minutesAgo': i == 4 ? null : [1, 3, 24, 140][i], 'live': i < 2},
      ];
    }
    if (path.startsWith('/v1/attendance/') && path.endsWith('/route')) {
      return {'employee': {'name': 'Ravi Kumar'}, 'day': {'totalKm': 14.2, 'movingMinutes': 74, 'idleMinutes': 210, 'route': [for (var i = 0; i < 12; i++) {'lat': 27.4924 - i * 0.006, 'lng': 77.6737 + (i % 4) * 0.01 + i * 0.004}], 'visited': [for (final i in [3, 8]) {'lat': 27.4924 - i * 0.006, 'lng': 77.6737 + (i % 4) * 0.01 + i * 0.004, 'minutes': 35}]}};
    }
    if (path == '/v1/payroll' && role == 'hr') {
      const st = ['draft', 'draft', 'approved', 'finalized', 'finalized', 'draft'];
      return paged(only([
        for (var i = 0; i < 6; i++)
          {'id': 'tp$i', 'employeeId': 'e${i + 2}', 'employeeName': _people[i], 'employeeCode': 'EMP-${101 + i}', 'month': i == 4 ? '2026-11' : '2026-12', 'fixedSalary': 24000 + i * 1500, 'calcDays': 31, 'payableDays': 31 - i % 3, 'unpaidLeaveDays': i % 3, 'adjustments': i == 1 ? 1000 : 0, if (i == 1) 'adjustmentNote': 'Target bonus', 'netPayable': ((24000 + i * 1500) * (31 - i % 3) / 31).round() + (i == 1 ? 1000 : 0), 'status': _state('/v1/payroll/tp$i', st[i])},
      ]));
    }
    if (path == '/v1/settings/payroll') return {'calcDaysMode': 'calendar', 'calcDaysFixed': 30, 'halfDayEnabled': true, 'halfDayMinutes': 240, 'absentUnpaid': true, 'paidLeaveTypes': ['casual', 'sick', 'earned']};
    if (path == '/v1/dashboard/hr') {
      return {
        'date': _d(22), 'activeEmployees': 24, 'presentToday': 18, 'onLeaveToday': 2, 'pendingLeaves': 3, 'expensesAwaitingApproval': 3, 'expensesAwaitingReimbursement': 1, 'payroll': {'month': '2026-12', 'byStatus': {'draft': 3}}, 'payrollTotal': 618400, 'expensesApprovedMtd': 18250, 'inactiveEmployees': 1,
        'trend': _trend({'avgPresentPerDay': 16}), 'upcomingHolidays': [{'name': 'Christmas', 'holidayDate': '2026-12-25'}, {'name': 'New Year', 'holidayDate': '2027-01-01'}],
        'recentLeaves': [for (var i = 0; i < 3; i++) {'id': 'tl$i', 'employeeId': 'e${i + 2}', 'employeeName': _people[i], 'leaveType': ['casual', 'sick', 'earned'][i], 'fromDate': _d(23 + i), 'toDate': _d(23 + i + i), 'reason': 'Family function', 'status': i == 2 ? 'approved' : 'pending'}],
        'expensesByCategory': [{'category': 'fuel', 'claims': 9, 'amount': 8420}, {'category': 'travel', 'claims': 6, 'amount': 5160}, {'category': 'food', 'claims': 1, 'amount': 640}],
      };
    }
    if (path == '/v1/dashboard/orders') {
      return {
        'requestsByStatus': {'submitted': 6, 'under_review': 2, 'approved': 14, 'processed': 41, 'rejected': 3}, 'totalUnits': 1284, 'payments': {'verifiedCount': 52, 'pendingCount': 8, 'rejectedCount': 3, 'verifiedAmount': 2840500, 'pendingAmount': 312000},
        'trend': _trend({'requests': 18, 'verifiedPayments': 14}), 'paymentsByMethod': [{'key': 'upi', 'n': 31, 'amount': 1240000}, {'key': 'neft', 'n': 18, 'amount': 1390000}, {'key': 'cheque', 'n': 6, 'amount': 210500}],
        'topDistributors': [for (var i = 0; i < 4; i++) {'id': 'd${i + 1}', 'firmName': _firms[i], 'city': _cities[i], 'units': 210 - i * 34, 'requests': 12 - i * 2}],
      };
    }
    if (path == '/v1/sales/targets') {
      final mine = role != 'sales_manager';
      final rows = [
        for (final i in mine ? [0] : [0, 1, 2, 5])
          {'employeeId': 'e${i + 2}', 'employeeName': _people[i], 'employeeCode': 'EMP-${101 + i}', 'role': person(i)['role'], 'targetUnits': i == 5 ? 0 : 60, 'actualUnits': 22 + i * 21, 'targetAmount': i == 5 ? 0 : 400000, 'actualAmount': 182000 + i * 96000, 'targetVisits': i == 5 ? 0 : 40, 'actualVisits': 28 - i * 4, 'targetLeads': i == 5 ? 0 : 20, 'actualLeads': 9 + i, 'ordersCount': 6 + i, if (i == 0) 'notes': 'Focus on batteries this month.'},
      ];
      num sum(String k) => rows.fold<num>(0, (a, r) => a + (r[k] as num));
      return {
        'month': q['month'] ?? '2026-12', 'rows': rows,
        'summary': {for (final k in ['Units', 'Amount', 'Visits', 'Leads']) ...{'totalTarget$k': sum('target$k'), 'totalActual$k': sum('actual$k')}},
        'orders': [for (var i = 0; i < 4; i++) {'id': 'o${i + 1}', 'requestNo': 'PR-${1040 + i}', 'distributorName': _firms[i], 'units': 8 + i, 'amount': 18000 + i * 6500, 'status': _order(i)['status'], 'createdAt': _t(20 - i * 2)}],
      };
    }
    if (path == '/v1/sales/leads') {
      const st = ['pending', 'approved', 'converted', 'pending', 'rejected', 'pending'];
      final rows = [
        for (var i = 0; i < 6; i++)
          {'id': 'sl$i', 'name': ['Krishna Electronics', 'City Power Point', 'Balaji Inverters', 'New Light House', 'Modern Batteries', 'Ganga Electric'][i], 'contact': {'ownerName': _people[(i + 3) % 8], 'phone': '98123${(40110 + i * 29).toString().padLeft(5, '0')}'}, 'location': {'address': '${20 + i} Main Market', 'city': _cities[i], 'state': 'Uttar Pradesh'}, 'interest': i % 3 == 1 ? 'Follow-up Required' : 'Interested', 'status': _state('/v1/sales/leads/sl$i', st[i]), if (i != 3) 'assignedAgentName': _people[i % 3], 'notes': 'Wants a price list and a demo of PS1500.', 'capturedByName': 'Neha Gupta', 'createdAt': _t(21 - i), 'updatedAt': _t(22 - i), if (i == 2) ...{'complaintNo': 'C-0107', 'complaintStatus': 'assigned', 'serviceEngineerName': 'Priya Verma'}},
      ];
      return paged(only(rows), {'summary': {'total': 48, 'pending': 17, 'unassigned': 4, 'converted': 12}});
    }
    if (path == '/v1/sales/call-logs') {
      return paged([for (var i = 0; i < 6; i++) if (q['direction'] == null || q['direction'] == (i % 3 == 2 ? 'in' : 'out')) {'id': 'k$i', 'distributorId': 'd${i + 1}', 'distributorName': _firms[i], 'employeeName': _people[i % 3], 'direction': i % 3 == 2 ? 'in' : 'out', 'calledAt': _t(22 - i, 6), 'outcome': ['Interested', 'Order expected', 'Call back later'][i % 3], 'notes': 'Asked for the new price list', if (i.isEven) 'nextFollowupDate': _d(26)}]);
    }
    if (path == '/v1/sales/followups' && role == 'sales_manager') {
      return paged(only([for (var i = 0; i < 6; i++) {'id': 'f$i', 'distributorId': 'd${i + 1}', 'distributorName': _firms[i], 'employeeName': _people[i % 3], 'source': ['call', 'visit', 'lead'][i % 3], 'dueDate': _d(18 + i * 2), 'status': _state('/v1/sales/followups/f$i', i == 5 ? 'done' : 'pending'), 'notes': 'Call about the new price list', 'createdAt': _t(12 + i)}]));
    }
    if (path == '/v1/sales/visits' && role == 'sales_manager') {
      const st = ['scheduled', 'checked_in', 'report_submitted', 'completed', 'scheduled', 'cancelled'];
      return paged(only([for (var i = 0; i < 6; i++) {..._visit(i, _state('/v1/sales/visits/v${i + 1}', st[i])), 'employeeName': _people[i % 3], 'priority': 'normal'}]));
    }
    if (path.startsWith('/v1/sales/visits/') && role == 'sales_manager') {
      final i = (int.tryParse(path.split('/')[4].replaceFirst('v', '')) ?? 1) - 1;
      final s = _state('/v1/sales/visits/v${i + 1}', const ['scheduled', 'checked_in', 'report_submitted', 'completed', 'scheduled', 'cancelled'][i % 6]);
      return {..._visit(i, s), 'employeeName': _people[i % 3], 'priority': 'normal', if (s == 'report_submitted' || s == 'completed') 'report': {'notes': 'Met the owner. Stock of PS1100 is low, wants 10 more by Friday.', 'productRequirements': [{'productName': 'Inverter PS1100', 'quantity': 10}], 'nextFollowupDate': _d(27), 'submittedAt': _t(22, 9), 'photos': <String>[]}};
    }
    if (path == '/v1/payments/verification-queue') {
      const st = ['pending', 'pending', 'verified', 'rejected'];
      return paged(only([for (var i = 0; i < 4; i++) {'id': 'pay$i', 'requestId': 'o${i + 1}', 'requestNo': 'PR-${1040 + i}', 'distributorName': _firms[i], 'creatorName': _people[i], 'amount': 18000 + i * 6500, 'method': ['upi', 'neft', 'cheque', 'upi'][i], 'utrRaw': 'UTR${640000 + i * 17}', 'paymentDate': _d(21 - i), 'status': (_decided['/v1/purchase-requests/o${i + 1}'] ?? '').isEmpty && i < 2 && _decided.containsKey('/v1/purchase-requests/o${i + 1}') ? 'verified' : st[i], 'duplicateCount': i == 1 ? 1 : 0, 'utrAlreadyVerified': false, 'createdAt': _t(21 - i)}]));
    }
    if (path == '/v1/customers') {
      return paged(only([for (var i = 0; i < 6; i++) {'id': 'cu${i + 1}', 'name': _complaint(i)['customerName'], 'mobile': _complaint(i)['customerMobile'], 'mobileVerified': i.isEven, 'email': 'customer${i + 1}@example.test', 'city': _cities[i], 'state': 'Uttar Pradesh', 'createdAt': _t(10 + i), 'productCount': 1 + i % 3, 'complaintCount': i % 3}]), {'summary': {'total': 128, 'verified': 90, 'withProducts': 117, 'withComplaints': 41}});
    }
    if (path == '/v1/customer-products') {
      const w = ['pending', 'eligible', 'pending', 'eligible'];
      const state = ['pending', 'active', 'pending', 'expired'];
      const reason = ['bill_review', 'auto', null, 'reviewed'];
      return paged([for (var i = 0; i < 4; i++) if ((q['warrantyState'] ?? state[i]) == state[i] && (q['warrantyReason'] ?? reason[i]) == reason[i]) {'warrantyState': state[i], 'warrantyReason': reason[i], 'warrantyDaysLeft': [null, 120, null, 0][i], 'warrantyEndDate': [null, '2027-04-27', null, '2026-10-03'][i], 'id': 'wp$i', 'customerId': 'cu${i + 1}', 'customerName': _complaint(i)['customerName'], 'category': _products[i * 2].$3, 'model': _products[i * 2].$2, 'serialNo': 'SN${700100 + i * 11}', 'purchaseDate': '2026-0${i + 4}-12', 'warrantyStatus': w[i], 'createdAt': _t(15 + i)}]);
    }
    if (path.startsWith('/v1/reports/')) {
      final section = '${q['section']}';
      final rows = switch (section) {
        'attendance' => [for (var i = 0; i < 6; i++) {'date': _d(22 - i % 2), 'employeeCode': 'EMP-${101 + i}', 'employee': _people[i], 'checkInTime': _t(22, 4), 'checkOutTime': _t(22, 12), 'totalWorkingMinutes': 480, 'formattedWorkingHours': '8h 0m', 'status': 'present'}],
        'payroll' => [for (var i = 0; i < 6; i++) {'month': '2026-12', 'employeeCode': 'EMP-${101 + i}', 'employee': _people[i], 'fixedSalary': 24000 + i * 1500, 'payableDays': 30, 'netPayable': 23500 + i * 1500, 'status': 'draft'}],
        'complaints' => [for (var i = 0; i < 6; i++) {'complaintNo': _complaint(i)['complaintNo'], 'createdAt': _t(20 - i), 'customer': _complaint(i)['customerName'], 'model': 'PS1100', 'serialNo': 'SN7000$i', 'category': 'inverter_not_working', 'status': _complaint(i)['status'], 'engineer': 'Ravi Kumar', 'reopenCount': 0}],
        'engineers' => [for (var i = 0; i < 4; i++) {'employeeCode': 'EMP-${101 + i}', 'engineer': _people[i], 'assignedTotal': 30 + i, 'activeJobs': 3 + i, 'reportsFiled': 26, 'visitsCompleted': 24, 'avgHoursToClose': 31.5}],
        _ => [for (var i = 0; i < 6; i++) {'visitDate': _d(22 - i), 'distributorCode': 'DST-${1000 + i}', 'distributor': _firms[i], 'employee': _people[i % 3], 'employeeCode': 'EMP-${101 + i % 3}', 'purpose': 'Collect order', 'priority': 'normal', 'status': ['completed', 'scheduled', 'report_submitted'][i % 3], 'checkinAt': _t(22 - i, 6)}],
      };
      return paged(rows.cast<Map<String, dynamic>>(), {'section': section, 'summary': {'total': rows.length, 'approved': 3, 'pending': 2, 'totalAmount': 184500}});
    }
    return null;
  }

  Map<String, dynamic> _distributor(int i) => {
        'id': 'd${i + 1}', 'firmName': _firms[i % 8], 'distributorCode': 'DST-${1000 + i}', 'city': _cities[i % 8], 'state': 'Uttar Pradesh', 'contactPerson': _people[(i + 2) % 8], 'mobile': '98765${(43210 + i * 37).toString().padLeft(5, '0')}',
        'address': '${12 + i} Civil Lines, ${_cities[i % 8]}', 'gstin': '09ABCDE${1234 + i}F1Z5', 'isActive': true, 'status': 'active', 'executiveName': _people[i % 8], 'lastVisit': _d(15 + i % 5),
      };

  Map<String, dynamic> _visit(int i, String status) => {
        'id': 'v${i + 1}', 'status': status, 'visitDate': _d(22 + i % 3), 'distributorName': _firms[i % 8], 'distributorId': 'd${i % 8 + 1}', 'distributorCity': _cities[i % 8], 'purpose': ['Collect order', 'New product demo', 'Payment follow-up'][i % 3],
        'distributorAddress': '${12 + i} Civil Lines', 'distributorMobile': '98765${(43210 + i * 37).toString().padLeft(5, '0')}', 'checkinAt': status == 'scheduled' ? null : _t(22, 5), 'checkinAccuracy': 12, 'notes': 'Dealer wants a better margin.',
      };
}
