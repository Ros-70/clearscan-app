import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// A page turned level, and where each line of writing is on it.
typedef FoundLines = ({Uint8List levelled, List<Rect> lines});

/// Finds lines of handwriting from the ink itself. ML Kit's detector is built
/// for print and misses most cursive lines entirely.
Future<FoundLines?> findLines(Uint8List page) => compute(findLinesSync, page);

const _workSize = 1200;

@visibleForTesting
FoundLines? findLinesSync(Uint8List bytes) {
  img.Image? page;
  try {
    page = img.decodeImage(bytes);
  } catch (_) {
    // Not a readable picture.
  }
  if (page == null) return null;
  var ink = _inkOf(page);
  final slope = _slope(ink);
  if (slope.abs() > 0.004) {
    page = _level(page, slope);
    ink = _inkOf(page);
  }
  ink.dropRuledLines();
  final letterHeight = ink.keepLetterSized();
  final scale = page.width / ink.width;
  final lines = letterHeight == null ? const <Rect>[] : _rows(ink, letterHeight);
  return (
    levelled: img.encodeJpg(page, quality: 95),
    lines: [
      for (final r in lines)
        Rect.fromLTRB(
          math.max(0, r.left * scale),
          math.max(0, r.top * scale),
          math.min(page.width.toDouble(), r.right * scale),
          math.min(page.height.toDouble(), r.bottom * scale),
        ),
    ],
  );
}

class _Ink {
  final int width, height;
  final Uint8List on;
  _Ink(this.width, this.height) : on = Uint8List(width * height);

  /// Removes thin horizontal strokes far longer than any pen stroke in a word.
  void dropRuledLines() {
    final minRun = width ~/ 10;
    final doomed = <int>[];
    for (var y = 0; y < height; y++) {
      var start = 0, gap = 0;
      for (var x = 0; x <= width; x++) {
        final inked = x < width && on[y * width + x] == 1;
        if (inked) {
          gap = 0;
          continue;
        }
        gap++;
        if (gap <= 2 && x < width) continue;
        if (x - gap + 1 - start >= minRun) {
          for (var i = start; i < x; i++) {
            var up = 0, down = 0;
            while (up < 6 && y - up - 1 >= 0 && on[(y - up - 1) * width + i] == 1) {
              up++;
            }
            while (down < 6 && y + down + 1 < height && on[(y + down + 1) * width + i] == 1) {
              down++;
            }
            if (up + down < 5) doomed.add(y * width + i);
          }
        }
        start = x + 1;
        gap = 0;
      }
    }
    for (final i in doomed) {
      on[i] = 0;
    }
  }

  /// Drops specks, page edges and pictures. Returns the usual height of what
  /// is left (letters or joined-up words), or null for a blank page.
  double? keepLetterSized() {
    final seen = Uint8List(on.length);
    final stack = <int>[];
    final heights = <int>[];
    for (var i = 0; i < on.length; i++) {
      if (on[i] == 0 || seen[i] == 1) continue;
      final blob = <int>[];
      var top = height, bottom = 0, left = width, right = 0;
      stack.add(i);
      seen[i] = 1;
      while (stack.isNotEmpty) {
        final p = stack.removeLast();
        blob.add(p);
        final x = p % width, y = p ~/ width;
        top = math.min(top, y);
        bottom = math.max(bottom, y);
        left = math.min(left, x);
        right = math.max(right, x);
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            final nx = x + dx, ny = y + dy;
            if (nx < 0 || ny < 0 || nx >= width || ny >= height) continue;
            final n = ny * width + nx;
            if (on[n] == 1 && seen[n] == 0) {
              seen[n] = 1;
              stack.add(n);
            }
          }
        }
      }
      final h = bottom - top + 1, w = right - left + 1;
      final edge = h > math.max(height * 0.25, width * 0.2) || (w > width * 0.6 && h > height * 0.1);
      if (blob.length < 12 || edge) {
        for (final p in blob) {
          on[p] = 0;
        }
      } else if (h >= 8) {
        heights.add(h);
      }
    }
    if (heights.isEmpty) return null;
    heights.sort();
    return heights[heights.length ~/ 2].toDouble();
  }
}

/// Marks pixels clearly darker than their surroundings, so shadows don't count.
_Ink _inkOf(img.Image page) {
  final small = page.width > _workSize
      ? img.copyResize(page, width: _workSize, interpolation: img.Interpolation.average)
      : page;
  final w = small.width, h = small.height;
  final gray = Uint8List(w * h);
  final integral = Int64List((w + 1) * (h + 1));
  var i = 0;
  for (final p in small) {
    gray[i++] = p.luminance.round().clamp(0, 255);
  }
  for (var y = 0; y < h; y++) {
    var row = 0;
    for (var x = 0; x < w; x++) {
      row += gray[y * w + x];
      integral[(y + 1) * (w + 1) + x + 1] = integral[y * (w + 1) + x + 1] + row;
    }
  }
  final ink = _Ink(w, h);
  final r = w ~/ 30;
  for (var y = 0; y < h; y++) {
    final y0 = math.max(0, y - r), y1 = math.min(h, y + r + 1);
    for (var x = 0; x < w; x++) {
      final x0 = math.max(0, x - r), x1 = math.min(w, x + r + 1);
      final mean = (integral[y1 * (w + 1) + x1] -
              integral[y0 * (w + 1) + x1] -
              integral[y1 * (w + 1) + x0] +
              integral[y0 * (w + 1) + x0]) /
          ((x1 - x0) * (y1 - y0));
      if (gray[y * w + x] < mean * 0.84 - 4) ink.on[y * w + x] = 1;
    }
  }
  return ink;
}

/// Tilt of the writing: at the right angle, ink piles up into the sharpest rows.
double _slope(_Ink ink) {
  final points = <(int, int)>[];
  final total = ink.on.fold(0, (a, b) => a + b);
  final step = math.max(1, total ~/ 30000);
  var n = 0;
  for (var i = 0; i < ink.on.length; i++) {
    if (ink.on[i] == 1 && n++ % step == 0) points.add((i % ink.width, i ~/ ink.width));
  }
  double score(double slope) {
    final rows = Float64List(ink.height * 2);
    for (final (x, y) in points) {
      final row = (y - (x - ink.width / 2) * slope + ink.height / 2).round();
      if (row >= 0 && row < rows.length) rows[row]++;
    }
    var sum = 0.0;
    for (var i = 1; i < rows.length; i++) {
      final d = rows[i] - rows[i - 1];
      sum += d * d + rows[i] * rows[i] * 0.1;
    }
    return sum;
  }

  var best = 0.0, bestScore = score(0);
  for (final (range, step) in [(0.14, 0.01), (0.01, 0.002)]) {
    final centre = best;
    for (var s = centre - range; s <= centre + range; s += step) {
      final value = score(s);
      if (value > bestScore * 1.01) {
        best = s;
        bestScore = value;
      }
    }
  }
  return best;
}

/// Turns the page so lines tilted by [slope] run level. Areas beyond the
/// original picture repeat its edge, so no artificial border appears.
img.Image _level(img.Image source, double slope) {
  final page = source.convert(numChannels: 3);
  final angle = math.atan(slope), c = math.cos(angle), s = math.sin(angle);
  final w = page.width, h = page.height;
  final outW = (w * c + h * s.abs()).ceil(), outH = (h * c + w * s.abs()).ceil();
  final from = page.getBytes(order: img.ChannelOrder.rgb);
  final to = Uint8List(outW * outH * 3);
  var o = 0;
  for (var y = 0; y < outH; y++) {
    final dy = y - outH / 2;
    for (var x = 0; x < outW; x++) {
      final dx = x - outW / 2;
      final sx = (dx * c - dy * s + w / 2).clamp(0, w - 1.001).toDouble();
      final sy = (dx * s + dy * c + h / 2).clamp(0, h - 1.001).toDouble();
      final x0 = sx.floor(), y0 = sy.floor();
      final fx = sx - x0, fy = sy - y0;
      final i = (y0 * w + x0) * 3, below = i + (y0 + 1 < h ? w * 3 : 0), next = x0 + 1 < w ? 3 : 0;
      for (var ch = 0; ch < 3; ch++) {
        final top = from[i + ch] * (1 - fx) + from[i + next + ch] * fx;
        final bottom = from[below + ch] * (1 - fx) + from[below + next + ch] * fx;
        to[o++] = (top * (1 - fy) + bottom * fy).round();
      }
    }
  }
  return img.Image.fromBytes(width: outW, height: outH, bytes: to.buffer, numChannels: 3);
}

List<Rect> _rows(_Ink ink, double letterHeight) {
  final w = ink.width, h = ink.height;
  final counts = Float64List(h);
  for (var i = 0; i < ink.on.length; i++) {
    counts[i ~/ w] += ink.on[i];
  }
  // Smooth away the dips between the tops, middles and tails of letters.
  final sigma = math.max(2.0, letterHeight * 0.28);
  final reach = (sigma * 3).ceil();
  final kernel = [for (var i = -reach; i <= reach; i++) math.exp(-i * i / (2 * sigma * sigma))];
  final norm = kernel.reduce((a, b) => a + b);
  final profile = Float64List(h);
  for (var y = 0; y < h; y++) {
    var sum = 0.0;
    for (var i = -reach; i <= reach; i++) {
      if (y + i >= 0 && y + i < h) sum += counts[y + i] * kernel[i + reach];
    }
    profile[y] = sum / norm;
  }

  final peaks = <int>[];
  final highest = profile.reduce(math.max);
  for (var y = 1; y < h - 1; y++) {
    if (profile[y] < highest * 0.05 || profile[y] < profile[y - 1] || profile[y] <= profile[y + 1]) continue;
    if (peaks.isNotEmpty) {
      var dip = double.infinity;
      for (var i = peaks.last; i <= y; i++) {
        dip = math.min(dip, profile[i]);
      }
      // Too close together, or no real gap between them: the same line.
      final lower = math.min(profile[peaks.last], profile[y]);
      if (y - peaks.last < letterHeight * 0.7 || dip > lower * 0.8) {
        if (profile[y] > profile[peaks.last]) peaks.last = y;
        continue;
      }
    }
    peaks.add(y);
  }

  final lines = <Rect>[];
  for (final (i, peak) in peaks.indexed) {
    int valley(int from, int to) {
      var best = from;
      for (var y = from; y <= to; y++) {
        if (profile[y] < profile[best]) best = y;
      }
      return best;
    }

    final from = i == 0 ? 0 : valley(peaks[i - 1], peak);
    final to = i == peaks.length - 1 ? h - 1 : valley(peak, peaks[i + 1]);
    var top = h, bottom = -1, left = w, right = -1, count = 0;
    for (var y = from; y <= to; y++) {
      if ((y - peak).abs() > letterHeight * 2) continue;
      for (var x = 0; x < w; x++) {
        if (ink.on[y * w + x] == 0) continue;
        count++;
        top = math.min(top, y);
        bottom = math.max(bottom, y);
        left = math.min(left, x);
        right = math.max(right, x);
      }
    }
    // Stray marks: too little ink, or too small to be a word.
    if (count < letterHeight * 2 || right - left < letterHeight * 0.8 || bottom - top < letterHeight * 0.3) continue;
    final margin = letterHeight * 0.22;
    lines.add(Rect.fromLTRB(left - margin * 1.5, top - margin, right + margin * 1.5, bottom + margin));
  }
  return lines;
}
