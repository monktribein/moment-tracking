import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:movement_tracking/services/shop_photo_service.dart';

/// A noisy picture, like a real photo (a flat one would compress to nothing).
Uint8List photo(int w, int h) {
  final image = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      image.setPixelRgb(x, y, (x * 7 + y * 3) % 256, (x * y) % 256, (x + y * 11) % 256);
    }
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 95));
}

void main() {
  const lines = ['Shop photo', '27.49240, 77.67370  (±8 m)', '19 Dec 2026, 3:42 PM'];

  test('a big phone photo is shrunk and fits what the server accepts', () {
    final out = stampAndShrinkForTest(photo(2600, 1800), lines)!;
    final decoded = img.decodeJpg(out)!;
    expect(decoded.width, lessThanOrEqualTo(ShopPhotoService.maxSide));
    expect(decoded.height, lessThanOrEqualTo(ShopPhotoService.maxSide));
    final encoded = ShopPhoto(
      jpeg: out,
      latitude: 27.4924,
      longitude: 77.6737,
      takenAt: DateTime(2026, 12, 19, 15, 42),
    ).dataUri;
    expect(encoded.startsWith('data:image/jpeg;base64,'), isTrue);
    expect(encoded.length, lessThanOrEqualTo(ShopPhotoService.maxEncodedLength));
  });

  test('the stamp darkens the bottom of the picture', () {
    final source = photo(800, 600);
    final plain = img.decodeJpg(source)!;
    final stamped = img.decodeJpg(stampAndShrinkForTest(source, lines)!)!;
    int bright(img.Image i, int y) {
      var sum = 0;
      for (var x = 0; x < i.width; x += 10) {
        final p = i.getPixel(x, y);
        sum += (p.r + p.g + p.b).toInt();
      }
      return sum;
    }

    // Near the very bottom the band is there; near the top nothing changed.
    expect(bright(stamped, stamped.height - 4), lessThan(bright(plain, plain.height - 4)));
    expect((bright(stamped, 20) - bright(plain, 20)).abs(), lessThan(bright(plain, 20) ~/ 6));
  });

  test('something that is not a picture is refused, not a crash', () {
    expect(stampAndShrinkForTest(Uint8List.fromList([1, 2, 3]), lines), isNull);
  });

  test('coordinates are shown to five decimals', () {
    final p = ShopPhoto(jpeg: Uint8List(1), latitude: 27.4924, longitude: 77.6737, takenAt: DateTime(2026));
    expect(p.coordinates, '27.49240, 77.67370');
  });
}
