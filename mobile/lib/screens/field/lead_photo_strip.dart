import 'dart:convert';

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// The photos saved with a lead. They are stored either as a web address or as
/// text holding the picture itself (what this app sends).
class LeadPhotoStrip extends StatelessWidget {
  const LeadPhotoStrip({super.key, required this.images});

  final List<String> images;

  static Widget? _picture(String src, {BoxFit fit = BoxFit.cover}) {
    if (src.startsWith('data:image/')) {
      final comma = src.indexOf(',');
      if (comma < 0) return null;
      try {
        return Image.memory(
          base64Decode(src.substring(comma + 1)),
          fit: fit,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => const _Broken(),
        );
      } catch (_) {
        return null;
      }
    }
    if (src.startsWith('http')) {
      return Image.network(
        src,
        fit: fit,
        errorBuilder: (_, _, _) => const _Broken(),
      );
    }
    return null;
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
          height: 92,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: shown.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) => GestureDetector(
              onTap: () => showDialog<void>(
                context: context,
                builder: (ctx) => Dialog(
                  insetPadding: const EdgeInsets.all(16),
                  child: InteractiveViewer(
                    child: _picture(shown[i], fit: BoxFit.contain)!,
                  ),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 92,
                  height: 92,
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
