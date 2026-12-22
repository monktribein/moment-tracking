import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import 'location_service.dart';

/// One shop photo, with the place and time it was taken burned into the picture.
class ShopPhoto {
  ShopPhoto({
    required this.jpeg,
    required this.latitude,
    required this.longitude,
    required this.takenAt,
    this.accuracy,
  });

  /// The stamped picture, ready to show and to send.
  final Uint8List jpeg;
  final double latitude;
  final double longitude;
  final double? accuracy;
  final DateTime takenAt;

  /// The form the server stores a lead photo in (a string; the dashboard shows it).
  String get dataUri => 'data:image/jpeg;base64,${base64Encode(jpeg)}';

  String get coordinates =>
      '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
}

/// Why a photo could not be taken. The message is meant to be shown as is.
class ShopPhotoException implements Exception {
  const ShopPhotoException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Takes a shop photo with the camera and stamps where and when it was taken.
///
/// Only the camera is offered, never the gallery: a picture picked from the
/// gallery was not taken here, so it could not honestly carry this location.
class ShopPhotoService {
  /// The server accepts at most this many characters for one photo.
  static const maxEncodedLength = 1500000;

  /// Longest side of the stored picture; a phone photo is far bigger than needed.
  static const maxSide = 1280;

  static final _stampTime = DateFormat('dd MMM yyyy, h:mm a');

  /// Returns null when the agent closes the camera without taking a picture.
  static Future<ShopPhoto?> capture({ImagePicker? picker}) async {
    // Ask for the position while the camera is open, so there is no wait after.
    final located = LocationService.getCurrentLocation().then<LocationResult?>(
      (l) => l,
      onError: (Object e) => null,
    );

    final XFile? shot;
    try {
      shot = await (picker ?? ImagePicker()).pickImage(
        source: ImageSource.camera,
        maxWidth: 2000,
        imageQuality: 85,
      );
    } catch (e) {
      throw const ShopPhotoException(
        'The camera could not be opened. Allow camera access and try again.',
      );
    }
    if (shot == null) return null;

    final where = await located;
    if (where == null) {
      throw const ShopPhotoException(
        'Location is needed to tag the photo. Turn on GPS and take the photo again.',
      );
    }

    final takenAt = DateTime.now();
    final lines = [
      'Shop photo',
      '${where.latitude.toStringAsFixed(5)}, ${where.longitude.toStringAsFixed(5)}'
          '${where.accuracy != null ? '  (±${where.accuracy!.round()} m)' : ''}',
      _stampTime.format(takenAt),
    ];
    final jpeg = await compute(
      _stampAndShrink,
      _StampJob(await shot.readAsBytes(), lines),
    );
    if (jpeg == null) {
      throw const ShopPhotoException('That picture could not be read. Try again.');
    }
    return ShopPhoto(
      jpeg: jpeg,
      latitude: where.latitude,
      longitude: where.longitude,
      accuracy: where.accuracy,
      takenAt: takenAt,
    );
  }
}

class _StampJob {
  const _StampJob(this.bytes, this.lines);
  final Uint8List bytes;
  final List<String> lines;
}

/// Shrinks the picture, draws the stamp along its bottom and re-encodes it small
/// enough for the server. Runs off the UI thread.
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

  // Lower the quality until it fits what the server accepts (base64 is ~4/3).
  for (final quality in [80, 70, 60, 50, 40]) {
    final out = Uint8List.fromList(img.encodeJpg(image, quality: quality));
    if ((out.length * 4 / 3).ceil() + 30 <= ShopPhotoService.maxEncodedLength) {
      return out;
    }
  }
  return null;
}
