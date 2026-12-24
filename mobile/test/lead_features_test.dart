import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:movement_tracking/api/api_client.dart';
import 'package:movement_tracking/api/api_service.dart';
import 'package:movement_tracking/config/lead_features.dart';
import 'package:movement_tracking/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _agent = {'id': 'agent-1', 'name': 'Test Agent', 'phone': '9000000001', 'role': 'field_agent'};
const _all = {'visitCheckIn': true, 'customerOtp': 'required', 'customerReview': 'optional'};

/// A server that answers sign-in and `/auth/me` with [features] (null: a server from before the visit steps).
class _Server {
  _Server(this.features);

  Map<String, dynamic>? features;
  bool offline = false;
  int asked = 0;

  AuthService signIn() => AuthService(ApiService(ApiClient(
        baseUrl: 'https://test.local/api',
        client: MockClient((req) async {
          if (offline) throw http.ClientException('No connection');
          if (req.url.path.endsWith('/auth/me')) asked++;
          final data = req.url.path.endsWith('/auth/login') ? {'token': 't1', 'user': _agent, 'features': ?features} : {..._agent, 'features': ?features};
          return http.Response(jsonEncode({'success': true, 'data': data}), 200, headers: {'content-type': 'application/json'});
        }),
      )));
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

Map<String, dynamic> _now() => LeadFeatures.current.toJson();
const _off = {'visitCheckIn': false, 'customerOtp': 'off', 'customerReview': 'off'};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LeadFeatures.current = const LeadFeatures();
  });

  test('anything the app does not know counts as off', () {
    expect(LeadFeatures.fromJson(null).toJson(), _off);
    expect(LeadFeatures.fromJson({'visitCheckIn': 'yes', 'customerOtp': 'soon', 'customerReview': 1}).toJson(), _off);
    expect(LeadFeatures.fromJson(_all).toJson(), _all);
  });

  test('sign-in brings the steps of the server, and signing out forgets them', () async {
    final auth = _Server({..._all}).signIn();
    await auth.loginField('9000000001', '1234');
    expect(_now(), _all);
    await auth.logout();
    expect(_now(), _off);
  });

  test('an older server says nothing: every step stays hidden', () async {
    await _Server(null).signIn().loginField('9000000001', '1234');
    expect(_now(), _off);
  });

  test('the next start uses the last answer at once, then asks the server again', () async {
    final server = _Server({..._all});
    await server.signIn().loginField('9000000001', '1234');
    LeadFeatures.current = const LeadFeatures(); // the app was closed

    server.features = {..._all, 'customerOtp': 'optional'};
    final next = server.signIn();
    await next.init();
    expect(_now(), _all);
    await _settle();
    expect(LeadFeatures.current.customerOtp, StepNeed.optional);
    expect(server.asked, 1);

    // Coming back to the app a moment later does not ask again.
    await next.refreshFeatures();
    expect(server.asked, 1);
  });

  test('starting without a connection keeps the last answer', () async {
    final server = _Server({..._all});
    await server.signIn().loginField('9000000001', '1234');
    LeadFeatures.current = const LeadFeatures();
    server.offline = true;
    final next = server.signIn();
    await next.init();
    await _settle();
    expect(next.isAuthenticated, true);
    expect(_now(), _all);
  });
}
