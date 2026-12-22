import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api_service.dart';
import '../services/shop_photo_service.dart';
import '../theme/app_theme.dart';

/// Photos taken for a lead. They stay on the phone until [upload] is called.
class LeadPhotos extends ChangeNotifier {
  LeadPhotos({this.max = 5});

  final int max;
  final List<XFile> _files = [];

  /// Already uploaded files, so a retry after a failure doesn't send them again.
  final Map<String, String> _uploaded = {};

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
  });

  final LeadPhotos photos;
  final String title;

  /// Proof of a visit must be a new photo, not one from the gallery.
  final bool cameraOnly;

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
      if (source != ImageSource.camera) {
        photos.add(file);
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
                      : () => _pick(context, ImageSource.camera),
                  icon: const Icon(Icons.photo_camera, size: 18),
                  label: const Text('Take photo'),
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
