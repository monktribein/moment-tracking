import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../data.dart';

/// Demo mode: `flutter run --dart-define=DEMO=true`. The app talks to this in-memory server instead of the
/// live API, so every screen shows sample records and nothing is read from or written to the real data.
/// Live builds leave DEMO off and never use this file.
const demoMode = bool.fromEnvironment('DEMO');

/// Demo mode keeps the sign-in and saved numbers in memory only.
class DemoVault implements TokenVault {
  String? _token;
  @override
  Future<String?> read() async => _token;
  @override
  Future<void> write(String token) async => _token = token;
  @override
  Future<void> clear() async => _token = null;
}

class DemoBook implements NumberBook {
  final _saved = <String, String>{'executive': '9876500011', 'manager': '9876500022'};
  @override
  Future<String?> read(String key) async => _saved[key];
  @override
  Future<void> write(String key, String? number) async => number == null ? _saved.remove(key) : _saved[key] = number;
}

const _products = [
  ('Inverter PS900', 'PS900', 'inverter'), ('Inverter PS1100', 'PS1100', 'inverter'), ('Inverter PS1500', 'PS1500', 'inverter'), ('Solar Inverter 3kVA', 'SI3000', 'inverter'),
  ('Tall Tubular Battery 100Ah', 'TT100', 'battery'), ('Tall Tubular Battery 150Ah', 'TT150', 'battery'), ('Tall Tubular Battery 200Ah', 'TT200', 'battery'), ('Solar Battery 12V 150Ah', 'SB150', 'battery'),
];

// What each product costs. The last one has no price yet.
const _prices = <num?>[4200, 5600, 7350.5, 21500, 9800, 13200, 16900, null];

/// The lines as the server gives them, with the price each was ordered at, and what they add up to.
Map<String, dynamic> _priced(List<(int, int)> lines) => {
      'itemCount': lines.length,
      'totalQuantity': lines.fold<int>(0, (n, l) => n + l.$2),
      'totalAmount': lines.any((l) => _prices[l.$1] == null) ? null : lines.fold<num>(0, (n, l) => n + _prices[l.$1]! * l.$2),
      'items': [
        for (final (p, n) in lines)
          {'productId': 'p${p + 1}', 'productSnapshot': {'name': _products[p].$1, 'model': _products[p].$2}, 'quantity': n, 'unitPrice': _prices[p], 'lineAmount': _prices[p] == null ? null : _prices[p]! * n},
      ],
    };

// (status, order payment status, payment record status or null, units)
const _orders = [
  ('submitted', 'pending', 'pending', 12), ('approved', 'verified', 'verified', 8), ('processed', 'verified', 'verified', 20), ('under_review', 'pending', null, 6),
  ('rejected', 'pending', null, 4), ('correction_required', 'rejected', 'rejected', 10), ('processed', 'verified', 'verified', 16), ('submitted', 'pending', null, 5),
];

Map<String, dynamic> _summary(int i) {
  final o = _orders[i];
  final day = (20 - i * 2).clamp(1, 28).toString().padLeft(2, '0');
  return {
    'id': 'o${i + 1}', 'requestNo': 'PR-${(1040 + i).toString().padLeft(4, '0')}', 'status': o.$1, 'paymentStatus': o.$2,
    'createdAt': '2026-12-${day}T10:00:00Z', 'itemCount': 2, 'totalQuantity': o.$4,
    if (o.$1 == 'rejected') 'rejectionReason': 'Payment proof was not clear. Please send it again.',
  };
}

Map<String, dynamic> _record(int i) {
  final o = _orders[i];
  return {
    ..._summary(i),
    if (o.$1 == 'processed' || o.$1 == 'approved')
      'shipment': {'shipmentNo': 'SH-${(30 + i).toString().padLeft(4, '0')}', 'status': i == 1 ? 'pending' : (i == 2 ? 'dispatched' : 'delivered'), 'expectedDate': '2026-12-24', if (o.$1 == 'processed') ...{'transporter': 'VRL Logistics', 'vehicleNo': 'UP85 AT 4410', 'trackingNo': 'VRL88210$i', 'dispatchedAt': '2026-12-17T09:30:00Z'}, if (i > 2) ...{'deliveredAt': '2026-12-19T11:15:00Z', 'receivedBy': 'Suresh Jain'}},
    'remarks': i.isEven ? 'Deliver before Friday please.' : null,
    ..._priced([(i % 8, o.$4 - 2), ((i + 3) % 8, 2)]),
    if (i == 2) ...{'externalInvoiceRef': 'INV-2026-000012', 'hasInvoice': true},
    'payment': o.$3 == null
        ? null
        : {'status': o.$3, 'amount': 18000 + i * 6500, 'method': i.isEven ? 'upi' : 'bank_transfer', 'utrRaw': 'UTR${640000 + i * 17}', 'paymentDate': '2026-12-${(21 - i * 2).clamp(1, 28).toString().padLeft(2, '0')}', if (o.$3 == 'rejected') 'rejectionReason': 'UTR does not match the bank statement'},
  };
}

const _complaintStatus = ['open', 'assigned', 'in_progress', 'resolved', 'closed', 'closed'];
const _customers = ['Mohan Lal', 'Sita Devi', 'Rakesh Gupta', 'Anjali Verma', 'Dinesh Kumar', 'Meena Sharma'];

/// The in-memory server. The code of "Forgot password" is 123456. Reads return sample records; orders and read notifications are kept until the app closes.
http.Client demoClient() {
  final read = <String>{};
  final orders = [for (var i = 0; i < _orders.length; i++) _record(i)];

  /// The lines of an order as the server keeps them.
  Map<String, dynamic> lines(Object? items) {
    return _priced([for (final x in items as List? ?? const []) (int.parse('${(x as Map)['productId']}'.substring(1)) - 1, (x['quantity'] as num).toInt())]);
  }

  return MockClient((req) async {
    http.Response reply(Object body, [int code = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), code, headers: {'content-type': 'application/json'});
    final path = req.url.path.replaceFirst(RegExp(r'^/api'), '');
    final user = {'id': 'u1', 'name': 'Lake City Traders', 'role': 'distributor', 'partnerType': 'distributor', 'permissions': ['complaints.assign', 'purchases.create'], 'distributorId': 'd1', 'company': {'name': 'Eco Sor (demo)'}};
    if (path == '/v1/auth/login') return reply({'data': {'token': 'demo-token', 'user': user}});
    if (path == '/v1/auth/reset-password' && (jsonDecode(req.body) as Map)['otp'] != '123456') return reply({'message': 'The code is incorrect.'}, 400);
    if (path == '/v1/auth/me') return reply({'data': user});
    if (path == '/v1/auth/refresh') return reply({'data': {'token': 'demo-token'}});
    if (req.method != 'GET' && path.startsWith('/v1/notifications/') && path != '/v1/notifications/read-all') read.add(path.split('/')[3]);
    if (path == '/v1/notifications/read-all') read.addAll(['n1', 'n2', 'n3']);
    if (path == '/v1/complaints/engineers') {
      return reply({'data': [
        {'engineerId': 'en1', 'name': 'Ravi Kumar', 'mobile': '9811100022', 'activeJobs': 2},
        {'engineerId': 'en2', 'name': 'Imran Khan', 'mobile': '9811100033', 'activeJobs': 0},
        {'engineerId': 'en3', 'name': 'Deepak Yadav', 'mobile': '9811100044', 'activeJobs': 4},
      ]});
    }
    if (req.method != 'GET' && path.startsWith('/v1/purchase-requests')) {
      final parts = path.split('/');
      final json = '${req.headers['content-type'] ?? req.headers['Content-Type']}'.contains('json') && req.body.isNotEmpty ? Map<String, dynamic>.from(jsonDecode(req.body) as Map) : <String, dynamic>{};
      if (parts.length == 3) {
        final n = orders.length;
        final order = {'id': 'o${n + 1}', 'requestNo': 'PR-${1040 + n}', 'status': 'draft', 'paymentStatus': 'pending', 'createdAt': DateTime.now().toUtc().toIso8601String(), 'remarks': json['remarks'], 'payment': null, ...lines(json['items'])};
        orders.insert(0, order);
        return reply({'data': {'request': order, 'replayed': false}});
      }
      final order = orders.firstWhere((o) => o['id'] == parts[3]);
      switch (parts[4]) {
        case 'draft':
          order.addAll({...lines(json['items']), 'remarks': json['remarks']});
        case 'payment-proof':
          final text = latin1.decode(req.bodyBytes);
          String field(String name) => RegExp('name="$name"\r\n(?:.+\r\n)*\r\n(.*)\r\n').firstMatch(text)?.group(1) ?? '';
          order['paymentStatus'] = 'pending';
          order['payment'] = {'status': 'pending', 'amount': num.tryParse(field('amount')) ?? 0, 'method': field('method'), 'utrRaw': field('utr'), 'paymentDate': field('paymentDate')};
        case 'submit':
          order['status'] = 'submitted';
        case 'resubmit':
          order['status'] = 'under_review';
        case 'cancel':
          order['status'] = 'cancelled';
      }
      return reply({'data': order});
    }
    if (path == '/v1/dashboard/distributor') {
      return reply({'data': {'totalRequests': orders.length, 'paymentsAwaitingVerification': orders.where((o) => const ['submitted', 'under_review'].contains(o['status']) && (o['payment'] as Map?)?['status'] == 'pending').length}});
    }
    if (req.method != 'GET') return reply({'data': {'id': 'c99', 'complaintNo': 'C-0099'}});

    if (path == '/v1/notifications') {
      final rows = [
        for (final n in [
          ('n1', 'purchase.approved', 'Order approved', 'PR-1041 is approved and will be sent to logistics.', '2026-12-21T09:10:00Z'),
          ('n2', 'payment.verified', 'Payment verified', 'Your payment of ₹24,500 for PR-1042 is verified.', '2026-12-20T15:30:00Z'),
          ('n3', 'shipment.dispatched', 'Order dispatched', 'PR-1042 left the warehouse. Expected 24 Dec.', '2026-12-20T11:00:00Z'),
          ('n5', 'complaint_registered', 'New complaint from your customer: C-0101', 'inverter_not_working · No output since morning', '2026-12-19T09:00:00Z'),
          ('n4', 'purchase.rejected', 'Order rejected', 'PR-1044 was rejected. See the reason in the order.', '2026-12-18T10:00:00Z'),
        ])
          {'id': n.$1, 'event': n.$2, 'title': n.$3, 'body': n.$4, 'isRead': read.contains(n.$1) || n.$1 == 'n4', 'createdAt': n.$5},
      ];
      final unread = rows.where((r) => r['isRead'] == false).length;
      final onlyUnread = req.url.queryParameters['unread'] == 'true';
      final shown = onlyUnread ? rows.where((r) => r['isRead'] == false).toList() : rows;
      return reply({'data': shown, 'meta': {'total': shown.length}, 'unread': unread});
    }
    if (path == '/v1/products') {
      return reply({'data': [for (var i = 0; i < _products.length; i++) {'id': 'p${i + 1}', 'name': _products[i].$1, 'model': _products[i].$2, 'sku': 'SKU-${100 + i}', 'category': _products[i].$3, 'price': _prices[i]}], 'meta': {'total': _products.length}});
    }
    if (path == '/v1/purchase-requests') return reply({'data': [for (final o in orders) {'shipment': null, ...o}..remove('items')], 'meta': {'total': orders.length}});
    if (path.endsWith('/invoice')) return reply({'data': {'path': '/v1/purchase-invoices/view?id=${path.split('/')[3]}&exp=1&sig=demo'}});
    if (path.endsWith('/history')) {
      return reply({'data': {'statusLog': [
        {'toStatus': 'submitted', 'at': '2026-12-12T10:00:00Z'}, {'toStatus': 'under_review', 'at': '2026-12-12T14:20:00Z'}, {'toStatus': 'approved', 'at': '2026-12-13T09:45:00Z'},
      ]}});
    }
    if (path.startsWith('/v1/purchase-requests/')) {
      return reply({'data': orders.firstWhere((o) => o['id'] == path.split('/').last)});
    }
    if (path == '/v1/complaints') {
      return reply({'data': [
        for (var i = 0; i < 6; i++)
          {'id': 'c${i + 1}', 'complaintNo': 'C-${(101 + i).toString().padLeft(4, '0')}', 'status': _complaintStatus[i], 'category': i.isEven ? 'inverter_not_working' : 'battery_not_charging', 'productCategory': i.isEven ? 'inverter' : 'battery',
           'customerName': _customers[i], 'model': i.isEven ? 'PS1100' : 'TT150', 'createdAt': '2026-12-${(20 - i * 3).toString().padLeft(2, '0')}T10:00:00Z', 'engineerName': i == 0 ? null : 'Ravi Kumar', 'engineerMobile': i == 0 ? null : '9811100022', 'serviceAddress': '${12 + i}, Station Road, Mathura', 'customerMobile': '98765432${10 + i}',
           'scheduledDate': i == 0 ? null : '2026-12-${(22 + i).clamp(1, 28)}', 'assignmentNote': i == 0 ? null : 'Call before reaching. Shop is next to the bus stand.'},
      ], 'meta': {'total': 6}});
    }
    if (path == '/v1/distributors/d1') {
      return reply({'data': {'firmName': 'Lake City Traders', 'distributorCode': 'DST-1042', 'executiveName': 'Neha Gupta', 'assignedExecutiveId': 'e1', 'contactPerson': 'Suresh Jain', 'mobile': '9876543210', 'altMobile': '9876500000', 'email': 'lakecity@example.test',
        'gstin': '08ABCDE1234F1Z5', 'address': '12 Civil Lines', 'city': 'Mathura', 'state': 'Uttar Pradesh', 'manager': 'Amit Sharma'}});
    }
    return reply({'data': <String, dynamic>{}});
  });
}
