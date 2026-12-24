import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:movement_tracking/services/location_service.dart';
import 'package:movement_tracking/widgets/lead_photos_field.dart';

void main() {
  locationTests();
  Future<void> show(WidgetTester tester, LeadPhotos photos, {Future<List<XFile>?> Function(BuildContext, int)? capture}) {
    return tester.pumpWidget(MaterialApp(
      home: Scaffold(body: LeadPhotosField(photos: photos, title: 'Shop Photos', capture: capture)),
    ));
  }

  testWidgets('the camera button takes 3 photos in one go', (tester) async {
    final photos = LeadPhotos();
    int? asked;
    await show(tester, photos, capture: (c, n) async {
      asked = n;
      return null;
    });
    expect(find.text('Take 3 photos'), findsOneWidget);
    await tester.tap(find.text('Take 3 photos'));
    await tester.pump();
    expect(asked, 3);
    expect(photos.isEmpty, true);
  });

  testWidgets('only the room left is asked for, and the label follows', (tester) async {
    final photos = LeadPhotos();
    for (var i = 0; i < 3; i++) {
      photos.add(XFile('a$i.jpg'));
    }
    int? asked;
    await show(tester, photos, capture: (c, n) async {
      asked = n;
      return null;
    });
    await tester.pump();
    expect(find.text('Take photo'), findsOneWidget);
    await tester.tap(find.text('Take photo'));
    await tester.pump();
    expect(asked, 2);
  });

  testWidgets('a full set disables the camera button', (tester) async {
    final photos = LeadPhotos(max: 3);
    for (var i = 0; i < 3; i++) {
      photos.add(XFile('a$i.jpg'));
    }
    await show(tester, photos);
    final button = tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Take photo'));
    expect(button.onPressed, isNull);
  });
}

void locationTests() {
  testWidgets('the first photo saves the live location, later photos do not change it', (tester) async {
    final photos = LeadPhotos();
    final first = LocationResult(latitude: 28.1, longitude: 77.2, accuracy: 5);
    expect(await photos.markFirstPhoto(known: first), true);
    expect(photos.where!.latitude, 28.1);
    await photos.markFirstPhoto(known: LocationResult(latitude: 1, longitude: 2));
    expect(photos.where!.latitude, 28.1);
  });

  testWidgets('with the option off no location is saved', (tester) async {
    final photos = LeadPhotos()..saveLocation = false;
    await photos.markFirstPhoto(known: LocationResult(latitude: 28.1, longitude: 77.2));
    expect(photos.where, isNull);
  });

  testWidgets('the Live location card shows the saved position and no long text or switch', (tester) async {
    final photos = LeadPhotos();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LeadPhotosField(photos: photos, title: 'Photos'))));
    expect(find.text('Live location'), findsOneWidget);
    expect(find.text('Not saved yet'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.textContaining('first photo'), findsNothing);
    await photos.markFirstPhoto(known: LocationResult(latitude: 28.62714, longitude: 77.37239));
    await tester.pump();
    expect(find.text('28.62714, 77.37239'), findsOneWidget);
  });
}
