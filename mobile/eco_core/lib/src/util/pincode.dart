import 'package:dio/dio.dart';

/// One place a PIN code covers. [area] is '' until one is known (a PIN usually covers several).
class PincodePlace {
  const PincodePlace({required this.pin, required this.area, required this.district, required this.state});

  final String pin;
  final String area;
  final String district;
  final String state;

  /// The same PIN, district and state without an area.
  PincodePlace get withoutArea => PincodePlace(pin: pin, area: '', district: district, state: state);
}

final Map<String, List<PincodePlace>> _cache = {};

/// The areas of a 6-digit PIN code, by name, from India Post's directory (api.postalpincode.in:
/// public, no key; the app's own token is not sent there). Empty when the PIN is not known;
/// throws when the lookup fails.
Future<List<PincodePlace>> lookupPincode(String pin) async {
  final known = _cache[pin];
  if (known != null) return known;
  final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 10), receiveTimeout: const Duration(seconds: 10)));
  try {
    final res = await dio.get<dynamic>('https://api.postalpincode.in/pincode/$pin');
    return _cache[pin] = parsePincodePlaces(pin, res.data);
  } finally {
    dio.close();
  }
}

/// Reads the directory's answer: `[{ PostOffice: [{ Name, District, State }] | null }]`.
List<PincodePlace> parsePincodePlaces(String pin, dynamic data) {
  String clean(dynamic v) => '${v ?? ''}'.replaceAll(',', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final first = data is List && data.isNotEmpty ? data.first : null;
  final offices = first is Map ? first['PostOffice'] : null;
  final places = <String, PincodePlace>{};
  if (offices is List) {
    for (final o in offices.whereType<Map>()) {
      final place = PincodePlace(pin: pin, area: clean(o['Name']), district: clean(o['District']), state: clean(o['State']));
      if (place.district.isNotEmpty && place.state.isNotEmpty) places['${place.area}|${place.district}'.toLowerCase()] = place;
    }
  }
  return places.values.toList()..sort((a, b) => a.area.compareTo(b.area));
}

/// Puts the looked-up area into an address without losing what was typed there (house no., street):
/// it replaces the [previous] area filled in, else goes at the end.
String fillArea(String current, String previous, String next, {int max = 300}) {
  final text = current.trim();
  String result;
  if (previous.isNotEmpty && text.contains(previous)) {
    result = text.replaceFirst(previous, next);
  } else {
    if (text.toLowerCase().contains(next.toLowerCase())) return current;
    result = [text, next].where((x) => x.isNotEmpty).join(', ');
  }
  result = result.trim().replaceFirst(RegExp(r',$'), '');
  return result.length > max ? current : result;
}
