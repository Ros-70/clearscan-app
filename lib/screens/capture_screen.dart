import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../widgets/common.dart';

/// The camera for Plain photo mode. Takes any number of shots and returns
/// their temporary paths. Every control is always on screen; one the camera
/// doesn't support is shown disabled, so it's never a mystery where it went.
class CaptureScreen extends StatefulWidget {
  const CaptureScreen({super.key});

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

const _flashModes = [
  (FlashMode.off, Icons.flash_off, 'Off'),
  (FlashMode.auto, Icons.flash_auto, 'Auto'),
  (FlashMode.always, Icons.flash_on, 'On'),
  (FlashMode.torch, Icons.flashlight_on_outlined, 'Torch'),
];

class _CaptureScreenState extends State<CaptureScreen> with WidgetsBindingObserver {
  final _shots = <String>[];
  CameraController? _camera;
  String? _error;
  bool _opening = false;
  bool _busy = false;

  FlashMode _flash = FlashMode.off;
  (double, double) _exposureRange = (0, 0);
  double _exposure = 0;
  (double, double) _zoomRange = (1, 1);
  double _zoom = 1;
  double _zoomAtPinchStart = 1;
  Offset? _focus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera?.dispose();
    super.dispose();
  }

  /// Android takes the camera away from apps in the background, so let go of
  /// it when leaving and reopen it on return.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      final camera = _camera;
      if (camera == null) return;
      setState(() => _camera = null);
      camera.dispose();
    } else if (state == AppLifecycleState.resumed && _camera == null) {
      _open();
    }
  }

  Future<void> _open() async {
    if (_opening) return;
    _opening = true;
    setState(() => _error = null);
    CameraController? camera;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw CameraException('none', 'This phone has no camera available.');
      camera = CameraController(
        cameras.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cameras.first),
        ResolutionPreset.max,
        enableAudio: false,
      );
      await camera.initialize();
      // Separately, so one unsupported control doesn't disable the others.
      final exposure = await _range(camera.getMinExposureOffset, camera.getMaxExposureOffset, (0.0, 0.0));
      final zoom = await _range(camera.getMinZoomLevel, camera.getMaxZoomLevel, (1.0, 1.0));
      await _attempt(() => camera!.setFlashMode(_flash));
      if (!mounted) {
        await camera.dispose();
        return;
      }
      setState(() {
        _camera = camera;
        _exposureRange = exposure;
        _exposure = 0;
        _zoomRange = (zoom.$1, zoom.$2.clamp(zoom.$1, 10));
        _zoom = 1.0.clamp(_zoomRange.$1, _zoomRange.$2);
        _focus = null;
      });
    } on CameraException catch (e) {
      await camera?.dispose();
      if (!mounted) return;
      setState(() => _error = e.code.startsWith('CameraAccess')
          ? 'ClearScan needs permission to use the camera. Allow it in Android Settings → Apps → ClearScan → Permissions.'
          : 'The camera could not be opened. ${e.description ?? ''}');
    } catch (_) {
      await camera?.dispose();
      if (mounted) setState(() => _error = 'The camera could not be opened.');
    } finally {
      _opening = false;
    }
  }

  Future<(double, double)> _range(
      Future<double> Function() min, Future<double> Function() max, (double, double) fallback) async {
    try {
      final range = (await min(), await max());
      return range.$2 > range.$1 ? range : fallback;
    } on Exception {
      // The plugin lets raw PlatformExceptions through from some calls.
      return fallback;
    }
  }

  Future<bool> _attempt(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } on Exception {
      return false;
    }
  }

  Future<void> _setFlash(FlashMode mode) async {
    if (await _attempt(() => _camera!.setFlashMode(mode))) {
      if (mounted) setState(() => _flash = mode);
    } else if (mounted) {
      showMessage(context, 'This camera doesn\'t support that flash setting.');
    }
  }

  void _setExposure(double value) {
    setState(() => _exposure = value);
    _attempt(() => _camera!.setExposureOffset(value));
  }

  void _setZoom(double value) {
    final zoom = value.clamp(_zoomRange.$1, _zoomRange.$2);
    setState(() => _zoom = zoom);
    _attempt(() => _camera!.setZoomLevel(zoom));
  }

  Future<void> _focusAt(Offset position, Size size) async {
    final point = Offset(
      (position.dx / size.width).clamp(0, 1),
      (position.dy / size.height).clamp(0, 1),
    );
    setState(() => _focus = position);
    await _attempt(() => _camera!.setFocusPoint(point));
    await _attempt(() => _camera!.setExposurePoint(point));
    await Future<void>.delayed(const Duration(seconds: 1));
    if (mounted && _focus == position) setState(() => _focus = null);
  }

  Future<void> _shoot() async {
    setState(() => _busy = true);
    try {
      final shot = await _camera!.takePicture();
      if (mounted) setState(() => _shots.add(shot.path));
    } on Exception {
      if (mounted) showMessage(context, 'That photo didn\'t work. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close() async {
    if (_shots.isNotEmpty) {
      final ok = await confirm(
        context,
        title: 'Discard photos?',
        message: _shots.length == 1 ? 'The photo you took won\'t be saved.' : 'The ${_shots.length} photos you took won\'t be saved.',
        action: 'Discard',
      );
      if (!ok || !mounted) return;
    }
    if (mounted) Navigator.pop(context, const <String>[]);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _close();
        },
        child: Theme(
          data: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4F46E5), brightness: Brightness.dark)
                .copyWith(primary: Colors.white, onPrimary: Colors.black),
          ),
          child: Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(
              backgroundColor: Colors.black,
              leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: _close),
              title: const Text('Photo'),
            ),
            body: SafeArea(
              top: false,
              child: Column(children: [
                Expanded(child: Center(child: _viewfinder())),
                _controls(),
              ]),
            ),
          ),
        ),
      );

  Widget _viewfinder() {
    final camera = _camera;
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: _open, child: const Text('Try again')),
        ]),
      );
    }
    if (camera == null) return const CircularProgressIndicator();
    return CameraPreview(
      camera,
      child: LayoutBuilder(
        builder: (_, constraints) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _focusAt(d.localPosition, constraints.biggest),
          onScaleStart: (_) => _zoomAtPinchStart = _zoom,
          onScaleUpdate: (d) {
            if (d.pointerCount > 1) _setZoom(_zoomAtPinchStart * d.scale);
          },
          child: Stack(children: [
            if (_focus != null)
              Positioned(
                left: _focus!.dx - 32,
                top: _focus!.dy - 32,
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.amber, width: 2)),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _controls() {
    final ready = _camera != null;
    final ev = _exposure.abs() < 0.05 ? '0' : '${_exposure > 0 ? '+' : ''}${_exposure.toStringAsFixed(1)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SegmentedButton<FlashMode>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: [
            for (final (mode, icon, label) in _flashModes)
              ButtonSegment(value: mode, icon: Icon(icon, size: 18), label: Text(label), tooltip: 'Flash: $label'),
          ],
          selected: {_flash},
          onSelectionChanged: ready ? (s) => _setFlash(s.single) : null,
        ),
        _slider('Exposure', _exposure, _exposureRange, ev, ready ? _setExposure : null),
        _slider('Zoom', _zoom, _zoomRange, '${_zoom.toStringAsFixed(1)}×', ready ? _setZoom : null),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Align(alignment: Alignment.centerLeft, child: _lastShot())),
          Semantics(
            button: true,
            label: 'Take photo',
            child: InkResponse(
              onTap: ready && !_busy ? _shoot : null,
              radius: 44,
              child: Container(
                width: 72,
                height: 72,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
                child: DecoratedBox(
                  decoration: BoxDecoration(shape: BoxShape.circle, color: ready && !_busy ? Colors.white : Colors.white38),
                ),
              ),
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _shots.isEmpty || _busy ? null : () => Navigator.pop(context, _shots),
                child: Text(_shots.isEmpty ? 'Done' : 'Done (${_shots.length})'),
              ),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _lastShot() {
    if (_shots.isEmpty) return const SizedBox(width: 56);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.file(File(_shots.last), width: 56, height: 56, cacheWidth: 200, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const Icon(Icons.photo)),
    );
  }

  Widget _slider(String label, double value, (double, double) range, String shown, ValueChanged<double>? onChanged) {
    final supported = range.$2 > range.$1;
    return Row(children: [
      SizedBox(width: 72, child: Text(label)),
      Expanded(
        child: Slider(
          value: supported ? value.clamp(range.$1, range.$2) : 0,
          min: supported ? range.$1 : 0,
          max: supported ? range.$2 : 1,
          semanticFormatterCallback: (_) => '$label $shown',
          onChanged: supported ? onChanged : null,
        ),
      ),
      SizedBox(width: 44, child: Text(supported ? shown : 'n/a', textAlign: TextAlign.end)),
    ]);
  }
}
