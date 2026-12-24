import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api_service.dart';
import '../screens/field/camera_capture_screen.dart';
import '../services/location_service.dart';
import '../services/shop_photo_service.dart';
import '../theme/app_theme.dart';

/// Photos taken for a lead. They stay on the phone until [upload] is called.
class LeadPhotos extends ChangeNotifier {
  LeadPhotos({this.max = 5});

  final int max;
  final List<XFile> _files = [];

  /// Already uploaded files, so a retry after a failure doesn't send them again.
  final Map<String, String> _uploaded = {};

  /// Save the agent's live position with the very first photo. Later photos do not change it.
  bool _saveLocation = true;
  bool get saveLocation => _saveLocation;
  set saveLocation(bool value) {
    _saveLocation = value;
    notifyListeners();
  }

  /// The agent's position when the first photo was added (null until then, or if it could not be read).
  LocationResult? where;
  bool locating = false;

  /// Reads the live position for the first photo, unless it was already read or the option is off.
  Future<bool> markFirstPhoto({LocationResult? known}) async {
    if (!_saveLocation || where != null) return true;
    locating = true;
    notifyListeners();
    try {
      where = known ?? await LocationService.getCurrentLocation();
      return true;
    } catch (_) {
      return false;
    } finally {
      locating = false;
      notifyListeners();
    }
  }

  List<XFile> get files => List.unmodifiable(_files);
  bool get isEmpty => _files.isEmpty;
  bool get isFull => _files.length >= max;

  void add(XFile file) {
    if (isFull) return;
    _files.add(file);
    notifyListeners();
  }

  void remove(XFile file) {
    _files.remove(file);
    notifyListeners();
  }

  /// Uploads every photo and returns their addresses, in order.
  Future<List<String>> upload(ApiService api, {bool fromCamera = false}) async {
    final urls = <String>[];
    for (final file in List.of(_files)) {
      final url =
          _uploaded[file.path] ??
          await api.fieldUploadPhoto(file.path, fromCamera: fromCamera);
      _uploaded[file.path] = url;
      urls.add(url);
    }
    return urls;
  }
}

/// Thumbnails of [photos] with buttons to add more.
class LeadPhotosField extends StatelessWidget {
  const LeadPhotosField({
    super.key,
    required this.photos,
    required this.title,
    this.cameraOnly = false,
    this.locationOption = true,
    this.shots = 3,
    this.capture,
  });

  final LeadPhotos photos;
  final String title;

  /// Proof of a visit must be a new photo, not one from the gallery.
  final bool cameraOnly;

  /// Shows the "save live location with the first photo" switch.
  final bool locationOption;

  /// How many photos one tap on the camera button takes in a row.
  final int shots;

  /// Takes [count] photos. Defaults to the in-app camera; a test gives its own.
  final Future<List<XFile>?> Function(BuildContext context, int count)? capture;

  Future<void> _takePhotos(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final count = shots < photos.max - photos.files.length ? shots : photos.max - photos.files.length;
    if (count <= 0) return;
    final taken = await (capture ?? _openCamera)(context, count);
    if (taken == null || taken.isEmpty) return;
    final first = photos.isEmpty;
    // Each photo carries the place and time. The position is read once for the whole set.
    LocationResult? where;
    try {
      where = await LocationService.getCurrentLocation();
    } catch (_) {}
    var unstamped = false;
    for (final file in taken) {
      try {
        photos.add(await ShopPhotoService.stamp(file, at: where));
      } on ShopPhotoException {
        photos.add(file);
        unstamped = true;
      }
    }
    if (unstamped) {
      messenger.showSnackBar(const SnackBar(content: Text('Photos added without the location stamp. Turn on GPS to stamp them.')));
    }
    if (locationOption && first && !await photos.markFirstPhoto(known: where)) {
      messenger.showSnackBar(const SnackBar(content: Text('Live location could not be saved. Turn on GPS and try again.')));
    }
  }

  static Future<List<XFile>?> _openCamera(BuildContext context, int count) =>
      Navigator.push<List<XFile>>(context, MaterialPageRoute(builder: (_) => CameraCaptureScreen(count: count)));

  Future<void> _pick(BuildContext context, ImageSource source) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 80,
      );
      if (file == null) return;
      final first = photos.isEmpty;
      if (source != ImageSource.camera) {
        photos.add(file);
        if (locationOption && first && !await photos.markFirstPhoto()) {
          messenger.showSnackBar(const SnackBar(content: Text('Live location could not be saved. Turn on GPS and try again.')));
        }
        return;
      }
      // Camera photos carry the place and time on the picture.
      try {
        photos.add(await ShopPhotoService.stamp(file));
      } on ShopPhotoException catch (e) {
        photos.add(file);
        messenger.showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            source == ImageSource.camera
                ? 'Could not open the camera. Allow camera access in App Settings.'
                : 'Could not open the gallery. Allow photo access in App Settings.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: photos,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '$title (${photos.files.length}/${photos.max})',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (!photos.isEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final file in photos.files)
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.file(
                          File(file.path),
                          width: 88,
                          height: 88,
                          fit: BoxFit.cover,
                        ),
                      ),
                      Positioned(
                        top: 2,
                        right: 2,
                        child: GestureDetector(
                          onTap: () => photos.remove(file),
                          child: const CircleAvatar(
                            radius: 12,
                            backgroundColor: Colors.black54,
                            child: Icon(
                              Icons.close,
                              size: 15,
                              color: Colors.white,
                              semanticLabel: 'Remove photo',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: photos.isFull
                      ? null
                      : () => _takePhotos(context),
                  icon: const Icon(Icons.photo_camera, size: 18),
                  label: Text(photos.max - photos.files.length >= shots ? 'Take $shots photos' : 'Take photo'),
                ),
              ),
              if (!cameraOnly) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: photos.isFull
                        ? null
                        : () => _pick(context, ImageSource.gallery),
                    icon: const Icon(Icons.photo_library, size: 18),
                    label: const Text('Gallery'),
                  ),
                ),
              ],
            ],
          ),
          if (locationOption) ...[
            const SizedBox(height: 12),
            _LiveLocationCard(photos: photos),
          ],
          if (photos.isEmpty && cameraOnly)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'At least one photo is required.',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Live location": filled in by itself when the first photo is added.
class _LiveLocationCard extends StatelessWidget {
  const _LiveLocationCard({required this.photos});

  final LeadPhotos photos;

  @override
  Widget build(BuildContext context) {
    final where = photos.where;
    final failed = where == null && !photos.locating && !photos.isEmpty;
    final color = where != null ? AppColors.success : (failed ? AppColors.danger : AppColors.muted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: where != null ? AppColors.successLight : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: where != null ? AppColors.success : AppColors.border),
      ),
      child: Row(
        children: [
          Icon(where != null ? Icons.location_on : Icons.location_searching, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Live location', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  photos.locating
                      ? 'Finding your location...'
                      : where != null
                          ? '${where.latitude.toStringAsFixed(5)}, ${where.longitude.toStringAsFixed(5)}'
                          : failed
                              ? 'Could not get the location. Turn on GPS and tap retry.'
                              : 'Not saved yet',
                  style: TextStyle(fontSize: 13, fontWeight: where != null ? FontWeight.w700 : FontWeight.w500, color: color),
                ),
              ],
            ),
          ),
          if (photos.locating)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          else if (where != null)
            const Icon(Icons.check_circle, color: AppColors.success)
          else if (failed)
            IconButton(tooltip: 'Retry location', onPressed: photos.markFirstPhoto, icon: const Icon(Icons.refresh)),
        ],
      ),
    );
  }
}
