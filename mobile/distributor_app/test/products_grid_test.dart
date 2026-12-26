import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vyapar_setu/data.dart';
import 'package:vyapar_setu/screens/products.dart';

OrderStore storeWith(List<Json> products) {
  final store = OrderStore(Api(baseUrl: 'https://api.test/api', client: MockClient((_) async => http.Response('{}', 200))));
  store.products = products;
  store.productsLoaded = true;
  return store;
}

Future<void> open(WidgetTester tester, OrderStore store) async {
  tester.view.physicalSize = const Size(360, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: ProductsScreen(store: store)));
  await tester.pumpAndSettle();
}

void main() {
  final products = <Json>[
    {'id': 'p1', 'name': 'Solar Inverter X', 'model': 'X1', 'sku': 'S-1', 'category': 'inverter'},
    {'id': 'p2', 'name': 'Battery B200', 'model': 'B2', 'sku': 'S-2', 'category': 'battery'},
    {'id': 'p3', 'name': 'Battery B300', 'model': 'B3', 'sku': 'S-3', 'category': 'battery'},
  ];

  testWidgets('products are a grid with a count, and a category chip narrows it', (tester) async {
    await open(tester, storeWith(products));
    expect(find.text('3 products'), findsOneWidget);
    expect(find.byType(ProductCard), findsNWidgets(3));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Battery'));
    await tester.pumpAndSettle();
    expect(find.text('2 products'), findsOneWidget);
    expect(find.text('Solar Inverter X'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pumpAndSettle();
    expect(find.byType(ProductCard), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('search works together with the category, and a card opens the product', (tester) async {
    await open(tester, storeWith(products));
    await tester.enterText(find.byType(TextField), 'b300');
    await tester.pump(const Duration(milliseconds: 400)); // the search waits for the typing to stop
    await tester.pumpAndSettle();
    expect(find.byType(ProductCard), findsOneWidget);
    await tester.tap(find.text('Battery B300'));
    await tester.pumpAndSettle();
    expect(find.text('B3 · S-3'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with no category on any product there are no chips', (tester) async {
    await open(tester, storeWith([
      {'id': 'p1', 'name': 'Plain product'}
    ]));
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.byType(ProductCard), findsOneWidget);
  });
}
