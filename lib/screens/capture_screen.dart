import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/scan_session.dart';
import '../services/image_filters.dart';
import 'pages_screen.dart';

/// Plain camera capture used only by Photo mode — no corner overlay, no
/// crop step, matching the HTML prototype. Document/Business card modes use
/// Google's Document Scanner UI instead (see ModePickerScreen).
class CaptureScreen extends StatefulWidget {
  final ScanSession session;
  const CaptureScreen({super.key, required this.session});

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen> {
  CameraController? _controller;
  bool _initError = false;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() => _initError = true);
        return;
      }
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(back, ResolutionPreset.high, enableAudio: false);
      await controller.initialize();
      if (!mounted) return;
      setState(() => _controller = controller);
    } catch (_) {
      if (mounted) setState(() => _initError = true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final shot = await controller.takePicture();
    if (!mounted) return;

    final filter = await _pickFilter();
    if (filter == null) return;

    final docsDir = await getApplicationDocumentsDirectory();
    final pagesDir = Directory(p.join(docsDir.path, 'pages'));
    await pagesDir.create(recursive: true);
    final destPath = p.join(pagesDir.path, '${DateTime.now().microsecondsSinceEpoch}.jpg');

    final saved = await ImageFilters.applyAndSave(File(shot.path), filter, destPath);
    widget.session.pageImagePaths.add(saved.path);

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => PagesScreen(session: widget.session)),
    );
  }

  Future<ScanFilter?> _pickFilter() {
    return showModalBottomSheet<ScanFilter>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: ScanFilter.values
              .map(
                (f) => ListTile(
                  title: Text(f.label),
                  onTap: () => Navigator.of(context).pop(f),
                ),
              )
              .toList(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: _initError
          ? const Center(
              child: Text('Could not access the camera.', style: TextStyle(color: Colors.white)),
            )
          : _controller == null || !_controller!.value.isInitialized
              ? const Center(child: CircularProgressIndicator())
              : Stack(
                  children: [
                    Positioned.fill(child: CameraPreview(_controller!)),
                    Positioned(
                      bottom: 24,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: GestureDetector(
                          onTap: _capture,
                          child: Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white,
                              border: Border.all(color: Colors.grey, width: 4),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
