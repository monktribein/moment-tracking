import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:vyapar_setu/data.dart';
import 'package:vyapar_setu/demo/demo_server.dart';
import 'package:vyapar_setu/main.dart';
import 'package:vyapar_setu/screens/place_order.dart';

/// A 1x1 PNG.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

class _Picker extends ImagePickerPlatform {
  @override
  Future<XFile?> getImageFromSource({required ImageSource source, ImagePickerOptions options = const ImagePickerOptions()}) async => XFile.fromData(Uint8List.fromList(_png), name: 'receipt.png', mimeType: 'image/png');
}

/// The demo server with every write recorded; [fail] breaks the next call to a path once.
class _Server {
  final writes = <http.Request>[];
  final fail = <String>{};
  late final _demo = demoClient();

  http.Client get client => MockClient((req) async {
        final path = req.url.path.replaceFirst('/api', '');
        if (req.method != 'GET' && path.startsWith('/v1/purchase-requests')) writes.add(req);
        if (fail.remove('${req.method} $path')) return http.Response('{"message":"Server is busy"}', 503);
        return http.Response.fromStream(await _demo.send(http.Request(req.method, req.url)
          ..headers.addAll(req.headers)
          ..bodyBytes = req.bodyBytes));
      });

  List<String> get paths => [for (final w in writes) '${w.method} ${w.url.path.replaceFirst('/api/v1/purchase-requests', '')}'];
}

Future<_Server> _start(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final old = ImagePickerPlatform.instance;
  ImagePickerPlatform.instance = _Picker();
  addTearDown(() => ImagePickerPlatform.instance = old);
  final server = _Server();
  final session = Session(Api(client: server.client, baseUrl: 'https://demo.local/api'), vault: DemoVault()..write('t'), numbers: DemoBook());
  await tester.pumpWidget(DistributorApp(session: session));
  await session.restore();
  await tester.pumpAndSettle();
  return server;
}

Future<void> _pay(WidgetTester tester, {String amount = '24500.50', String utr = 'UTR 9988 77'}) async {
  await tester.enterText(find.widgetWithText(TextField, 'Amount paid'), amount);
  await tester.enterText(find.widgetWithText(TextField, 'UTR / reference number'), utr);
  await tester.ensureVisible(find.text('Add a screenshot or photo'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Add a screenshot or photo'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Choose a screenshot or photo'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a new order: products, payment with proof, then it is sent', (tester) async {
    final server = await _start(tester);
    await tester.tap(find.text('New order'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull); // nothing chosen
    await tester.tap(find.widgetWithText(OutlinedButton, 'Add').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('One more'));
    await tester.pumpAndSettle();
    expect(find.text('1 product · 2 units'), findsOneWidget);
    // Typing a large quantity instead of tapping it up.
    await tester.tap(find.text('2').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '25');
    await tester.tap(find.text('Set'));
    await tester.pumpAndSettle();
    server.fail.add('POST /v1/purchase-requests');
    await tester.tap(find.text('Continue to payment'));
    await tester.pumpAndSettle();
    expect(find.text('Server is busy'), findsOneWidget);
    await tester.tap(find.text('Continue to payment'));
    await tester.pumpAndSettle();
    expect(jsonDecode(server.writes.last.body), {'items': [{'productId': 'p1', 'quantity': 25}]});
    final keys = [for (final w in server.writes) w.headers['Idempotency-Key']];
    expect(keys[0], isNotNull);
    expect(keys[1], keys[0], reason: 'the same order sent again must not become two');

    await tester.tap(find.text('Send order'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the amount you paid.'), findsOneWidget);
    await _pay(tester);
    server.fail.add('POST /v1/purchase-requests/o9/submit');
    await tester.tap(find.text('Send order'));
    await tester.pumpAndSettle();
    // The payment is not sent a second time.
    await tester.tap(find.text('Try sending again'));
    await tester.pumpAndSettle();
    expect(find.text('Order sent'), findsOneWidget);
    expect(server.paths, ['POST ', 'POST ', 'POST /o9/payment-proof', 'POST /o9/submit', 'POST /o9/submit']);
    final form = latin1.decode(server.writes[2].bodyBytes);
    expect(form, allOf(contains('24500.50'), contains('name="method"'), contains('UTR 9988 77'), contains('filename="receipt.png"'), contains('image/png')));
    await tester.tap(find.text('Done').last);
    await tester.pumpAndSettle();
    expect(find.text('New order'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an order sent back is paid again and resubmitted', (tester) async {
    final server = await _start(tester);
    await tester.tap(find.text('1 order sent back: correct the payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send payment again'));
    await tester.pumpAndSettle();
    await _pay(tester);
    await tester.tap(find.text('Send order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done').last);
    await tester.pumpAndSettle();
    expect(server.paths, ['POST /o6/payment-proof', 'POST /o6/resubmit']);
    expect(find.text('Send payment again'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('products can be changed, and an order cancelled, until the company decides', (tester) async {
    final server = await _start(tester);
    await tester.tap(find.text('1 order sent back: correct the payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change products'));
    await tester.pumpAndSettle();
    expect(find.text('Chosen (2)'), findsOneWidget);
    await tester.tap(find.text('Chosen (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('One more').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save products'));
    await tester.pumpAndSettle();
    expect(server.paths, ['PATCH /o6/draft']);
    await tester.tap(find.text('Cancel order'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Cancel order').last);
    await tester.pumpAndSettle();
    expect(server.paths.last, 'POST /o6/cancel');
    expect(find.text('Cancel order'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a sent order shows where the goods are', (tester) async {
    await _start(tester);
    await tester.scrollUntilVisible(find.text('PR-1046'), 300, scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -140));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PR-1046'));
    await tester.pumpAndSettle();
    expect(find.text('Received by'), findsOneWidget);
    expect(find.text('VRL Logistics'), findsOneWidget);
    expect(find.text('Cancel order'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('only a login with purchases.create places orders', () {
    expect(mayPlaceOrders({'permissions': ['purchases.create']}), isTrue);
    expect(mayPlaceOrders({'permissions': ['purchases.view']}), isFalse);
    expect(mayPlaceOrders(null), isFalse);
  });
}
