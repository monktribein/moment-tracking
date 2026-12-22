import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/shop_photo_service.dart';
import '../../theme/app_theme.dart';

/// The shop photos taken for a lead, before it is submitted.
class ShopPhotos extends ChangeNotifier {
  /// The server stores photos as text inside the lead, so keep the count small.
  static const maxPhotos = 5;

  final List<ShopPhoto> photos = [];
  bool busy = false;
  String? error;

  bool get isFull => photos.length >= maxPhotos;

  /// What goes into the lead's `images`.
  List<String> get dataUris => [for (final p in photos) p.dataUri];

  Future<void> add() async {
    if (busy || isFull) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final photo = await ShopPhotoService.capture();
      if (photo != null) photos.add(photo);
    } on ShopPhotoException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'The photo could not be taken. Try again.';
    }
    busy = false;
    notifyListeners();
  }

  void remove(ShopPhoto photo) {
    photos.remove(photo);
    notifyListeners();
  }
}

/// "Shop Photos": a grid of the pictures taken, each stamped with its location.
class ShopPhotosCard extends StatelessWidget {
  const ShopPhotosCard({super.key, required this.controller});

  final ShopPhotos controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final photos = controller.photos;
        final hasPhotos = photos.isNotEmpty;
        return Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: hasPhotos ? AppColors.success : AppColors.border,
              width: hasPhotos ? 1.5 : 1,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.storefront_rounded,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Shop Photos',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: hasPhotos
                            ? AppColors.successLight
                            : AppColors.primaryLight,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${photos.length}/${ShopPhotos.maxPhotos}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: hasPhotos
                              ? AppColors.success
                              : AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Take a photo of the shop. Its location and time are printed '
                  'on the picture.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final photo in photos)
                      _Thumb(
                        photo: photo,
                        onTap: () => _view(context, photo),
                        onRemove: () => controller.remove(photo),
                      ),
                    if (!controller.isFull)
                      _AddTile(busy: controller.busy, onTap: controller.add),
                  ],
                ),
                if (controller.error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.error_outline,
                          size: 16,
                          color: AppColors.danger,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            controller.error!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.danger,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _view(BuildContext context, ShopPhoto photo) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: InteractiveViewer(
                child: Image.memory(photo.jpeg, fit: BoxFit.contain),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(
                    Icons.location_on,
                    size: 16,
                    color: AppColors.danger,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${photo.coordinates} · '
                      '${DateFormat('dd MMM, h:mm a').format(photo.takenAt)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const double _tile = 92;

class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.photo,
    required this.onTap,
    required this.onRemove,
  });

  final ShopPhoto photo;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _tile,
      height: _tile,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: onTap,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(photo.jpeg, fit: BoxFit.cover),
              ),
            ),
          ),
          Positioned(
            left: 4,
            bottom: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.location_on, size: 11, color: Colors.white),
                  SizedBox(width: 2),
                  Text(
                    'Tagged',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 2,
            top: 2,
            child: InkWell(
              onTap: onRemove,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: const BoxDecoration(
                  color: AppColors.danger,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close, size: 13, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: _tile,
        height: _tile,
        decoration: BoxDecoration(
          color: AppColors.primaryLight,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: AppColors.primary.withValues(alpha: 0.4),
            width: 1.5,
          ),
        ),
        child: busy
            ? const Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_a_photo_rounded, color: AppColors.primary),
                  SizedBox(height: 4),
                  Text(
                    'Add photo',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
