import 'package:flutter_test/flutter_test.dart';
import 'package:movement_tracking/api/api_client.dart';
import 'package:movement_tracking/api/api_service.dart';
import 'package:movement_tracking/demo/demo_server.dart';

void main() {
  test('demo server: sign-in, attendance, leads, notifications and the route day all parse', () async {
    final service = ApiService(ApiClient(baseUrl: 'https://demo.local/api', client: demoClient()));
    final login = await service.fieldLogin('9000000001', 'anything');
    expect(login['token'], 'demo-token');
    service.setToken('demo-token');

    final today = await service.fieldAttendanceToday();
    expect(today?.checkedIn, isTrue);

    final leads = await service.fieldGetLeads();
    expect(leads, hasLength(8));
    expect(leads.first.name, 'Radhe Guest House');
    expect((await service.fieldGetLeads(status: 'completed')).every((l) => l.status == 'completed'), isTrue);
    expect((await service.fieldGetLead('L3')).name, 'Krishna Residency');

    final notes = await service.fieldGetNotifications();
    expect(notes.items, hasLength(4));
    expect(notes.unread, 3);
    await service.fieldMarkNotificationRead('n1');
    expect((await service.fieldGetNotifications()).unread, 2);

    final day = await service.fieldRouteDay();
    expect(day.totalKm, 12.4);
    expect(day.route, isNotEmpty);
    expect(day.stops, hasLength(2));
    expect(day.legs, hasLength(4));

    final up = await service.fieldRecordFixes([{'lat': 27.49, 'lng': 77.67}]);
    expect(up.accepted, 1);
  });
}
