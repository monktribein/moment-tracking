import 'package:eco_core/eco_core.dart';
import 'package:eco_employee/screens/logistics/shipments_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> ship(String status, {String id = 's1'}) => {
      'id': id, 'shipmentNo': 'SH-0001', 'requestNo': 'PR-0045', 'status': status, 'distributorName': 'Sharma Traders', 'distributorCity': 'Mathura',
      'distributorMobile': '9876500000', 'distributorAddress': '12 Civil Lines', 'itemCount': 2, 'totalQuantity': 12, 'transporter': 'VRL', 'trackingNo': 'LR77',
      'expectedDate': '2026-12-30', 'assignedName': 'Amit',
      'items': [{'productSnapshot': {'name': 'Inverter PS1100'}, 'quantity': 4}],
      'logs': [{'toStatus': 'pending', 'action': 'created', 'at': '2026-12-20T05:00:00.000Z', 'actorName': 'Admin'}],
    };

class FakeLogisticsApi extends ApiClient {
  FakeLogisticsApi(this.status) : super(TokenStore());

  String status;
  final calls = <String>[];
  final bodies = <String, Object?>{};

  @override
  Future<Paged> page(String path, {Map<String, dynamic>? query}) async {
    calls.add('GET $path ${query?['status']}');
    final rows = query?['status'] == status ? [ship(status)] : <Map<String, dynamic>>[];
    return Paged(items: rows, page: 1, limit: 50, total: rows.length);
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    calls.add('GET $path');
    return ship(status);
  }

  @override
  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, String>? headers, bool auth = true}) async {
    calls.add('POST $path');
    bodies['POST $path'] = body;
    return {};
  }

  @override
  Future<dynamic> patch(String path, {Object? body}) async {
    calls.add('PATCH $path');
    bodies['PATCH $path'] = body;
    return {};
  }
}

Future<void> pump(WidgetTester tester, FakeLogisticsApi api, Widget home) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(api)],
    child: MaterialApp(theme: ecoTheme(), home: home),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the list shows the shipment of the first stage, and each tab asks its own status', (tester) async {
    final api = FakeLogisticsApi('pending');
    await pump(tester, api, const ShipmentsScreen());
    expect(find.text('SH-0001'), findsOneWidget);
    expect(find.text('Sharma Traders · Mathura'), findsOneWidget);
    expect(find.text('Order PR-0045 · 2 products · 12 units'), findsOneWidget);
    expect(api.calls, contains('GET /v1/logistics/shipments pending'));
    await tester.tap(find.text('On the way'));
    await tester.pumpAndSettle();
    expect(api.calls, contains('GET /v1/logistics/shipments dispatched'));
    expect(find.text('Nothing dispatched'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pending shipment can be dispatched or rejected, and Dispatch sends the entered details', (tester) async {
    final api = FakeLogisticsApi('pending');
    await pump(tester, api, const ShipmentDetailScreen(id: 's1'));
    expect(find.text('Dispatch'), findsOneWidget);
    expect(find.text('Reject'), findsOneWidget);
    expect(find.text('Mark as delivered'), findsNothing);
    await tester.tap(find.text('Dispatch'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Driver mobile (10 digits)'), '12345');
    await tester.enterText(find.widgetWithText(TextFormField, 'Transporter'), 'VRL');
    await tester.tap(find.widgetWithText(FilledButton, 'Dispatch'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a 10-digit mobile number'), findsOneWidget);
    expect(api.calls.where((c) => c.startsWith('POST')), isEmpty);
    await tester.enterText(find.widgetWithText(TextFormField, 'Driver mobile (10 digits)'), '9876543210');
    await tester.tap(find.widgetWithText(FilledButton, 'Dispatch'));
    await tester.pumpAndSettle();
    expect(api.calls, contains('POST /v1/logistics/shipments/s1/dispatch'));
    expect((api.bodies['POST /v1/logistics/shipments/s1/dispatch'] as Map)['transporter'], 'VRL');
    expect((api.bodies['POST /v1/logistics/shipments/s1/dispatch'] as Map)['driverPhone'], '9876543210');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a dispatched shipment is delivered only with who received it', (tester) async {
    final api = FakeLogisticsApi('dispatched');
    await pump(tester, api, const ShipmentDetailScreen(id: 's1'));
    expect(find.text('Dispatch'), findsNothing);
    await tester.ensureVisible(find.text('Mark as delivered'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark as delivered'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delivered'));
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsOneWidget);
    expect(api.calls.where((c) => c.startsWith('POST')), isEmpty);
    await tester.enterText(find.widgetWithText(TextFormField, 'Received by *'), 'Mohan');
    await tester.tap(find.widgetWithText(FilledButton, 'Delivered'));
    await tester.pumpAndSettle();
    expect(api.bodies['POST /v1/logistics/shipments/s1/deliver'], {'receivedBy': 'Mohan'});
  });

  testWidgets('a rejected shipment can be sent again, a delivered one has no actions', (tester) async {
    var api = FakeLogisticsApi('rejected');
    await pump(tester, api, const ShipmentDetailScreen(id: 's1'));
    await tester.ensureVisible(find.text('Send again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send again'));
    await tester.pumpAndSettle();
    expect(api.calls, contains('POST /v1/logistics/shipments/s1/redispatch'));
    api = FakeLogisticsApi('delivered');
    await pump(tester, api, const ShipmentDetailScreen(id: 's1'));
    for (final t in ['Dispatch', 'Mark as delivered', 'Send again', 'Reject']) {
      expect(find.text(t), findsNothing, reason: t);
    }
    expect(tester.takeException(), isNull);
  });
}
