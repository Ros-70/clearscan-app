import 'dart:math' as math;
import 'dart:ui' show Offset;

/// Where the scanner sees a page in one camera frame. Corners run clockwise
/// from top left, 0..1 across the picture; null when there is no page.
class PageSighting {
  final List<Offset>? corners;
  final double confidence;

  /// Milliseconds on any steady clock.
  final int time;
  const PageSighting({this.corners, this.confidence = 0, required this.time});
}

enum ScanHint {
  searching('Point the camera at a page'),
  closer('Move closer'),
  wholePage('Fit all four corners in view'),
  hold('Hold still…'),
  ready('Tap to scan'),
  next('Got it. Turn to the next page, or tap Done'),
  busy('Scanning…');

  const ScanHint(this.message);
  final String message;
}

/// Decides, frame by frame, what to tell the user and when to take the photo.
/// It waits for a page that is clear, whole and still, and after each photo it
/// waits for that page to go away so the same one isn't scanned twice.
class AutoShutter {
  static const minConfidence = 0.7;

  /// Enough to say "fit the page in" when it runs out of view.
  static const _perhaps = 0.4;

  /// Corners of a page that is cut off are found just inside the border.
  static const _border = 0.01;
  static const _steadyFor = 700; // ms
  static const _steadyMovement = 0.012; // of the picture's size
  static const _newPageMovement = 0.08;
  static const _minArea = 0.12;
  static const _pause = 1200;

  bool automatic;
  AutoShutter({this.automatic = true});

  List<Offset>? _anchor;
  int _steadySince = 0;
  List<Offset>? _taken;
  int _takenAt = 0;
  int _missing = 0;

  ScanHint hint = ScanHint.searching;

  /// How far through "hold still" we are, 0..1.
  double progress = 0;

  /// Returns true when the photo should be taken now.
  bool update(PageSighting frame) {
    progress = 0;
    final corners = frame.corners;
    if (corners == null || frame.confidence < minConfidence) {
      _anchor = null;
      // A single missed frame is noise; several mean the page has gone.
      if (++_missing >= 4) _taken = null;
      final cutOff = corners != null && frame.confidence >= _perhaps && _touchesBorder(corners);
      hint = _taken != null ? ScanHint.next : (cutOff ? ScanHint.wholePage : ScanHint.searching);
      return false;
    }
    _missing = 0;

    final taken = _taken;
    if (taken != null) {
      final moved = _distance(corners, taken) > _newPageMovement;
      if (!moved || frame.time - _takenAt < _pause) {
        hint = automatic ? ScanHint.next : ScanHint.ready;
        return false;
      }
      _taken = null;
    }
    if (_touchesBorder(corners)) {
      _anchor = null;
      hint = ScanHint.wholePage;
      return false;
    }
    if (_area(corners) < _minArea) {
      _anchor = null;
      hint = ScanHint.closer;
      return false;
    }
    if (!automatic) {
      hint = ScanHint.ready;
      return false;
    }
    final anchor = _anchor;
    if (anchor == null || _distance(corners, anchor) > _steadyMovement) {
      _anchor = corners;
      _steadySince = frame.time;
    }
    hint = ScanHint.hold;
    progress = math.min(1, (frame.time - _steadySince) / _steadyFor);
    return progress >= 1;
  }

  /// Call when a photo of the page last seen at [corners] is being taken.
  void taken(List<Offset>? corners, int time) {
    _taken = corners;
    _takenAt = time;
    _anchor = null;
    progress = 0;
    _missing = 0;
  }

  /// Allows the same page to be scanned again, after an undo.
  void forget() {
    _taken = null;
    hint = ScanHint.searching;
  }

  static bool _touchesBorder(List<Offset> corners) =>
      corners.any((c) => c.dx < _border || c.dy < _border || c.dx > 1 - _border || c.dy > 1 - _border);

  static double _distance(List<Offset> a, List<Offset> b) {
    // The "first" corner can flip between frames for a page at 45 degrees.
    var best = double.infinity;
    for (var shift = 0; shift < 4; shift++) {
      var worst = 0.0;
      for (var i = 0; i < 4; i++) {
        worst = math.max(worst, (a[i] - b[(i + shift) % 4]).distance);
      }
      best = math.min(best, worst);
    }
    return best;
  }

  static double _area(List<Offset> q) {
    var sum = 0.0;
    for (var i = 0; i < 4; i++) {
      final a = q[i], b = q[(i + 1) % 4];
      sum += a.dx * b.dy - b.dx * a.dy;
    }
    return sum.abs() / 2;
  }
}
