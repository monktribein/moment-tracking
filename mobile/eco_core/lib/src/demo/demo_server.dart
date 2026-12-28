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
/// ...06 HR, ...07 logistics, ...10 customer. Anything else signs in as field sales.
const demoLogins = {
  '9000000001': 'field_sales', '9000000002': 'tele_sales', '9000000003': 'sales_manager', '9000000004': 'field_support',
  '9000000005': 'support_manager', '9000000006': 'hr', '9000000007': 'logistics', '9000000010': 'customer',
};

const _people = ['Ravi Kumar', 'Neha Gupta', 'Amit Sharma', 'Priya Verma', 'Sanjay Yadav', 'Pooja Singh', 'Vikas Jain', 'Anita Rao'];
const _firms = ['Sharma Traders', 'Gupta Electricals', 'Radhe Power House', 'Jain Battery Mart', 'Shree Ram Sales', 'Verma Solar', 'Kanha Enterprises', 'Om Sai Traders'];
const _cities = ['Mathura', 'Agra', 'Aligarh', 'Hathras', 'Firozabad', 'Etah', 'Bharatpur', 'Delhi'];
const _products = [
  ('Inverter PS900', 'PS900', 'inverter'), ('Inverter PS1100', 'PS1100', 'inverter'), ('Inverter PS1500', 'PS1500', 'inverter'), ('Solar Inverter 3kVA', 'SI3000', 'inverter'),
  ('Tall Tubular Battery 100Ah', 'TT100', 'battery'), ('Tall Tubular Battery 150Ah', 'TT150', 'battery'), ('Tall Tubular Battery 200Ah', 'TT200', 'battery'), ('Solar Battery 12V 150Ah', 'SB150', 'battery'),
];
const _roleNames = {
  'field_sales': 'Field Sales Executive', 'tele_sales': 'Tele-Sales Executive', 'sales_manager': 'Sales Manager', 'field_support': 'Field Support Executive',
  'support_manager': 'Support Manager', 'hr': 'HR', 'logistics': 'Logistics Executive', 'customer': 'Customer',
};

String _d(int day) => '2026-12-${day.clamp(1, 28).toString().padLeft(2, '0')}';
String _t(int day, [int hour = 10]) => '${_d(day)}T${hour.toString().padLeft(2, '0')}:15:00.000Z';

Map<String, dynamic> _user(String role) => {
      'id': 'u-$role', 'name': role == 'customer' ? 'Mohan Lal' : _people[role.hashCode.abs() % 8], 'phone': role == 'customer' ? '9000000010' : '9000000001', 'email': 'demo@example.test', 'role': role,
      'employeeId': role == 'customer' ? null : 'e1', 'customerId': role == 'customer' ? 'cu1' : null, 'industry': 'marketing',
      'company': {'name': 'Eco Sor (demo)', 'industry': 'marketing'}, 'permissions': ['*'], 'modules': ['sales', 'orders', 'service', 'hr', 'field_tracking'],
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
    final shown = limit > 0 && limit < rows.length ? rows.take(limit).toList() : rows;
    return {'success': true, 'data': shown, 'meta': {'page': 1, 'limit': limit > 0 ? limit : rows.length, 'total': rows.length}, ...extra};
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
        'team': [for (var i = 0; i < 5; i++) {'employeeId': 'e${i + 1}', 'name': _people[i], 'distributors': 10 + i, 'visitsLast7Days': 8 + i * 2, 'overdueFollowups': i % 3}]}));
    }
    if (path == '/v1/dashboard/support-manager') {
      return _json(ok({'awaitingAssignment': 4, 'reopenedEver': 3, 'closedLast7Days': 21, 'complaints': {'open': 4, 'assigned': 6, 'in_progress': 5, 'closed': 40},
        'engineers': [for (var i = 0; i < 4; i++) {'engineerId': 'g${i + 1}', 'name': _people[i + 2], 'activeJobs': 2 + i, 'reportsLast30Days': 12 + i * 3}]}));
    }
    if (path == '/v1/distributors') return paged([for (var i = 0; i < 8; i++) _distributor(i)]);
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
      final prods = [
        for (var i = 0; i < 3; i++)
          {'id': 'cp${i + 1}', 'productCategory': _products[i * 2].$3, 'model': _products[i * 2].$2, 'serialNo': 'SN${700100 + i * 11}', 'purchaseDate': '2026-0${i + 4}-1${i + 2}', 'warrantyStatus': ['eligible', 'eligible', 'pending'][i], 'distributorName': _firms[i],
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

  Map<String, dynamic> _distributor(int i) => {
        'id': 'd${i + 1}', 'firmName': _firms[i % 8], 'distributorCode': 'DST-${1000 + i}', 'city': _cities[i % 8], 'state': 'Uttar Pradesh', 'contactPerson': _people[(i + 2) % 8], 'mobile': '98765${(43210 + i * 37).toString().padLeft(5, '0')}',
        'address': '${12 + i} Civil Lines, ${_cities[i % 8]}', 'gstin': '09ABCDE${1234 + i}F1Z5', 'isActive': true, 'status': 'active', 'executiveName': _people[i % 8], 'lastVisit': _d(15 + i % 5),
      };

  Map<String, dynamic> _visit(int i, String status) => {
        'id': 'v${i + 1}', 'status': status, 'visitDate': _d(22 + i % 3), 'distributorName': _firms[i % 8], 'distributorId': 'd${i % 8 + 1}', 'distributorCity': _cities[i % 8], 'purpose': ['Collect order', 'New product demo', 'Payment follow-up'][i % 3],
        'distributorAddress': '${12 + i} Civil Lines', 'distributorMobile': '98765${(43210 + i * 37).toString().padLeft(5, '0')}', 'checkinAt': status == 'scheduled' ? null : _t(22, 5), 'checkinAccuracy': 12, 'notes': 'Dealer wants a better margin.',
      };
}
