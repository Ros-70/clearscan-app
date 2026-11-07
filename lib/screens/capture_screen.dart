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
/// Google's Document Scanner UI instead (see ModePickerScreen). Offers the
/// standard Android camera controls every phone supports (tap-to-focus,
/// exposure compensation, flash, highest available resolution) rather than
/// any OEM-specific API, which third-party apps can't hook into — see
/// DECISIONS.md.
class CaptureScreen extends StatefulWidget {
  final ScanSession session;
  const CaptureScreen({super.key, required this.session});

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen> {
  CameraController? _controller;
  bool _initError = false;
  FlashMode _flashMode = FlashMode.auto;
  double _minExposure = 0;
  double _maxExposure = 0;
  double _exposure = 0;
  Offset? _focusPoint;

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
      final controller = CameraController(back, ResolutionPreset.max, enableAudio: false);
      await controller.initialize();
      await controller.setFlashMode(_flashMode);
      final minExp = await controller.getMinExposureOffset();
      final maxExp = await controller.getMaxExposureOffset();
      if (!mounted) return;
      setState(() {
        _controller = controller;
        _minExposure = minExp;
        _maxExposure = maxExp;
      });
    } catch (_) {
      if (mounted) setState(() => _initError = true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null) return;
    final next = switch (_flashMode) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.always,
      FlashMode.always => FlashMode.torch,
      FlashMode.torch => FlashMode.off,
    };
    await controller.setFlashMode(next);
    if (!mounted) return;
    setState(() => _flashMode = next);
  }

  IconData get _flashIcon => switch (_flashMode) {
        FlashMode.off => Icons.flash_off,
        FlashMode.auto => Icons.flash_auto,
        FlashMode.always => Icons.flash_on,
        FlashMode.torch => Icons.highlight,
      };

  Future<void> _onTapToFocus(TapUpDetails details, BoxConstraints constraints) async {
    final controller = _controller;
    if (controller == null) return;
    final point = Offset(
      details.localPosition.dx / constraints.maxWidth,
      details.localPosition.dy / constraints.maxHeight,
    );
    setState(() => _focusPoint = details.localPosition);
    try {
      await controller.setFocusPoint(point);
      await controller.setExposurePoint(point);
    } catch (_) {
      // Not every device/lens supports manual focus/exposure points.
    }
  }

  Future<void> _onExposureChanged(double value) async {
    setState(() => _exposure = value);
    await _controller?.setExposureOffset(value);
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
        actions: [
          if (_controller != null)
            IconButton(
              icon: Icon(_flashIcon, color: Colors.white),
              tooltip: 'Flash: ${_flashMode.name}',
              onPressed: _toggleFlash,
            ),
        ],
      ),
      body: _initError
          ? const Center(
              child: Text('Could not access the camera.', style: TextStyle(color: Colors.white)),
            )
          : _controller == null || !_controller!.value.isInitialized
              ? const Center(child: CircularProgressIndicator())
              : LayoutBuilder(
                  builder: (context, constraints) {
                    return Stack(
                      children: [
                        Positioned.fill(
                          child: GestureDetector(
                            onTapUp: (d) => _onTapToFocus(d, constraints),
                            child: CameraPreview(_controller!),
                          ),
                        ),
                        if (_focusPoint != null)
                          Positioned(
                            left: _focusPoint!.dx - 24,
                            top: _focusPoint!.dy - 24,
                            child: IgnorePointer(
                              child: Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2),
                                ),
                              ),
                            ),
                          ),
                        if (_maxExposure > _minExposure)
                          Positioned(
                            right: 8,
                            top: 24,
                            bottom: 120,
                            child: RotatedBox(
                              quarterTurns: 3,
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(trackHeight: 2),
                                child: Slider(
                                  value: _exposure,
                                  min: _minExposure,
                                  max: _maxExposure,
                                  onChanged: _onExposureChanged,
                                ),
                              ),
                            ),
                          ),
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
                    );
                  },
                ),
    );
  }
}
