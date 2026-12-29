import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/native.dart';
import '../widgets/common.dart';
import 'new_scan.dart';

/// Shows the original photo with the page's outline, to confirm or correct.
/// Returns the page cut out again, or null if nothing changed.
class CropScreen extends StatefulWidget {
  final CapturedPage page;
  final String title;
  final String? note;
  const CropScreen({super.key, required this.page, this.title = 'Crop', this.note});

  @override
  State<CropScreen> createState() => _CropScreenState();
}

const _wholePhoto = [Offset(0, 0), Offset(1, 0), Offset(1, 1), Offset(0, 1)];

List<Offset> _inside(List<Offset> corners) =>
    [for (final c in corners) Offset(c.dx.clamp(0, 1), c.dy.clamp(0, 1))];

class _CropScreenState extends State<CropScreen> {
  late List<Offset> _corners = _inside(widget.page.corners ?? _wholePhoto);
  List<Offset>? _detected;
  ui.Image? _photo;
  int? _dragging;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final codec = await ui.instantiateImageCodec(await File(widget.page.photo!).readAsBytes(), targetWidth: 1400);
      final frame = await codec.getNextFrame();
      if (mounted) setState(() => _photo = frame.image);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _photo?.dispose();
    super.dispose();
  }

  bool get _isPage {
    // Every turn must go the same way, or the outline crosses itself.
    for (var i = 0; i < 4; i++) {
      final a = _corners[i], b = _corners[(i + 1) % 4], c = _corners[(i + 2) % 4];
      if ((b.dx - a.dx) * (c.dy - b.dy) - (b.dy - a.dy) * (c.dx - b.dx) < 0.002) return false;
    }
    return true;
  }

  /// Goes back to the edges ClearScan finds by itself, whatever was applied before.
  Future<void> _detect() async {
    final found = _detected ??= await withProgress(context, 'Finding the edges…', () async => await PageScanner().findEdges(widget.page.photo!) ?? const []);
    if (!mounted || found == null) return;
    if (found.isEmpty) {
      showMessage(context, 'No clear edges found. Drag the corners into place.');
    } else {
      setState(() => _corners = _inside(found));
    }
  }

  Future<void> _apply() async {
    final path = await withProgress(context, 'Cropping…', () => PageScanner().crop(widget.page.photo!, _corners));
    if (path != null && mounted) {
      Navigator.pop(context, CapturedPage(path, photo: widget.page.photo, corners: _corners));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
        ),
        body: Column(children: [
          if (widget.note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text('${widget.note} Drag any corner that\'s off, then apply.', textAlign: TextAlign.center),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Center(
                child: _failed
                    ? const Text('The original photo is no longer available.')
                    : _photo == null
                        ? const CircularProgressIndicator()
                        : _editor(_photo!),
              ),
            ),
          ),
        ]),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: _preset(Icons.document_scanner_outlined, 'Page edges', _detect)),
                const SizedBox(width: 12),
                Expanded(
                  child: _preset(Icons.crop_free, 'Whole photo', () => setState(() => _corners = [..._wholePhoto])),
                ),
              ]),
              const SizedBox(height: 12),
              FilledButton(onPressed: _photo != null && _isPage ? _apply : null, child: const Text('Apply')),
            ]),
          ),
        ),
      );

  Widget _preset(IconData icon, String label, VoidCallback onPressed) => OutlinedButton.icon(
        onPressed: _photo == null ? null : onPressed,
        icon: Icon(icon, size: 20),
        label: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
      );

  Widget _editor(ui.Image photo) => AspectRatio(
        aspectRatio: photo.width / photo.height,
        child: LayoutBuilder(builder: (context, box) {
          final size = box.biggest;
          int nearest(Offset p) {
            var best = 0;
            for (var i = 1; i < 4; i++) {
              if ((_at(i, size) - p).distance < (_at(best, size) - p).distance) best = i;
            }
            return best;
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanDown: (d) => setState(() => _dragging = nearest(d.localPosition)),
            onPanUpdate: (d) => setState(() {
              // Moves with the finger rather than jumping under it, so the
              // corner itself stays visible.
              final c = _corners[_dragging!];
              _corners[_dragging!] = Offset(
                (c.dx + d.delta.dx / size.width).clamp(0, 1),
                (c.dy + d.delta.dy / size.height).clamp(0, 1),
              );
            }),
            onPanEnd: (_) {
              HapticFeedback.selectionClick();
              setState(() => _dragging = null);
            },
            onPanCancel: () => setState(() => _dragging = null),
            child: CustomPaint(
              size: size,
              painter: _CropPainter(photo, _corners, _dragging, Theme.of(context).colorScheme.primary, valid: _isPage),
            ),
          );
        }),
      );

  Offset _at(int i, Size size) => Offset(_corners[i].dx * size.width, _corners[i].dy * size.height);
}

class _CropPainter extends CustomPainter {
  final ui.Image photo;
  final List<Offset> corners;
  final int? dragging;
  final Color color;
  final bool valid;
  _CropPainter(this.photo, List<Offset> corners, this.dragging, this.color, {required this.valid}) : corners = [...corners];

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    final source = Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble());
    canvas.drawImageRect(photo, source, all, Paint()..filterQuality = FilterQuality.medium);
    final points = [for (final c in corners) Offset(c.dx * size.width, c.dy * size.height)];
    final outline = Path()..addPolygon(points, true);
    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(all), outline),
      Paint()..color = Colors.black.withValues(alpha: 0.5),
    );
    final line = valid ? color : Colors.red;
    canvas.drawPath(
      outline,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    for (final (i, p) in points.indexed) {
      if (i == dragging) continue;
      canvas
        ..drawCircle(p, 12, Paint()..color = Colors.white)
        ..drawCircle(p, 9, Paint()..color = line);
    }
    if (dragging != null) _magnify(canvas, size, points, line);
  }

  /// A magnifier in the far corner, clear of the finger.
  void _magnify(Canvas canvas, Size size, List<Offset> points, Color line) {
    const radius = 62.0, zoom = 3.0;
    final p = points[dragging!];
    final centre = Offset(p.dx < size.width / 2 ? size.width - radius - 4 : radius + 4, radius + 4);
    final lens = Path()..addOval(Rect.fromCircle(center: centre, radius: radius));
    canvas
      ..save()
      ..clipPath(lens)
      ..drawColor(Colors.black, BlendMode.src)
      ..translate(centre.dx - p.dx * zoom, centre.dy - p.dy * zoom)
      ..scale(zoom);
    canvas.drawImageRect(photo, Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()), Offset.zero & size,
        Paint()..filterQuality = FilterQuality.high);
    canvas
      ..drawPath(
        Path()..addPolygon(points, true),
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 / zoom * math.max(1, zoom / 2),
      )
      ..restore()
      ..drawPath(
        lens,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
  }

  @override
  bool shouldRepaint(_CropPainter old) => true;
}
