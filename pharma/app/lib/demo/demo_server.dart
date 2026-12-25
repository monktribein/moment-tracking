import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eco_core/eco_core.dart';

/// Demo mode: `flutter run --dart-define=DEMO=true`. The app talks to this in-memory server instead of the live
/// API, so every screen shows sample records and nothing is read from or written to the real data.
/// Live builds leave DEMO off and never use this file.

/// Demo sign-in: the mobile number picks the role, any password works. Anything else signs in as an MR.
const pharmaDemoLogins = {'9000000001': 'mr', '9000000002': 'asm', '9000000003': 'rsm', '9000000004': 'zsm', '9000000005': 'nsm', '9000000006': 'hr'};

const _common = ['attendance.own', 'expenses.submit', 'leaves.apply', 'notifications.view', 'dashboard.view'];
const _field = ['products.view', 'doctors.view', 'doctors.manage', 'chemists.view', 'chemists.manage', 'stockists.view', 'pharma_visits.view', 'pharma_visits.record', 'dcr.submit', 'tour_plans.submit'];
const _manager = [..._common, ..._field, 'stockists.manage', 'dcr.approve', 'tour_plans.approve', 'attendance.view', 'expenses.approve', 'leaves.approve', 'reports.view', 'reports.export'];

/// What each role may do: the server's own defaults, so demo mode shows the same buttons.
const _grants = {
  'mr': [..._common, ..._field],
  'asm': _manager,
  'rsm': _manager,
  'zsm': _manager,
  'nsm': _manager,
  'hr': [..._common, 'employees.manage', 'users.manage', 'attendance.view', 'attendance.correct', 'expenses.approve', 'leaves.approve', 'holidays.manage', 'payroll.manage', 'reports.view', 'reports.export'],
};

const _names = {'mr': 'Rohit Saxena', 'asm': 'Meera Nair', 'rsm': 'Arvind Joshi', 'zsm': 'Kavita Menon', 'nsm': 'Suresh Iyer', 'hr': 'Nisha Kapoor'};

/// The team of every manager: (employee id, name).
const _team = [('e2', 'Ankit Sharma'), ('e3', 'Divya Pillai'), ('e4', 'Farhan Ali')];

const _cities = ['Mathura', 'Agra', 'Aligarh', 'Hathras'];

const _doctors = [
  ('Dr. Anil Gupta', 'MBBS, MD', 'Physician', 'Gupta Clinic', 'A'), ('Dr. Sunita Rao', 'MBBS, DGO', 'Gynaecologist', 'Rao Nursing Home', 'A'), //
  ('Dr. Vivek Mishra', 'MBBS, DCH', 'Paediatrician', 'Little Care Clinic', 'B'), ('Dr. Pankaj Jain', 'MBBS, MS', 'Orthopaedic', 'Jain Bone Centre', 'B'), //
  ('Dr. Rekha Singh', 'MBBS, MD', 'Dermatologist', 'Skin First', 'A'), ('Dr. Imran Khan', 'MBBS', 'General practice', 'Khan Clinic', 'C'), //
  ('Dr. Leena Thomas', 'MBBS, DM', 'Cardiologist', 'City Heart Hospital', 'A'), ('Dr. Mohan Verma', 'BAMS', 'General practice', 'Verma Health Point', 'C'),
];
const _chemists = [('Shri Medical Store', 'Rakesh Goyal'), ('City Pharmacy', 'Imtiaz Ahmed'), ('Apex Medicos', 'Sanjay Bansal'), ('Health Plus Chemist', 'Pooja Arora'), ('Jeevan Medical Hall', 'Dinesh Lal')];
const _stockists = [('Braj Pharma Distributors', 'Mahesh Agarwal', 'super_stockist'), ('Agra Drug House', 'Naveen Garg', 'stockist'), ('Shiv Shakti Agencies', 'Alok Dubey', 'stockist')];
const _products = [
  ('Azicure', '500 mg', 'Azithromycin'), ('Cardinorm', '40 mg', 'Telmisartan'), ('Gluvita', '500 mg', 'Metformin'), //
  ('Painex Gel', '30 g', 'Diclofenac'), ('Calbon D3', '60K', 'Cholecalciferol'), ('Respira Syrup', '100 ml', 'Ambroxol'),
];
const _feedback = ['Will start with Cardinorm for new patients.', 'Asked for the trial report. Send it by mail.', 'Happy with the results, wants more samples.', 'Stock is low, reorder this week.', ''];

String _iso(DateTime d) => d.toUtc().toIso8601String();
Json _json(Object? v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
List<String> _ids(Object? v) => [for (final x in v is List ? v : const []) '$x'];

typedef Json = Map<String, dynamic>;

class _Refused implements Exception {
  const _Refused(this.message, [this.status = 400]);

  final String message;
  final int status;
}

/// Pharma answers on top of the shared demo server, which knows attendance, leave, expenses and the HR desk.
/// Doctors, visits, reports and plans are kept until the app closes, so what is added or approved shows.
class PharmaDemoAdapter implements HttpClientAdapter {
  PharmaDemoAdapter() {
    _seed();
  }

  final _shared = DemoAdapter();
  final _parties = <String, List<Json>>{};
  final _visits = <Json>[];
  final _dcrs = <Json>[];
  final _plans = <Json>[];
  final _read = <String>{};
  int _next = 100;

  final DateTime _today = DateTime.parse(todayIst());

  DateTime _back(int days) => DateTime(_today.year, _today.month, _today.day - days);

  // ------------------------------------------------------------------ sample records
  void _seed() {
    Json base(int i, String id) => {
          'id': id, 'mobile': '98760${(41230 + i * 53).toString().padLeft(5, '0')}', 'address': '${12 + i * 3} Station Road', 'city': _cities[i % 4], 'state': 'Uttar Pradesh', 'pin': '28100${i % 9}', //
          'isActive': true, 'assignedEmployeeName': _team[i % 3].$2, 'lat': i % 4 == 3 ? null : 27.49 + i * 0.01, 'lng': i % 4 == 3 ? null : 77.67 + i * 0.01,
        };
    _parties['doctors'] = [
      for (final (i, d) in _doctors.indexed)
        {...base(i, 'd${i + 1}'), 'name': d.$1, 'qualification': d.$2, 'specialization': d.$3, 'clinicName': d.$4, 'category': d.$5, 'visitsPerMonth': d.$5 == 'A' ? 3 : 2, 'preferredTime': i.isEven ? '11 am to 1 pm' : '5 pm to 7 pm'},
    ];
    _parties['stockists'] = [for (final (i, s) in _stockists.indexed) {...base(i, 's${i + 1}'), 'firmName': s.$1, 'contactPerson': s.$2, 'kind': s.$3, 'territory': '${_cities[i]} district', 'gstin': '09ABCDE${1234 + i}F1Z5'}];
    _parties['chemists'] = [
      for (final (i, c) in _chemists.indexed) {...base(i, 'c${i + 1}'), 'firmName': c.$1, 'contactPerson': c.$2, 'drugLicenceNo': 'UP-${20450 + i * 7}', 'stockistId': 's${i % 3 + 1}', 'stockistName': _stockists[i % 3].$1},
    ];
    _parties['products'] = [for (final (i, p) in _products.indexed) {'id': 'p${i + 1}', 'name': p.$1, 'strength': p.$2, 'composition': p.$3, 'isActive': true}];

    for (final (e, person) in [('e1', ''), ..._team].indexed) {
      for (var back = 0; back < 24; back++) {
        final day = _back(back);
        if (day.weekday == DateTime.sunday) continue;
        final calls = e == 0 && back == 0 ? 3 : 3 + (back + e) % 3;
        for (var n = 0; n < calls; n++) {
          final chemist = n == 2;
          final list = _parties[n == 4 ? 'stockists' : (chemist ? 'chemists' : 'doctors')]!;
          final party = list[(back + n * 3 + e) % list.length];
          _visits.add(_visit(employeeId: person.$1, employeeName: person.$2, day: day, at: DateTime(day.year, day.month, day.day, 10, 15).add(Duration(minutes: n * 55)), type: n == 4 ? 'stockist' : (chemist ? 'chemist' : 'doctor'), party: party, //
              products: ['p${(back + n) % 6 + 1}', 'p${(back + n + 2) % 6 + 1}'], samples: n == 0 ? [{'productId': 'p${(back + 1) % 6 + 1}', 'quantity': 4}] : const [], feedback: _feedback[(back + n) % 5], distance: const [18, 46, 120, 340, 64][(back + n + e) % 5],
              joint: e == 1 && back % 6 == 1 && n == 0));
        }
        // Today's own report is still to be filed.
        if (back == 0) continue;
        final status = e == 0 ? const {1: 'submitted', 2: 'rejected', 3: 'rejected'}[back] ?? 'approved' : (back == 1 || back == 2 && e == 2 ? 'submitted' : 'approved');
        _dcrs.add(_dcr(person.$1, person.$2, apiDay(day), {'workType': 'field', 'area': '${_cities[(back + e) % 4]} city', 'remarks': back % 4 == 1 ? 'Two doctors were on leave.' : null}, at: DateTime(day.year, day.month, day.day, 19, 10), status: status));
      }
    }
    _plans.add(_plan('tp1', 'e1', '', _today, 'approved'));
    for (final (i, p) in _team.take(2).indexed) {
      _plans.add(_plan('tp${i + 2}', p.$1, p.$2, DateTime(_today.year, _today.month + 1), 'submitted'));
    }
  }

  Json _visit({required String employeeId, required String employeeName, required DateTime day, required DateTime at, required String type, required Json party, List<String> products = const [], List<Object?> samples = const [], String? feedback, num? distance, bool joint = false, double? lat, double? lng, num? accuracy}) {
    String product(Object? id) => _parties['products']!.where((p) => p['id'] == id).map((p) => '${p['name']} ${p['strength']}').firstOrNull ?? 'Product';
    return {
      'id': 'v${_next++}', 'employeeId': employeeId, 'employeeName': employeeName, 'visitDate': apiDay(day), 'checkinAt': _iso(at), 'partyType': type, '${type}Id': party['id'], //
      'partyName': party['name'] ?? party['firmName'], 'partyCity': party['city'], 'lat': lat ?? 27.49, 'lng': lng ?? 77.67, 'accuracy': accuracy ?? 12, 'distanceM': distance,
      'products': [for (final id in products) {'id': id, 'name': product(id)}],
      'samples': [for (final s in samples) {'productName': product(_json(s)['productId']), 'quantity': _json(s)['quantity']}],
      'jointEmployeeName': joint ? _names['asm'] : null, 'feedback': feedback == null || feedback.isEmpty ? null : feedback, 'nextFollowupDate': null,
    };
  }

  Map<String, int> _counts(String employeeId, String day) {
    int of(String type) => _visits.where((v) => v['employeeId'] == employeeId && v['visitDate'] == day && v['partyType'] == type).length;
    return {'doctorCalls': of('doctor'), 'chemistCalls': of('chemist'), 'stockistCalls': of('stockist')};
  }

  Json _dcr(String employeeId, String employeeName, String day, Json body, {required DateTime at, String status = 'submitted'}) => {
        'id': 'r${_next++}', 'employeeId': employeeId, 'employeeName': employeeName, 'reportDate': day, 'workType': body['workType'] ?? 'field', 'area': body['area'], 'remarks': body['remarks'], ..._counts(employeeId, day), //
        'status': status, 'submittedAt': _iso(at), 'reviewedByName': status == 'submitted' ? null : 'Meera Nair', 'reviewNote': status == 'rejected' ? 'Please add the area you worked in.' : null,
      };

  Json _plan(String id, String employeeId, String employeeName, DateTime month, String status) {
    final last = DateTime(month.year, month.month + 1, 0).day;
    return {
      'id': id, 'employeeId': employeeId, 'employeeName': employeeName, 'month': apiDay(month).substring(0, 7), 'status': status, 'reviewNote': null,
      'days': [
        for (var d = 1; d <= last; d++)
          if (DateTime(month.year, month.month, d).weekday != DateTime.sunday)
            {
              'planDate': apiDay(DateTime(month.year, month.month, d)), 'workType': d == 15 ? 'meeting' : 'field', 'area': d == 15 ? 'Area office' : '${_cities[d % 4]} city', //
              'doctorIds': d == 15 ? <String>[] : {'d${d % 8 + 1}', 'd${(d + 3) % 8 + 1}'}.toList(), 'chemistIds': d == 15 ? <String>[] : ['c${d % 5 + 1}'], 'stockistIds': <String>[], 'jointEmployeeId': null, 'notes': null,
            },
      ],
    };
  }

  // ------------------------------------------------------------------ answers
  ResponseBody _reply(Object? body, [int status = 200]) => ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: ['application/json'],
      });

  ResponseBody _ok(Object? data) => _reply({'success': true, 'data': data});

  ResponseBody _page(List<Json> rows, Json q, [Json extra = const {}]) {
    final limit = int.tryParse('${q['limit'] ?? ''}') ?? 30, page = int.tryParse('${q['page'] ?? ''}') ?? 1;
    return _reply({'success': true, 'data': rows.skip((page - 1) * limit).take(limit).toList(), 'meta': {'page': page, 'limit': limit, 'total': rows.length}, ...extra});
  }

  Json _user(String role) => {
        'id': 'u-$role', 'name': _names[role], 'phone': '9000000001', 'email': '$role@example.test', 'role': role, 'employeeId': 'e1', 'industry': 'pharma', //
        'company': {'name': 'Asha Pharma (demo)', 'industry': 'pharma'}, 'permissions': _grants[role], 'features': <String>[],
        'modules': ['pharma_doctors', 'pharma_trade', 'pharma_products', 'pharma_visits', 'pharma_dcr', 'pharma_tour_plans', 'hr'],
      };

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.path.replaceFirst(RegExp(r'^/api'), '');
    final auth = '${options.headers['Authorization'] ?? ''}';
    final role = auth.startsWith('Bearer demo-') ? auth.substring(12) : 'mr';
    final body = _json(options.data is String ? jsonDecode(options.data as String) : options.data);
    if (path == '/v1/auth/login') {
      final r = pharmaDemoLogins['${body['identifier'] ?? ''}'.trim()] ?? 'mr';
      return _ok({'token': 'demo-$r', 'user': _user(r)});
    }
    if (path == '/v1/auth/me') return _ok(_user(role));
    if (path.startsWith('/v1/notifications')) return _notifications(options.method, path, options.queryParameters, role);
    if (path.startsWith('/v1/pharma/')) {
      try {
        return _pharma(options.method, path.split('/').skip(3).toList(), options.queryParameters, body, role);
      } on _Refused catch (e) {
        return _reply({'success': false, 'message': e.message}, e.status);
      }
    }
    // The shared demo server speaks of a marketing company's roles.
    options.headers['Authorization'] = 'Bearer demo-${switch (role) { 'hr' => 'hr', 'mr' => 'field_support', _ => 'sales_manager' }}';
    final shared = await _shared.fetch(options, requestStream, cancelFuture);
    var text = utf8.decode([for (final part in await shared.stream.toList()) ...part]);
    const roles = {'"field_sales"': '"mr"', '"tele_sales"': '"mr"', '"field_support"': '"mr"', '"logistics"': '"mr"', '"sales_manager"': '"asm"', '"support_manager"': '"rsm"', '"Sales"': '"Field force"', '"Service"': '"Field force"'};
    for (final r in roles.entries) {
      text = text.replaceAll(r.key, r.value);
    }
    return ResponseBody.fromString(text, shared.statusCode, headers: shared.headers);
  }

  ResponseBody _notifications(String method, String path, Json q, String role) {
    final manager = role != 'mr' && role != 'hr';
    final rows = [
      for (final (i, n) in [
        if (manager) ('pharma_dcr_submitted', 'Daily report to approve', 'Ankit Sharma sent the report of yesterday.') else ('pharma_dcr_rejected', 'Daily report returned', 'Please add the area you worked in.'),
        if (manager) ('pharma_tour_plan_submitted', 'Tour plan to approve', 'Divya Pillai sent the plan of next month.') else ('pharma_tour_plan_approved', 'Tour plan approved', 'Your plan of this month is approved.'),
        ('leave.approved', 'Leave approved', 'Your leave is approved.'),
        ('announcement', 'Cycle meeting on Saturday', 'Area office, 10 am. Bring your sample stock list.'),
      ].indexed)
        {'id': 'n${i + 1}', 'event': n.$1, 'title': n.$2, 'body': n.$3, 'isRead': i == 3 || _read.contains('$role-n${i + 1}'), 'createdAt': _iso(_back(i).add(const Duration(hours: 9)))},
    ];
    if (method != 'GET') {
      if (path.endsWith('/read-all')) _read.addAll([for (final r in rows) '$role-${r['id']}']);
      if (path.endsWith('/read')) _read.add('$role-${path.split('/')[3]}');
      return _ok({'read': true});
    }
    return _page(rows, q, {'unread': rows.where((r) => r['isRead'] == false).length});
  }

  ResponseBody _pharma(String method, List<String> p, Json q, Json body, String role) {
    final me = _names[role]!;
    final manager = role != 'mr';
    // Records of the person signed in are kept under e1, whichever role that is.
    Json own(Json r) => r['employeeId'] == 'e1' ? {...r, 'employeeName': me} : r;
    List<Json> mine(List<Json> rows) => [for (final r in rows) if (manager || r['employeeId'] == 'e1') own(r)];
    Json find(List<Json> rows, String id, String what) => rows.where((r) => r['id'] == id).firstOrNull ?? (throw _Refused('$what not found', 404));

    switch (p) {
      case ['dashboard']:
        return _ok(_dashboard(role));
      case ['joint-partners']:
        return _ok([for (final (i, t) in _team.indexed) if (manager || i > 0) {'id': t.$1, 'name': t.$2, 'role': 'mr'}, if (!manager) {'id': 'e9', 'name': _names['asm'], 'role': 'asm'}]);

      case ['doctors' || 'chemists' || 'stockists' || 'products']:
        final rows = _parties[p[0]]!;
        if (method == 'POST') {
          final row = <String, dynamic>{'id': '${p[0][0]}${_next++}', 'isActive': true, 'assignedEmployeeName': me, ...body, ..._supplier(body)};
          rows.add(row);
          return _ok(row);
        }
        final text = '${q['search'] ?? ''}'.trim().toLowerCase();
        String name(Json r) => '${r['name'] ?? r['firmName']}'.toLowerCase();
        return _page(rows.where((r) => text.isEmpty || [name(r), r['city'], r['specialization'], r['clinicName'], r['contactPerson']].join(' ').toLowerCase().contains(text)).toList()..sort((a, b) => name(a).compareTo(name(b))), q);
      case ['doctors' || 'chemists' || 'stockists', final id]:
        final row = find(_parties[p[0]]!, id, 'Record');
        if (method == 'PUT') row.addAll({...body, ..._supplier(body)});
        return _ok(row);

      case ['visits'] when method == 'POST':
        final type = '${body['partyType']}';
        final party = find(_parties['${type}s']!, '${body['partyId']}', 'Record');
        final visit = _visit(employeeId: 'e1', employeeName: me, day: _today, at: DateTime.now(), type: type, party: party, products: _ids(body['productIds']), samples: body['samples'] as List? ?? const [], feedback: body['feedback'] as String?, //
            distance: party['lat'] == null ? null : 35, lat: (body['lat'] as num?)?.toDouble(), lng: (body['lng'] as num?)?.toDouble(), accuracy: body['accuracy'] as num?)
          ..['nextFollowupDate'] = body['nextFollowupDate']
          ..['jointEmployeeName'] = _team.where((t) => t.$1 == body['jointEmployeeId']).firstOrNull?.$2 ?? (body['jointEmployeeId'] == 'e9' ? _names['asm'] : null);
        party['lat'] ??= body['lat'];
        party['lng'] ??= body['lng'];
        _visits.add(visit);
        return _ok(visit);
      case ['visits']:
        final rows = mine(_visits).where((v) => ['doctorId', 'chemistId', 'stockistId'].every((k) => q[k] == null || v[k] == q[k]) && (q['from'] == null || '${v['visitDate']}'.compareTo('${q['from']}') >= 0) && (q['to'] == null || '${v['visitDate']}'.compareTo('${q['to']}') <= 0));
        return _page(rows.toList()..sort((a, b) => '${b['checkinAt']}'.compareTo('${a['checkinAt']}')), q);
      case ['visits', final id]:
        return _ok(find(mine(_visits), id, 'Visit'));

      case ['dcr', 'day']:
        return _ok(_day('${q['date'] ?? apiDay(_today)}', '${q['employeeId'] ?? 'e1'}', own));
      case ['dcr'] when method == 'POST':
        final day = '${body['date']}';
        final old = _dcrs.where((d) => d['employeeId'] == 'e1' && d['reportDate'] == day).firstOrNull;
        if (old != null && old['status'] != 'rejected') throw _Refused('Your Daily Call Report for $day is already ${old['status']}', 409);
        if (body['workType'] == 'field' && _counts('e1', day).values.every((n) => n == 0)) throw const _Refused('Record at least one visit for a field working day, or choose another work type (meeting, training, leave ...)');
        _dcrs.remove(old);
        final report = _dcr('e1', me, day, body, at: DateTime.now());
        _dcrs.add(report);
        return _ok(report);
      case ['dcr']:
        final rows = mine(_dcrs).where((d) => (q['employeeId'] == null || d['employeeId'] == q['employeeId']) && (q['status'] == null || d['status'] == q['status']) && (q['toReview'] != 'true' || d['status'] == 'submitted' && d['employeeId'] != 'e1'));
        return _page(rows.toList()..sort((a, b) => '${b['reportDate']}'.compareTo('${a['reportDate']}')), q);
      case ['dcr', final id, 'approve' || 'reject']:
        return _ok(_review(find(_dcrs, id, 'Daily Call Report'), p.last, body, me));

      case ['tour-plans', 'mine']:
        final month = '${(method == 'PUT' ? body : q)['month'] ?? apiDay(_today).substring(0, 7)}';
        var plan = _plans.where((x) => x['employeeId'] == 'e1' && x['month'] == month).firstOrNull;
        if (method == 'PUT') {
          if (plan == null) _plans.add(plan = {'id': 'tp${_next++}', 'employeeId': 'e1', 'employeeName': '', 'month': month, 'status': 'draft', 'reviewNote': null});
          plan['days'] = [for (final d in body['days'] as List? ?? const []) {..._json(d)..remove('date'), 'planDate': _json(d)['date']}];
        }
        if (plan == null) return _ok({'id': null, 'employeeId': 'e1', 'month': month, 'status': 'draft', 'days': <Object>[], 'names': <String, String>{}, 'adherence': null, 'editable': true});
        return _ok({..._fullPlan(own(plan)), 'editable': const ['draft', 'rejected'].contains(plan['status'])});
      case ['tour-plans']:
        final rows = mine(_plans).where((x) => q['toReview'] != 'true' || x['status'] == 'submitted' && x['employeeId'] != 'e1');
        return _page([for (final x in rows) {...x, 'dayCount': (x['days'] as List).length}..remove('days')], q);
      case ['tour-plans', final id]:
        return _ok(_fullPlan(find(mine(_plans), id, 'Tour plan')));
      case ['tour-plans', final id, 'submit']:
        return _ok(find(_plans, id, 'Tour plan')
          ..['status'] = 'submitted'
          ..['reviewNote'] = null);
      case ['tour-plans', final id, 'approve' || 'reject']:
        return _ok(_review(find(_plans, id, 'Tour plan'), p.last, body, me));
    }
    throw const _Refused('This is not part of demo mode.', 404);
  }

  /// The stockist's name shown on a chemist.
  Json _supplier(Json body) => body['stockistId'] == null ? const {} : {'stockistName': _parties['stockists']!.where((s) => s['id'] == body['stockistId']).firstOrNull?['firmName']};

  Json _review(Json row, String decision, Json body, String me) => row
    ..['status'] = decision == 'approve' ? 'approved' : 'rejected'
    ..['reviewNote'] = body['note']
    ..['reviewedByName'] = me;

  Json _day(String day, String employeeId, Json Function(Json) own) {
    final visits = [for (final v in _visits) if (v['employeeId'] == employeeId && v['visitDate'] == day) own(v)]..sort((a, b) => '${a['checkinAt']}'.compareTo('${b['checkinAt']}'));
    final dcr = _dcrs.where((d) => d['employeeId'] == employeeId && d['reportDate'] == day).firstOrNull;
    final plan = _plans.where((x) => x['employeeId'] == employeeId && day.startsWith('${x['month']}') && const ['submitted', 'approved'].contains(x['status'])).firstOrNull;
    final back = _today.difference(DateTime.parse(day)).inDays;
    return {
      'date': day, 'visits': visits, 'counts': _counts(employeeId, day), 'dcr': dcr, 'planned': (plan?['days'] as List?)?.where((d) => _json(d)['planDate'] == day).firstOrNull, //
      'canSubmit': employeeId == 'e1' && back >= 0 && back <= 7 && (dcr == null || dcr['status'] == 'rejected'),
    };
  }

  /// A plan with the names of its calls, and planned against made up to today.
  Json _fullPlan(Json plan) {
    final days = [for (final d in plan['days'] as List) _json(d)];
    final today = apiDay(_today);
    var planned = 0, met = 0, unplanned = 0;
    final done = <Json>[];
    for (final d in days.where((d) => '${d['planDate']}'.compareTo(today) <= 0)) {
      final wanted = {..._ids(d['doctorIds']), ..._ids(d['chemistIds']), ..._ids(d['stockistIds'])};
      final visited = [for (final v in _visits) if (v['employeeId'] == plan['employeeId'] && v['visitDate'] == d['planDate']) '${v['${v['partyType']}Id']}'];
      final m = wanted.intersection(visited.toSet()).length, u = visited.where((id) => !wanted.contains(id)).length;
      planned += wanted.length;
      met += m;
      unplanned += u;
      done.add({'date': d['planDate'], 'planned': wanted.length, 'met': m, 'unplanned': u});
    }
    return {
      ...plan,
      'days': days,
      'names': {for (final kind in ['doctors', 'chemists', 'stockists']) for (final r in _parties[kind]!) r['id']: r['name'] ?? r['firmName']},
      'adherence': plan['status'] == 'draft' ? null : {'days': done, 'planned': planned, 'met': met, 'unplanned': unplanned, 'percent': planned == 0 ? null : (met / planned * 100).round()},
    };
  }

  Json _dashboard(String role) {
    final manager = role != 'mr' && role != 'hr';
    final today = apiDay(_today);
    final rows = role == 'mr' ? _visits.where((v) => v['employeeId'] == 'e1').toList() : _visits;
    int on(String day, [String? type]) => rows.where((v) => v['visitDate'] == day && (type == null || v['partyType'] == type)).length;
    final doctors = _parties['doctors']!.length;
    final covered = {for (final v in rows) if (v['partyType'] == 'doctor' && '${v['visitDate']}'.startsWith(today.substring(0, 7))) v['doctorId']}.length;
    int waiting(List<Json> list) => manager ? list.where((r) => r['status'] == 'submitted' && r['employeeId'] != 'e1').length : 0;
    return {
      'date': today,
      'today': {'visits': {for (final t in ['doctor', 'chemist', 'stockist']) t: on(today, t)}},
      'approvals': {'dcrs': waiting(_dcrs), 'tourPlans': waiting(_plans)},
      'doctorCoverage': {'covered': covered, 'total': doctors, 'percent': (covered / doctors * 100).round()},
      'trend': [for (var i = 13; i >= 0; i--) {'date': apiDay(_back(i)), 'visits': on(apiDay(_back(i)))}],
    };
  }
}
