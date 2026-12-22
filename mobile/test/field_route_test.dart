import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movement_tracking/api/api_client.dart';
import 'package:movement_tracking/api/api_service.dart';
import 'package:movement_tracking/models/route_day.dart';
import 'package:movement_tracking/screens/field/field_route_screen.dart';
import 'package:provider/provider.dart';

class _Api extends ApiService {
  _Api() : super(ApiClient());

  final asked = <String?>[];

  @override
  Future<RouteDay> fieldRouteDay([String? date]) async {
    asked.add(date);
    if (date == '2026-12-22') {
      return RouteDay.fromJson({
        'date': date,
        'totalKm': 12.4,
        'movingMinutes': 95,
        'idleMinutes': 130,
        'fixes': 48,
        'startedAt': '2026-12-22T04:30:00.000Z',
        'endedAt': '2026-12-22T12:00:00.000Z',
        'route': [
          {'lat': 27.49, 'lng': 77.67, 'recordedAt': '2026-12-22T04:30:00.000Z'},
          {'lat': 27.50, 'lng': 77.68, 'recordedAt': '2026-12-22T05:30:00.000Z'},
          {'lat': 27.51, 'lng': 77.69, 'recordedAt': '2026-12-22T06:30:00.000Z'},
        ],
        'timeline': [
          {'kind': 'move', 'startedAt': '2026-12-22T04:30:00.000Z', 'endedAt': '2026-12-22T05:30:00.000Z', 'minutes': 60, 'km': 6.2},
          {'kind': 'stop', 'startedAt': '2026-12-22T05:30:00.000Z', 'endedAt': '2026-12-22T06:30:00.000Z', 'minutes': 60, 'km': 0},
        ],
        'visited': [
          {'lat': 27.50, 'lng': 77.68, 'arrivedAt': '2026-12-22T05:30:00.000Z', 'leftAt': '2026-12-22T06:30:00.000Z', 'minutes': 60},
        ],
      });
    }
    return RouteDay.fromJson({'date': date, 'route': []});
  }
}

Widget _app(_Api api) => Provider<ApiService>.value(value: api, child: MaterialApp(home: FieldRouteScreen(today: DateTime(2026, 12, 22))));

Object newApi() => _Api();

void main() {
  setUp(() => TestWidgetsFlutterBinding.ensureInitialized());

  testWidgets('route: today\'s distance, times and timeline are shown, and the day can be changed', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _Api();
    await tester.pumpWidget(_app(api));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(api.asked, ['2026-12-22']);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('12.4 km'), findsOneWidget);
    expect(find.text('1 h 35 m'), findsOneWidget);
    expect(find.text('2 h 10 m'), findsOneWidget);
    expect(find.text('Travelled 6.2 km'), findsOneWidget);
    expect(find.text('Stopped'), findsWidgets);
    expect(find.byTooltip('Next day'), findsOneWidget);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_right)).onPressed, isNull);

    await tester.tap(find.byTooltip('Previous day'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(api.asked.last, '2026-12-21');
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.textContaining('No route was recorded'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('route: a failed load says why and offers to try again', (tester) async {
    final api = _FailingApi();
    await tester.pumpWidget(Provider<ApiService>.value(value: api, child: MaterialApp(home: FieldRouteScreen(today: DateTime(2026, 12, 22)))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('No internet'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(api.tries, 2);
  });
}

class _FailingApi extends ApiService {
  _FailingApi() : super(ApiClient());

  int tries = 0;

  @override
  Future<RouteDay> fieldRouteDay([String? date]) async {
    tries++;
    throw Exception('No internet');
  }
}
