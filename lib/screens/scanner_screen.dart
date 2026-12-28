import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart' show FlashMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/auto_shutter.dart';
import '../services/native.dart';
import '../widgets/camera_controls.dart';
import '../widgets/common.dart';
import 'crop_screen.dart';

/// ClearScan's own document scanner. It outlines the page live, takes the photo
/// by itself once the page is still, and flattens it in the background while
/// the next page is being lined up. Returns the pages, or none if cancelled.
class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

/// Below this, the user is shown the edges to confirm before saving.
const _sureEnough = 0.8;

/// Longest wait for a photo.
const _patience = Duration(seconds: 12);

class _Shot {
  final Future<CapturedPage> page;
  CapturedPage? done;
  _Shot(this.page) {
    page.then((p) => done = p, onError: (_) {});
  }

  void discard() => page.then((p) => p.deleteFiles()).ignore();
}

class _ScannerScreenState extends State<ScannerScreen> with WidgetsBindingObserver {
  static const _autoKey = 'scanner_auto';
  final _camera = ScannerCamera();
  final _scanner = PageScanner();
  final _shutter = AutoShutter();
  final _shots = <_Shot>[];

  StreamSubscription<PageSighting>? _sightings;
  CameraAbilities? _abilities;
  bool? _allowed;
  String? _error;
  PageSighting? _seen;
  bool _capturing = false;
  bool _finishing = false;
  FlashMode _flash = FlashMode.off;
  double _exposure = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) setState(() => _shutter.automatic = prefs.getBool(_autoKey) ?? true);
    });
    // The camera, outline and page corners all assume an upright screen.
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _usePermission(_camera.requestPermission());
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations([]);
    WidgetsBinding.instance.removeObserver(this);
    _sightings?.cancel();
    _camera.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The user may be coming back from Android's settings. Only look: asking
    // again here would reopen the question the moment it is declined.
    if (state == AppLifecycleState.resumed && _allowed == false) _usePermission(_camera.hasPermission());
  }

  Future<void> _usePermission(Future<bool> answer) async {
    final allowed = await answer;
    if (!mounted) return;
    setState(() => _allowed = allowed);
    if (allowed) await _start();
  }

  Future<void> _start() async {
    try {
      final abilities = await _camera.start();
      if (!mounted) {
        await _camera.stop();
        return;
      }
      setState(() => _abilities = abilities);
      _sightings ??= _camera.sightings.listen(_onSighting, onError: (Object e) {
        // Without live edges the shutter button still works.
        if (mounted) setState(() => _seen = null);
      });
      if (_flash != FlashMode.off) await _camera.setFlash(_flash.name);
      if (_exposure != 0) await _camera.setExposure(_exposure);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = describeError(e));
    }
  }

  void _onSighting(PageSighting frame) {
    if (!mounted || _capturing || _finishing || ModalRoute.of(context)?.isCurrent != true) return;
    final shoot = _shutter.update(frame);
    setState(() => _seen = frame);
    if (shoot) _shoot();
  }

  Future<void> _shoot() async {
    if (_capturing) return;
    final seen = _seen;
    setState(() => _capturing = true);
    _shutter.taken(seen?.corners, seen?.time ?? 0);
    try {
      final photo = await _camera.capture().timeout(_patience);
      HapticFeedback.mediumImpact();
      final shot = _Shot(_scanner.scan(photo));
      shot.page.whenComplete(() {
        if (mounted) setState(() {});
      }).ignore();
      if (mounted) setState(() => _shots.add(shot));
    } on TimeoutException {
      // A stalled camera never recovers by itself, so open it afresh.
      _shutter.forget();
      if (!mounted) return;
      showMessage(context, 'The camera stopped responding and was restarted. Please try again.');
      await _start();
    } on PlatformException catch (e) {
      _shutter.forget();
      if (mounted) showMessage(context, describeError(e));
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  void _undo() {
    _shutter.forget();
    setState(() => _shots.removeLast().discard());
  }

  Future<void> _fromGallery() async {
    try {
      final pictures = await _scanner.pickImages();
      if (!mounted) return;
      setState(() => _shots.addAll([for (final p in pictures) _Shot(_scanner.scan(p))]));
      if (pictures.isNotEmpty) await _finish();
    } on PlatformException catch (e) {
      if (mounted) showMessage(context, describeError(e));
    }
  }

  Future<void> _finish() async {
    setState(() => _finishing = true);
    await _camera.stop(); // leaves the phone's full speed for the pages
    final pages = <CapturedPage>[];
    var failed = 0;
    for (final shot in _shots) {
      try {
        pages.add(await shot.page);
      } catch (_) {
        failed++;
      }
    }
    for (var i = 0; i < pages.length; i++) {
      final page = pages[i];
      if (page.confidence >= _sureEnough || !mounted) continue;
      final checked = await Navigator.push(
        context,
        MaterialPageRoute<CapturedPage>(
          builder: (_) => CropScreen(page: page, title: 'Check page ${i + 1}', note: 'The edges weren\'t clear here.'),
        ),
      );
      if (checked == null) continue;
      pages[i] = checked;
      if (page.path != page.photo) File(page.path).delete().ignore();
    }
    if (!mounted) return;
    if (pages.isEmpty) {
      setState(() {
        _finishing = false;
        _abilities = null;
        _shots.clear();
        _shutter.forget();
      });
      await _start();
      if (!mounted) return;
      showMessage(context, 'Those pictures couldn\'t be read.');
      return;
    }
    if (failed > 0) showMessage(context, failed == 1 ? 'One page couldn\'t be read.' : '$failed pages couldn\'t be read.');
    Navigator.pop(context, pages);
  }

  Future<void> _close() async {
    if (_shots.isNotEmpty) {
      final ok = await confirm(
        context,
        title: 'Discard pages?',
        message: _shots.length == 1 ? 'The page you scanned won\'t be saved.' : 'The ${_shots.length} pages you scanned won\'t be saved.',
        action: 'Discard',
      );
      if (!ok || !mounted) return;
      for (final shot in _shots) {
        shot.discard();
      }
    }
    if (mounted) Navigator.pop(context, const <CapturedPage>[]);
  }

  Future<void> _setAutomatic(bool on) async {
    setState(() => _shutter.automatic = on);
    await (await SharedPreferences.getInstance()).setBool(_autoKey, on);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && !_finishing) _close();
        },
        child: Theme(
          data: cameraTheme,
          child: Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(
              backgroundColor: Colors.black,
              leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: _finishing ? null : _close),
              title: const Text('Scan'),
              actions: [
                IconButton(
                  tooltip: 'Use pictures from this phone',
                  icon: const Icon(Icons.photo_library_outlined),
                  onPressed: _finishing || _capturing ? null : _fromGallery,
                ),
                const Text('Auto'),
                Switch(value: _shutter.automatic, onChanged: _finishing ? null : _setAutomatic),
                const SizedBox(width: 8),
              ],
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
    if (_finishing) {
      return const Column(mainAxisSize: MainAxisSize.min, children: [
        CircularProgressIndicator(),
        SizedBox(height: 16),
        Text('Preparing your pages…'),
      ]);
    }
    final problem = _error ??
        (_allowed == false
            ? 'ClearScan needs permission to use the camera. Allow it in Android Settings → Apps → ClearScan → Permissions.'
            : null);
    if (problem != null) {
      return Padding(padding: const EdgeInsets.all(32), child: Text(problem, textAlign: TextAlign.center));
    }
    final abilities = _abilities;
    if (abilities == null) return const CircularProgressIndicator();
    final hint = _capturing ? ScanHint.busy : _shutter.hint;
    return AspectRatio(
      aspectRatio: 3 / 4,
      child: Stack(fit: StackFit.expand, children: [
        RotatedBox(quarterTurns: abilities.quarterTurns, child: Texture(textureId: abilities.texture)),
        LayoutBuilder(
          builder: (_, box) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _camera.focus(Offset(d.localPosition.dx / box.maxWidth, d.localPosition.dy / box.maxHeight)),
            child: CustomPaint(
              painter: _OutlinePainter(
                (_seen?.confidence ?? 0) >= AutoShutter.minConfidence ? _seen!.corners : null,
                steady: hint == ScanHint.hold || hint == ScanHint.ready,
              ),
            ),
          ),
        ),
        Align(
          alignment: const Alignment(0, 0.92),
          child: Semantics(
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(20)),
              child: Text(hint.message),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _controls() {
    final abilities = _abilities;
    final ready = abilities != null && !_finishing;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        FlashPicker(
          selected: _flash,
          onChanged: ready && abilities.hasFlash
              ? (mode) {
                  setState(() => _flash = mode);
                  _camera.setFlash(mode.name);
                }
              : null,
        ),
        CameraSlider(
          'Exposure',
          _exposure,
          (abilities?.minExposure ?? 0, abilities?.maxExposure ?? 0),
          exposureLabel(_exposure),
          ready
              ? (ev) {
                  setState(() => _exposure = ev);
                  _camera.setExposure(ev);
                }
              : null,
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Align(alignment: Alignment.centerLeft, child: _lastPage())),
          ShutterButton(onPressed: ready && !_capturing ? _shoot : null, progress: _shutter.progress),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _shots.isEmpty || _capturing || _finishing ? null : _finish,
                child: Text(_shots.isEmpty ? 'Done' : 'Done (${_shots.length})'),
              ),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _lastPage() {
    if (_shots.isEmpty || _finishing) return const SizedBox(height: 56);
    final page = _shots.last.done;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: 42,
          height: 56,
          child: page == null
              ? const ColoredBox(color: Colors.white12, child: Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))))
              : Image.file(File(page.path), fit: BoxFit.cover, cacheWidth: 150, errorBuilder: (_, __, ___) => const Icon(Icons.description)),
        ),
      ),
      Flexible(child: TextButton(onPressed: _capturing ? null : _undo, child: const Text('Undo'))),
    ]);
  }
}

class _OutlinePainter extends CustomPainter {
  final List<Offset>? corners;
  final bool steady;
  _OutlinePainter(this.corners, {required this.steady});

  @override
  void paint(Canvas canvas, Size size) {
    final corners = this.corners;
    if (corners == null) return;
    final path = Path()..addPolygon([for (final c in corners) Offset(c.dx * size.width, c.dy * size.height)], true);
    final color = steady ? Colors.greenAccent : Colors.amber;
    canvas
      ..clipRect(Offset.zero & size)
      ..drawPath(path, Paint()..color = color.withValues(alpha: 0.18))
      ..drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_OutlinePainter old) => old.corners != corners || old.steady != steady;
}
