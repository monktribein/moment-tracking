import 'package:flutter_test/flutter_test.dart';
import 'package:movement_tracking/models/lead.dart';

LeadLocation loc(String address, String city, String district, String state) => LeadLocation.fromJson({'address': address, 'city': city, 'district': district, 'state': state});

void main() {
  test('a city that is also the district is shown once', () {
    expect(loc('Station Road', 'Mathura', 'mathura', 'Uttar Pradesh').formattedAddress, 'Station Road, Mathura, Uttar Pradesh');
  });

  test('different city and district are both shown, empty parts are skipped', () {
    expect(loc('', 'Vrindavan', 'Mathura', 'Uttar Pradesh').formattedAddress, 'Vrindavan, Mathura, Uttar Pradesh');
    expect(loc('', '', '', '').formattedAddress, '');
  });
}
