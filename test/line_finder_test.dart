import 'dart:math' as math;

import 'package:clearscan/services/line_finder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// A photographed page of joined-up squiggles, five "words" to a line.
img.Image page({required int lines, double tilt = 0, bool shadow = false, bool ruled = false}) {
  final image = img.Image(width: 1400, height: 1400)..clear(img.ColorRgb8(235, 235, 235));
  int tilted(num x, num y) => (y + (x - 700) * tilt).round();
  for (var n = 0; n < lines; n++) {
    final base = 240 + n * 130;
    if (ruled) {
      img.drawLine(image,
          x1: 0, y1: tilted(0, base + 24), x2: 1399, y2: tilted(1399, base + 24), color: img.ColorRgb8(130, 140, 190), thickness: 2);
    }
    for (var word = 0; word < 5; word++) {
      final start = 150 + word * 220;
      var last = (start, tilted(start, base));
      for (var t = 1; t <= 90; t++) {
        final x = start + t * 2;
        final next = (x, tilted(x, base + 24 * math.sin(t / 3) - (t % 30 == 0 ? 24 : 0)));
        img.drawLine(image, x1: last.$1, y1: last.$2, x2: next.$1, y2: next.$2, color: img.ColorRgb8(40, 40, 60), thickness: 4);
        last = next;
      }
    }
  }
  if (shadow) {
    for (final p in image) {
      final k = 1 - 0.55 * p.x / 1400;
      p.setRgb(p.r * k, p.g * k, p.b * k);
    }
  }
  return image;
}

void main() {
  for (final (name, image) in [
    ('level', page(lines: 7)),
    ('a single line', page(lines: 1)),
    ('tilted', page(lines: 7, tilt: 0.06)),
    ('tilted the other way, in shadow', page(lines: 7, tilt: -0.05, shadow: true)),
    ('on ruled paper', page(lines: 7, ruled: true)),
  ]) {
    test('finds every line, whole and in order: $name', () {
      final expected = name == 'a single line' ? 1 : 7;
      final lines = findLinesSync(img.encodeJpg(image))!.lines;
      expect(lines, hasLength(expected));
      for (final (i, line) in lines.indexed) {
        expect(line.width, inInclusiveRange(1050, 1250));
        expect(line.height, inInclusiveRange(55, 135));
        if (i > 0) expect(line.top, greaterThan(lines[i - 1].center.dy));
      }
    });
  }

  test('a strip holding one line is not mistaken for a page edge', () {
    final strip = img.copyCrop(page(lines: 1), x: 0, y: 190, width: 1400, height: 100);
    expect(findLinesSync(img.encodeJpg(strip))!.lines, hasLength(1));
  });

  test('a blank page has no lines, and junk is not a page', () {
    expect(findLinesSync(img.encodeJpg(page(lines: 0)))!.lines, isEmpty);
    expect(findLinesSync(img.encodeJpg(page(lines: 0)).sublist(0, 20)), isNull);
  });
}
