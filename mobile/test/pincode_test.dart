import 'package:flutter_test/flutter_test.dart';
import 'package:movement_tracking/services/pincode_service.dart';

void main() {
  test('reads the areas of a PIN code', () {
    final places = PincodeService.parse('281001', [
      {
        'Status': 'Success',
        'PostOffice': [
          {'Name': 'Mathura', 'District': 'Mathura', 'State': 'Uttar Pradesh'},
          {'Name': 'Civil Lines', 'District': 'Mathura', 'State': 'Uttar Pradesh'},
        ],
      },
    ]);
    expect(places.map((p) => p.area), ['Civil Lines', 'Mathura']);
    expect(places.first.fullAddress, 'Civil Lines, Mathura, Uttar Pradesh - 281001');
    expect(PincodeService.parse('999999', [{'Status': 'Error', 'PostOffice': null}]), isEmpty);
  });

  test('keeps the typed street when the area changes', () {
    const first = 'Mathura, Uttar Pradesh - 281001';
    const second = 'Civil Lines, Mathura, Uttar Pradesh - 281001';
    final text = PincodeService.fillAddress('Shop 12', '', first);
    expect(text, 'Shop 12, $first');
    expect(PincodeService.fillAddress(text, first, second), 'Shop 12, $second');
  });
}
