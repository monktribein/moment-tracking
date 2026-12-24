import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import 'location_service.dart';

/// Why a photo could not be stamped. The message is meant to be shown as is.
class ShopPhotoException implements Exception {
  const ShopPhotoException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Prints where and when a photo was taken onto the picture itself.
///
/// Only for camera photos: a picture picked from the gallery was not taken
/// here, so it could not honestly carry this location.
class ShopPhotoService {
  /// Keeps a stamped photo small enough to upload quickly.
  static const maxBytes = 1500000;

  /// Longest side of the stored picture.
  static const maxSide = 1280;

  static final _stampTime = DateFormat('dd MMM yyyy, h:mm a');

  /// A stamped copy of [shot].
  static Future<XFile> stamp(XFile shot, {LocationResult? at}) async {
    final LocationResult where;
    try {
      where = at ?? await LocationService.getCurrentLocation();
    } catch (_) {
      throw const ShopPhotoException(
        'Photo added without the location stamp. Turn on GPS to stamp it.',
      );
    }
    final lines = [
      'Shop photo',
      '${where.latitude.toStringAsFixed(5)}, ${where.longitude.toStringAsFixed(5)}'
          '${where.accuracy != null ? '  (±${where.accuracy!.round()} m)' : ''}',
      _stampTime.format(DateTime.now()),
    ];
    final jpeg = await compute(
      _stampAndShrink,
      _StampJob(await shot.readAsBytes(), lines),
    );
    if (jpeg == null) {
      throw const ShopPhotoException(
        'Photo added without the location stamp.',
      );
    }
    final file = File(
      '${Directory.systemTemp.path}/shop_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await file.writeAsBytes(jpeg);
    return XFile(file.path);
  }
}

class _StampJob {
  const _StampJob(this.bytes, this.lines);
  final Uint8List bytes;
  final List<String> lines;
}

/// Shrinks the picture, draws the stamp along its bottom and re-encodes it small. Runs off the UI thread.
/// Public only so the test can call it without a camera.
@visibleForTesting
Uint8List? stampAndShrinkForTest(Uint8List bytes, List<String> lines) =>
    _stampAndShrink(_StampJob(bytes, lines));

Uint8List? _stampAndShrink(_StampJob job) {
  final decoded = img.decodeImage(job.bytes);
  if (decoded == null) return null;
  var image = img.bakeOrientation(decoded);
  if (image.width > ShopPhotoService.maxSide ||
      image.height > ShopPhotoService.maxSide) {
    image = img.copyResize(
      image,
      width: image.width >= image.height ? ShopPhotoService.maxSide : null,
      height: image.height > image.width ? ShopPhotoService.maxSide : null,
    );
  }

  // A dark band along the bottom, text on it, sized to the picture.
  final font = image.width >= 900 ? img.arial24 : img.arial14;
  final lineHeight = font.lineHeight + 4;
  final band = lineHeight * job.lines.length + 12;
  img.fillRect(
    image,
    x1: 0,
    y1: image.height - band,
    x2: image.width,
    y2: image.height,
    color: img.ColorRgba8(0, 0, 0, 170),
  );
  for (var i = 0; i < job.lines.length; i++) {
    img.drawString(
      image,
      job.lines[i],
      font: font,
      x: 12,
      y: image.height - band + 6 + i * lineHeight,
      color: img.ColorRgb8(255, 255, 255),
    );
  }

  // Lower the quality until it is small enough.
  for (final quality in [80, 70, 60, 50, 40]) {
    final out = Uint8List.fromList(img.encodeJpg(image, quality: quality));
    if (out.length <= ShopPhotoService.maxBytes) {
      return out;
    }
  }
  return null;
}
