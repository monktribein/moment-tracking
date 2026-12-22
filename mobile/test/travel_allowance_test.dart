import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movement_tracking/screens/field/travel_allowance_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget card(double km, {bool locked = false}) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: TravelAllowanceCard(distanceKm: km, userId: 'u1', locked: locked),
    ),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a bike is allowed for 50 km and not a metre more', () {
    expect(TravelMode.bike.allows(50), isTrue);
    expect(TravelMode.bike.allows(50.1), isFalse);
    expect(TravelMode.bus.allows(500), isTrue);
    expect(TravelMode.train.allows(500), isTrue);
  });

  testWidgets('within 50 km the bike is chosen and shows an amount', (tester) async {
    await tester.pumpWidget(card(20));
    await tester.pumpAndSettle();
    expect(find.text('₹60.00'), findsOneWidget); // 20 km x ₹3
    expect(find.byIcon(Icons.lock_rounded), findsNothing);
    expect(find.textContaining('Choose Bus or Train'), findsNothing);
  });

  testWidgets('over 50 km the bike is locked and Bus or Train must be chosen', (tester) async {
    await tester.pumpWidget(card(72));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
    expect(find.text('Max 50 km'), findsOneWidget);
    expect(find.text('—'), findsOneWidget); // no amount until a mode is chosen
    expect(find.textContaining('Choose Bus or Train'), findsOneWidget);

    await tester.tap(find.text('Train'));
    await tester.pumpAndSettle();
    expect(find.text('₹108.00'), findsOneWidget); // 72 km x ₹1.5
    expect(find.textContaining('Choose Bus or Train'), findsNothing);
  });

  testWidgets('the bike is dropped when the day passes 50 km', (tester) async {
    await tester.pumpWidget(card(48));
    await tester.pumpAndSettle();
    expect(find.text('₹144.00'), findsOneWidget);
    await tester.pumpWidget(card(53));
    await tester.pumpAndSettle();
    expect(find.text('—'), findsOneWidget);
    expect(find.textContaining('Bike is not allowed now'), findsOneWidget);
  });

  testWidgets('a locked card (shift over) cannot be changed', (tester) async {
    await tester.pumpWidget(card(72, locked: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bus'));
    await tester.pumpAndSettle();
    expect(find.text('—'), findsOneWidget);
  });
}
