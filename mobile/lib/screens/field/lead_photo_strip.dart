import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// The photos saved with a lead. They are stored either as a web address or as
/// text holding the picture itself (what this app sends).
class LeadPhotoStrip extends StatelessWidget {
  const LeadPhotoStrip({super.key, required this.images});

  final List<String> images;

  /// The width and height of a small picture in the row.
  static const double _small = 92;

  static Widget? _picture(String src, {bool large = false}) {
    if (src.startsWith('data:image/')) {
      final comma = src.indexOf(',');
      if (comma < 0) return null;
      try {
        final picture = Image.memory(
          base64Decode(src.substring(comma + 1)),
          fit: large ? BoxFit.contain : BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => const _Broken(),
        );
        return large ? InteractiveViewer(child: picture) : picture;
      } catch (_) {
        return null;
      }
    }
    if (!src.startsWith('http')) return null;
    return large
        ? ZoomPhoto(src, color: AppColors.primary)
        : NetPhoto(src, width: _small, height: _small);
  }

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final src in images)
        if (_picture(src) != null) src,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              Icons.photo_library_outlined,
              size: 16,
              color: AppColors.muted,
            ),
            const SizedBox(width: 6),
            Text(
              'Photos (${shown.length})',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: _small,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: shown.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) => GestureDetector(
              onTap: () => showDialog<void>(
                context: context,
                builder: (ctx) => Dialog(
                  insetPadding: const EdgeInsets.all(16),
                  child: _picture(shown[i], large: true),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: _small,
                  height: _small,
                  child: _picture(shown[i]),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Broken extends StatelessWidget {
  const _Broken();

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Color(0xFFF1F5F9),
    child: Center(
      child: Icon(Icons.broken_image_outlined, color: AppColors.faint),
    ),
  );
}
