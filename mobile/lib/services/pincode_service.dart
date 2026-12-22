import 'dart:convert';

import 'package:http/http.dart' as http;

/// One place a PIN code covers. [area] is empty until one is chosen.
class PincodePlace {
  final String pin;
  final String area;
  final String district;
  final String state;

  const PincodePlace({
    required this.pin,
    required this.area,
    required this.district,
    required this.state,
  });

  PincodePlace get withoutArea =>
      PincodePlace(pin: pin, area: '', district: district, state: state);

  /// "Krishna Nagar, Mathura, Uttar Pradesh - 281004"
  String get fullAddress =>
      '${[area, district, state].where((x) => x.isNotEmpty).join(', ')} - $pin';
}

/// PIN code lookup in India Post's directory (api.postalpincode.in: public, no key).
class PincodeService {
  static final Map<String, List<PincodePlace>> _cache = {};

  /// The areas of a 6-digit PIN, by name. Empty when it is not known; throws
  /// when the lookup fails.
  static Future<List<PincodePlace>> lookup(String pin) async {
    final known = _cache[pin];
    if (known != null) return known;
    final response = await http
        .get(Uri.parse('https://api.postalpincode.in/pincode/$pin'))
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw Exception('PIN code lookup failed (${response.statusCode})');
    }
    return _cache[pin] = parse(pin, jsonDecode(utf8.decode(response.bodyBytes)));
  }

  static List<PincodePlace> parse(String pin, dynamic data) {
    String clean(dynamic v) => '${v ?? ''}'
        .replaceAll(',', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final first = data is List && data.isNotEmpty ? data.first : null;
    final offices = first is Map ? first['PostOffice'] : null;
    final places = <String, PincodePlace>{};
    if (offices is List) {
      for (final o in offices.whereType<Map>()) {
        final place = PincodePlace(
          pin: pin,
          area: clean(o['Name']),
          district: clean(o['District']),
          state: clean(o['State']),
        );
        if (place.district.isEmpty || place.state.isEmpty) continue;
        places['${place.area}|${place.district}'.toLowerCase()] = place;
      }
    }
    return places.values.toList()..sort((a, b) => a.area.compareTo(b.area));
  }

  /// Puts [next] into the address, in place of the [previous] text filled in,
  /// else after what the agent typed (house no., street).
  static String fillAddress(String current, String previous, String next) {
    final text = current.trim();
    if (previous.isNotEmpty && text.contains(previous)) {
      return text.replaceFirst(previous, next);
    }
    final result = [text, next].where((x) => x.isNotEmpty).join(', ');
    return result.length > 300 ? current : result;
  }
}
