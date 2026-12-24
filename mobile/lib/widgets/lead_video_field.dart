import 'dart:io';

import 'package:flutter/material.dart';

import '../api/api_client.dart' show ApiException;
import '../api/api_service.dart';
import '../config/lead_video.dart';
import '../screens/field/video_capture_screen.dart';
import '../theme/app_theme.dart';

/// The one short video of a lead update. It stays on the phone until [upload] is called.
class LeadVideo extends ChangeNotifier {
  VideoClip? clip;
  int bytes = 0;
  String? _uploaded;

  bool get isEmpty => clip == null;

  Future<void> set(VideoClip value) async {
    clip = value;
    _uploaded = null;
    try {
      bytes = await File(value.file.path).length();
    } catch (_) {
      bytes = 0;
    }
    notifyListeners();
  }

  void clear() {
    clip = null;
    bytes = 0;
    _uploaded = null;
    notifyListeners();
  }

  /// Uploads the video (once) and returns its address, or null if there is none.
  Future<String?> upload(ApiService api) async {
    final c = clip;
    if (c == null) return null;
    if (bytes > leadVideoMaxBytes) {
      throw ApiException('The video is ${(bytes / 1048576).toStringAsFixed(1)} MB. The limit is ${leadVideoMaxBytes ~/ 1048576} MB. Record it again, a little shorter.');
    }
    return _uploaded ??= await api.fieldUploadPhoto(c.file.path);
  }
}

/// "Add video" card: record up to 30 seconds, see it listed, remove or record again.
class LeadVideoField extends StatelessWidget {
  const LeadVideoField({super.key, required this.video, this.record});

  final LeadVideo video;

  /// Records a clip. Defaults to the in-app recorder; a test gives its own.
  final Future<VideoClip?> Function(BuildContext context)? record;

  Future<void> _record(BuildContext context) async {
    final clip = await (record ?? (c) => Navigator.push<VideoClip>(c, MaterialPageRoute(builder: (_) => const VideoCaptureScreen())))(context);
    if (clip != null) await video.set(clip);
  }

  String _size(int b) => b >= 1048576 ? '${(b / 1048576).toStringAsFixed(1)} MB' : '${(b / 1024).round()} KB';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: video,
      builder: (context, _) {
        final clip = video.clip;
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.videocam, color: AppColors.primary),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('Video (required)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
                  Text('max $leadVideoMaxSeconds sec', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                ],
              ),
              const SizedBox(height: 10),
              if (clip != null)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(10)),
                  child: Row(
                    children: [
                      const Icon(Icons.play_circle_fill, size: 34, color: AppColors.success),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Video recorded · 0:${clip.seconds.toString().padLeft(2, '0')}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            if (video.bytes > 0) Text(_size(video.bytes), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                          ],
                        ),
                      ),
                      IconButton(tooltip: 'Remove video', onPressed: video.clear, icon: const Icon(Icons.delete_outline, color: AppColors.danger)),
                    ],
                  ),
                ),
              if (clip != null) const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _record(context),
                icon: const Icon(Icons.videocam, size: 18),
                label: Text(clip == null ? 'Record video' : 'Record again'),
              ),
              if (clip == null)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('A short clip of the shop or the work is required. It is saved with the photos when you save the update.', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ),
            ],
          ),
        );
      },
    );
  }
}
