import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Demo mode: `flutter run --dart-define=DEMO=true`. The app talks to this in-memory server instead of the
/// live API, so every screen shows sample records and nothing is read from or written to the real data.
/// Live builds leave DEMO off and never use this file. Any phone number and password sign in; a number
/// ending in 02 signs in as a supervisor.
const demoMode = bool.fromEnvironment('DEMO');

const _shops = [
  ('Radhe Guest House', 'Mathura', 'Shyam Sundar'), ('Hotel Brij Palace', 'Vrindavan', 'Mohan Lal'), ('Krishna Residency', 'Mathura', 'Dinesh Gupta'), ('Sharma Lodge', 'Agra', 'Rakesh Sharma'),
  ('Taj View Inn', 'Agra', 'Anil Verma'), ('Gopal Dharamshala', 'Vrindavan', 'Gopal Das'), ('Sunrise Hotel', 'Aligarh', 'Imran Khan'), ('Shree Ram Paying Guest', 'Hathras', 'Ramesh Chand'),
];

String _iso(int day, int hour, [int minute = 0]) => '2026-12-${day.toString().padLeft(2, '0')}T${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}:00.000Z';

Map<String, dynamic> _lead(int i) {
  const statuses = ['pending', 'completed', 'pending', 'converted', 'pending', 'completed', 'rejected', 'pending'];
  final s = _shops[i % 8];
  final status = statuses[i % 8];
  return {
    '_id': 'L${i + 1}', 'id': 'L${i + 1}', 'name': s.$1, 'status': status, 'interest': i % 4 == 3 ? 'Not Interested' : 'Interested',
    'notes': 'Owner wants a demo next week.', 'agentNotes': 'Owner wants a demo next week.',
    'capturedBy': 'u1', 'capturedByName': 'Ravi Kumar', 'capturedAt': _iso(21 - i, 6, 30),
    'location': {'address': '${12 + i} Station Road', 'city': s.$2, 'district': s.$2, 'state': 'Uttar Pradesh', 'pin': '28100${i % 9}', 'coordinates': {'lat': 27.49 + i * 0.01, 'lng': 77.67 + i * 0.01}},
    'contact': {'ownerName': s.$3, 'phone': '98765${(43210 + i * 37).toString().padLeft(5, '0')}'},
    'roomInventory': {'totalRooms': 12 + i * 2, 'roomPrice': 900 + i * 150},
    'images': <String>[],
    if (status == 'completed' || status == 'converted') 'completion': {'completedAt': _iso(21 - i, 11), 'byId': 'u1', 'byName': 'Ravi Kumar', 'note': 'Customer review: 5/5 - Very helpful and polite.\n\nVisited and explained the plan.', 'images': <String>[], 'location': {'lat': 27.49, 'lng': 77.67}},
  };
}

const _team = [('Ravi Kumar', 'field_agent'), ('Imran Khan', 'field_agent'), ('Pooja Singh', 'lead_executive'), ('Vikas Jain', 'field_agent'), ('Neha Gupta', 'document_verifier')];

Map<String, dynamic> _member(int i, Set<String> suspended) => {
      '_id': 't${i + 1}', 'name': _team[i].$1, 'role': _team[i].$2, 'phone': '98110${(20450 + i * 73)}', 'employeeCode': 'EMP${101 + i}', 'email': 'team${i + 1}@example.test', 'district': 'Mathura', 'state': 'Uttar Pradesh', //
      'status': suspended.contains('t${i + 1}') ? 'suspended' : 'active', 'leadCount': 18 - i * 3,
    };

Map<String, dynamic> _history({required bool distances}) => {
      'records': [
        for (var i = 0; i < 8; i++)
          {'_id': 'h$i', 'date': '2026-12-${(21 - i).toString().padLeft(2, '0')}', 'checkedIn': true, 'checkInTime': _iso(21 - i, 4, 10 + i), 'checkedOut': true, 'checkOutTime': _iso(21 - i, i == 3 ? 8 : 12, 30), 'totalWorkingMinutes': i == 3 ? 230 : 495 - i, 'status': i == 3 ? 'half_day' : 'present', if (distances) 'distanceKm': 9.4 + i * 1.7},
      ],
      'summary': {'totalDaysPresent': 8, 'totalWorkingHours': 61.5, if (distances) 'totalDistanceKm': 122.8},
    };

Object? _supervisor(String path, String id, Set<String> suspended, Set<String> gone, Map<String, String> q) {
  if (path.endsWith('/supervisor/dashboard')) return {'supervisor': {'name': 'Anita Rao', 'district': 'Mathura'}, 'totalAgents': 5 - gone.length, 'total': 84, 'pending': 21, 'approved': 30, 'rejected': 9, 'converted': 24};
  if (path.endsWith('/supervisor/agents')) return {'items': [for (var i = 0; i < 5; i++) if (!gone.contains('t${i + 1}')) _member(i, suspended)], 'total': 5 - gone.length};
  if (path.endsWith('/attendance/summary')) return {'summaryMap': {}, 'todayMap': {for (final i in [1, 2, 3]) 't$i': {'date': '2026-12-22', 'checkInTime': _iso(22, 4, 10 * i), if (i == 3) 'checkOutTime': _iso(22, 9)}}};
  if (path.endsWith('/tracking/live')) return [for (var i = 0; i < 2; i++) {'agentId': 't${i + 1}', 'agentName': _team[i].$1, 'lat': 27.4924 + i * 0.03, 'lng': 77.6737 + i * 0.04, 'minutesAgo': i * 22 + 1}];
  if (path.endsWith('/reset-password')) return {'id': id, 'temporaryPassword': '482913'};
  if (path.endsWith('/leads')) return {'items': [for (var i = 0; i < 5; i++) {..._lead(i), if (i == 2) ...{'assignedAgentId': 't2', 'assignedAgentName': 'Imran Khan'}}], 'total': 5};
  if (path.endsWith('/attendance')) return _history(distances: true);
  if (path.endsWith('/tracking')) {
    return {'day': {'date': q['date'], 'totalKm': 9.4, 'movingMinutes': 62, 'idleMinutes': 140, 'fixes': 80, 'startedAt': _iso(22, 4, 10), 'endedAt': _iso(22, 9), 'route': [for (var i = 0; i < 10; i++) {'lat': 27.4924 + i * 0.004, 'lng': 77.6737 + i * 0.005}], 'timeline': [{'kind': 'move', 'startedAt': _iso(22, 4, 10), 'endedAt': _iso(22, 5), 'minutes': 50, 'km': 9.4}], 'visited': <Object>[]}};
  }
  final i = (int.tryParse(id.replaceFirst('t', '')) ?? 1) - 1;
  return {..._member(i.clamp(0, 4), suspended), 'stats': {'total': 18, 'pending': 5, 'converted': 6}};
}

/// The in-memory server. Reads return sample records; writes are accepted and not kept.
http.Client demoClient() {
  final read = <String>{};
  // How many times the customer's review was asked about per lead: it is "done" on the third ask.
  final reviewChecks = <String, int>{};
  // The agent's open visit per lead (demo only): [checked in, checked out].
  final visits = <String, List<String?>>{};
  var supervisor = false;
  final gone = <String>{};
  // Leads a supervisor changed, by id: the new values are shown until the app closes.
  final edited = <String, Map<String, dynamic>>{};
  final suspended = <String>{'t4'};
  return MockClient((req) async {
    http.Response reply(Object? body, [int code = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), code, headers: {'content-type': 'application/json'});
    final path = req.url.path.replaceFirst(RegExp(r'^/api'), '');
    final q = req.url.queryParameters;
    Object? ok(Object? data) => {'success': true, 'data': data};

    if (path == '/lead-collection/auth/login') {
      supervisor = '${(jsonDecode(req.body) as Map)['phone']}'.endsWith('02');
      if (supervisor) return reply(ok({'token': 'demo-token', 'user': {'id': 's1', 'name': 'Anita Rao', 'phone': '9000000002', 'district': 'Mathura', 'state': 'Uttar Pradesh', 'role': 'field_supervisor', 'employeeCode': 'EMP100', 'email': 'anita@example.test'}}));
      return reply(ok({'token': 'demo-token', 'user': {'id': 'u1', 'name': 'Ravi Kumar', 'phone': '9000000001', 'district': 'Mathura', 'state': 'Uttar Pradesh', 'role': 'field_agent', 'employeeCode': 'EMP101', 'email': 'ravi@example.test'}}));
    }
    if (path.startsWith('/lead-collection/supervisor')) {
      final parts = path.split('/');
      final id = parts.length > 4 ? parts[4] : '';
      if (req.method == 'DELETE') gone.add(id);
      if (req.method == 'PUT') {
        final status = (jsonDecode(req.body) as Map)['status'];
        if (status == 'suspended') suspended.add(id);
        if (status == 'active') suspended.remove(id);
      }
      final data = _supervisor(path, id, suspended, gone, q);
      if (path.endsWith('/leads')) return reply(ok({'items': [for (final l in (data as Map)['items'] as List) edited[(l as Map)['_id']] ?? l], 'total': data['total']}));
      return reply(ok(data));
    }
    if (path.endsWith('/leads/field-agents')) return reply(ok([for (final i in [0, 1, 3]) _member(i, suspended)]));
    if (path.endsWith('/agent/attendance/history')) return reply(ok(_history(distances: false)));
    if (path.endsWith('/agent/tracking/history')) return reply(ok([for (var i = 0; i < 8; i++) {'date': '2026-12-${(21 - i).toString().padLeft(2, '0')}', 'totalKm': 9.4 + i * 1.7, 'fixes': 90}]));
    if (path.endsWith('/assign')) {
      final agent = (jsonDecode(req.body) as Map)['agentId'];
      final i = int.tryParse('$agent'.replaceFirst('t', ''));
      return reply(ok({..._lead(2), 'assignedAgentId': agent, 'assignedAgentName': i == null ? null : _team[i - 1].$1}));
    }
    if (req.method != 'GET') {
      if (path.endsWith('/uploads')) return reply(ok({'url': 'https://demo.local/photo.jpg'}));
      if (path.contains('/notifications/') && path.endsWith('/read')) read.add(path.split('/')[4]);
      if (path.endsWith('/notifications/read-all')) read.addAll(['n1', 'n2', 'n3']);
      if (path.endsWith('/tracking/fixes')) return reply(ok({'accepted': 1, 'rejected': 0, 'onDuty': true, 'summary': {'totalKm': 12.4}}));
      if (path.endsWith('/attendance/check-in')) return reply(ok({'checkedIn': true, 'checkInTime': _iso(22, 4, 30), 'date': '2026-12-22'}));
      if (path.endsWith('/attendance/check-out')) return reply(ok({'checkedIn': true, 'checkedOut': true, 'checkInTime': _iso(22, 4, 30), 'checkOutTime': _iso(22, 12, 30), 'distanceKm': 12.4}));
      if (path.endsWith('/check-in') || path.endsWith('/check-out')) {
        final key = path.split('/').reversed.elementAt(1);
        final now = DateTime.now().toUtc().toIso8601String();
        if (path.endsWith('/check-in')) {
          visits[key] = [now, null];
        } else {
          visits[key] = [visits[key]?.first ?? now, now];
        }
        return reply(ok({'checkedInAt': visits[key]![0], 'checkedOutAt': visits[key]![1]}));
      }
      if (path.endsWith('/send-otp')) return reply(ok({'sent': true, 'resendAfterSeconds': 30}));
      if (path.endsWith('/verify-otp')) {
        final body = req.body.isEmpty ? <String, dynamic>{} : jsonDecode(req.body) as Map<String, dynamic>;
        if ('${body['otp']}' == '123456') return reply(ok({'verified': true}));
        return reply({'success': false, 'message': 'That OTP is not correct. Ask the customer again.'}, 400);
      }
      if (path.endsWith('/review-request')) {
        reviewChecks.remove(path.replaceFirst('review-request', 'review-status'));
        return reply(ok({'sent': true, 'resendAfterSeconds': 30}));
      }
      if (path.endsWith('/complete')) {
        final body = req.body.isEmpty ? <String, dynamic>{} : jsonDecode(req.body) as Map<String, dynamic>;
        final id = int.tryParse(path.split('/').reversed.elementAt(1).replaceFirst('L', '')) ?? 1;
        final lead = _lead(id - 1);
        lead['completion'] = {
          'completedAt': _iso(22, 11), 'byId': 'u1', 'byName': 'Ravi Kumar', 'note': body['note'] ?? '', 'images': <String>[], 'location': (body['location'] ?? {'lat': 27.49, 'lng': 77.67}),
          'review': {'rating': 5, 'comment': 'Very helpful and polite visit.'},
          'otpVerified': true,
        };
        lead['status'] = 'pending';
        return reply(ok(lead));
      }
      if (path.endsWith('/agent/leads')) return reply(ok(_lead(0)));
      final lead = RegExp(r'/agent/leads/(L\d+)$').firstMatch(path)?.group(1);
      if (supervisor && lead != null && req.method == 'PUT') {
        final body = Map<String, dynamic>.from(jsonDecode(req.body) as Map);
        final base = {..._lead(int.parse(lead.substring(1)) - 1), if (lead == 'L3') ...{'assignedAgentId': 't2', 'assignedAgentName': 'Imran Khan'}, ...?edited[lead]};
        edited[lead] = {...base, ...body, for (final k in ['contact', 'location']) k: {...base[k] as Map, ...?(body[k] as Map?)}};
        return reply(ok(edited[lead]));
      }
      return reply(ok(_lead(0)));
    }

    if (path.endsWith('/review-status')) {
      final n = reviewChecks.update(path, (v) => v + 1, ifAbsent: () => 1);
      return reply(ok(n >= 3 ? {'status': 'done', 'rating': 5, 'comment': 'Very helpful and polite visit.', 'otpVerified': true} : {'status': 'waiting'}));
    }
    if (path.endsWith('/attendance/today')) {
      return reply(ok({'record': {'id': 'a1', 'date': '2026-12-22', 'checkedIn': true, 'checkedOut': false, 'checkInTime': _iso(22, 4, 30), 'distanceKm': 12.4, 'status': 'present'}}));
    }
    if (path.endsWith('/tracking/day')) {
      final date = q['date'] ?? '2026-12-22';
      return reply(ok({
        'date': date, 'totalKm': 12.4, 'movingMinutes': 74, 'idleMinutes': 126, 'fixes': 96, 'startedAt': _iso(22, 4, 35), 'endedAt': _iso(22, 12, 20),
        'route': [for (var i = 0; i < 12; i++) {'lat': 27.4924 + i * 0.004, 'lng': 77.6737 + i * 0.005 + (i.isEven ? 0.001 : 0), 'at': _iso(22, 4 + i % 8)}],
        'timeline': [
          {'kind': 'move', 'startedAt': _iso(22, 4, 35), 'endedAt': _iso(22, 5, 10), 'minutes': 35, 'km': 6.1},
          {'kind': 'stop', 'startedAt': _iso(22, 5, 10), 'endedAt': _iso(22, 6, 40), 'minutes': 90, 'km': 0},
          {'kind': 'move', 'startedAt': _iso(22, 6, 40), 'endedAt': _iso(22, 7, 20), 'minutes': 39, 'km': 6.3},
          {'kind': 'stop', 'startedAt': _iso(22, 7, 20), 'endedAt': _iso(22, 7, 56), 'minutes': 36, 'km': 0},
        ],
        'visited': [
          {'name': 'Radhe Guest House', 'lat': 27.5004, 'lng': 77.6797, 'arrivedAt': _iso(22, 5, 10), 'minutes': 90, 'address': 'Station Road, Mathura'},
          {'name': 'Hotel Brij Palace', 'lat': 27.5124, 'lng': 77.6897, 'arrivedAt': _iso(22, 7, 20), 'minutes': 36, 'address': 'Vrindavan Road'},
        ],
      }));
    }
    if (path.endsWith('/agent/notifications')) {
      final all = [
        for (final n in [
          ('n1', 'lead.assigned', 'New lead assigned', 'Krishna Residency was assigned to you.', 21),
          ('n2', 'lead.escalation_warning', 'Lead about to escalate', 'Sharma Lodge has been pending for a day and a half.', 20),
          ('n3', 'announcement', 'Office closed on Friday', 'Plan your visits around the holiday.', 18),
          ('n4', 'lead.completed', 'Lead completed', 'Radhe Guest House was marked complete.', 15),
        ])
          {'id': n.$1, 'event': n.$2, 'title': n.$3, 'body': n.$4, 'data': {'leadId': 'L3'}, 'isRead': read.contains(n.$1) || n.$1 == 'n4', 'createdAt': _iso(n.$5, 9)},
      ];
      final unread = all.where((n) => n['isRead'] == false).length;
      final shown = q['unread'] == 'true' ? all.where((n) => n['isRead'] == false).toList() : all;
      return reply({'success': true, 'data': shown, 'pagination': {'page': 1, 'limit': 20, 'total': shown.length}, 'unread': unread});
    }
    if (path.endsWith('/agent/leads')) {
      var leads = [for (var i = 0; i < 8; i++) edited['L${i + 1}'] ?? _lead(i)];
      final status = q['status'];
      if (status != null) leads = leads.where((l) => l['status'] == status).toList();
      final search = (q['search'] ?? '').toLowerCase();
      if (search.isNotEmpty) leads = leads.where((l) => '${l['name']}'.toLowerCase().contains(search)).toList();
      return reply(ok({'items': leads, 'total': leads.length}));
    }
    final m = RegExp(r'/agent/leads/L(\d+)$').firstMatch(path);
    if (m != null) {
      final lead = _lead(int.parse(m.group(1)!) - 1);
      final v = visits['L${m.group(1)}'];
      if (v != null) lead['visit'] = {'checkedInAt': v[0], 'checkedOutAt': v[1]};
      return reply(ok(lead));
    }
    return reply(ok(<String, dynamic>{}));
  });
}
