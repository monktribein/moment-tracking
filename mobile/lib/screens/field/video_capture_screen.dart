import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../config/lead_video.dart';

/// A recorded video and how long it is.
class VideoClip {
  const VideoClip(this.file, this.seconds);
  final XFile file;
  final int seconds;
}

/// Records one video of up to [leadVideoMaxSeconds] inside the app, and stops by itself at the limit.
/// Pops with the [VideoClip], or null if the agent leaves without recording.
class VideoCaptureScreen extends StatefulWidget {
  const VideoCaptureScreen({super.key});

  @override
  State<VideoCaptureScreen> createState() => _VideoCaptureScreenState();
}

class _VideoCaptureScreenState extends State<VideoCaptureScreen> {
  CameraController? _camera;
  Timer? _tick;
  int _seconds = 0;
  bool _recording = false;
  bool _stopping = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _camera?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      final all = await availableCameras();
      if (all.isEmpty) throw CameraException('none', 'No camera found on this phone.');
      final back = all.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => all.first);
      // Medium quality keeps 30 seconds small enough to upload.
      final controller = CameraController(back, ResolutionPreset.medium, enableAudio: true, videoBitrate: leadVideoBitrate, audioBitrate: leadAudioBitrate);
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _camera = controller);
    } on CameraException catch (e) {
      if (mounted) setState(() => _error = e.code.toLowerCase().contains('denied') ? 'Camera or microphone access is off. Allow it in App Settings.' : 'Could not open the camera. ${e.description ?? ''}');
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not open the camera.');
    }
  }

  Future<void> _begin() async {
    final camera = _camera;
    if (camera == null || _recording) return;
    try {
      await camera.startVideoRecording();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not start recording. Try again.')));
      return;
    }
    setState(() {
      _recording = true;
      _seconds = 0;
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _seconds++);
      if (_seconds >= leadVideoMaxSeconds) _finish();
    });
  }

  Future<void> _finish() async {
    final camera = _camera;
    if (camera == null || !_recording || _stopping) return;
    _stopping = true;
    _tick?.cancel();
    try {
      final file = await camera.stopVideoRecording();
      if (mounted) Navigator.pop(context, VideoClip(file, _seconds.clamp(1, leadVideoMaxSeconds)));
    } catch (_) {
      _stopping = false;
      if (mounted) {
        setState(() => _recording = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The video could not be saved. Try again.')));
      }
    }
  }

  String _clock(int s) => '0:${s.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final ready = camera != null && camera.value.isInitialized;
    return PopScope(
      canPop: !_recording,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Stop the recording first.')));
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: const Text('Record video')),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: _error != null
                    ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 15))))
                    : ready
                        ? Center(child: CameraPreview(camera))
                        : const Center(child: CircularProgressIndicator(color: Colors.white)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
                child: Column(
                  children: [
                    Text(
                      '${_clock(_seconds)} / ${_clock(leadVideoMaxSeconds)}',
                      style: TextStyle(color: _recording ? Colors.redAccent : Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: _seconds / leadVideoMaxSeconds, minHeight: 4, color: Colors.redAccent, backgroundColor: Colors.white24),
                    const SizedBox(height: 6),
                    Text(
                      _recording ? 'Recording... it stops by itself at $leadVideoMaxSeconds seconds' : 'Up to $leadVideoMaxSeconds seconds. Tap the red button to start.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 20),
                child: GestureDetector(
                  onTap: !ready ? null : (_recording ? _finish : _begin),
                  child: Container(
                    width: 74,
                    height: 74,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      decoration: BoxDecoration(color: ready ? Colors.redAccent : Colors.white24, borderRadius: BorderRadius.circular(_recording ? 8 : 40)),
                      margin: EdgeInsets.all(_recording ? 14 : 0),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
