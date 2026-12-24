import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

/// The phone's camera inside the app, for taking several photos in a row.
///
/// The system camera app is not used on purpose: on many phones it pushes this app out of memory, and the
/// agent came back to a closed screen with the photo lost. Here the app never leaves the screen.
///
/// Pops with the photos taken (empty list if the agent leaves without any).
class CameraCaptureScreen extends StatefulWidget {
  const CameraCaptureScreen({super.key, required this.count, this.title = 'Take photos'});

  /// How many photos to take in this go.
  final int count;
  final String title;

  @override
  State<CameraCaptureScreen> createState() => _CameraCaptureScreenState();
}

class _CameraCaptureScreenState extends State<CameraCaptureScreen> with WidgetsBindingObserver {
  CameraController? _camera;
  final List<XFile> _shots = [];
  String? _error;
  bool _busy = false;

  bool get _enough => _shots.length >= widget.count;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      camera.dispose();
      _camera = null;
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed) {
      _start();
    }
  }

  Future<void> _start() async {
    try {
      final all = await availableCameras();
      if (all.isEmpty) throw CameraException('none', 'No camera found on this phone.');
      final back = all.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => all.first);
      final controller = CameraController(back, ResolutionPreset.high, enableAudio: false);
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _camera = controller;
        _error = null;
      });
    } on CameraException catch (e) {
      if (mounted) {
        setState(() => _error = e.code.contains('Denied') || e.code.contains('denied') ? 'Camera access is off. Allow camera in App Settings.' : 'Could not open the camera. ${e.description ?? ''}');
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not open the camera.');
    }
  }

  Future<void> _shoot() async {
    final camera = _camera;
    if (camera == null || _busy || _enough) return;
    setState(() => _busy = true);
    try {
      final file = await camera.takePicture();
      if (mounted) setState(() => _shots.add(file));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Photo could not be taken. Try again.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _done() => Navigator.pop(context, List<XFile>.of(_shots));

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final ready = camera != null && camera.value.isInitialized;
    return PopScope(
      canPop: _shots.isEmpty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Keep these photos?'),
            content: Text('You have taken ${_shots.length} photo${_shots.length == 1 ? '' : 's'}.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Discard')),
              TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Keep')),
            ],
          ),
        );
        if (!mounted) return;
        Navigator.pop(this.context, leave == true ? List<XFile>.of(_shots) : <XFile>[]);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(widget.title)),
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
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: Text(
                  _enough ? 'All ${widget.count} photos taken' : 'Photo ${_shots.length + 1} of ${widget.count}',
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              SizedBox(
                height: 64,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final shot in _shots)
                      Padding(
                        padding: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
                        child: Stack(
                          children: [
                            ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.file(File(shot.path), width: 56, height: 56, fit: BoxFit.cover)),
                            Positioned(
                              top: 0,
                              right: 0,
                              child: GestureDetector(
                                onTap: () => setState(() => _shots.remove(shot)),
                                child: const CircleAvatar(radius: 9, backgroundColor: Colors.black87, child: Icon(Icons.close, size: 12, color: Colors.white, semanticLabel: 'Remove photo')),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const SizedBox(width: 90),
                    GestureDetector(
                      onTap: ready && !_enough ? _shoot : null,
                      child: Container(
                        width: 72,
                        height: 72,
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
                        child: Container(
                          decoration: BoxDecoration(shape: BoxShape.circle, color: ready && !_enough ? Colors.white : Colors.white24),
                          child: _busy ? const Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(strokeWidth: 2)) : null,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 90,
                      child: FilledButton(onPressed: _shots.isEmpty ? null : _done, child: Text(_enough ? 'Done' : 'Done (${_shots.length})')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
