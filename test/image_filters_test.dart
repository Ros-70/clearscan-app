import 'dart:typed_data';

import 'package:clearscan/services/image_filters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List page(int w, int h, int Function(int x, int y) gray) {
  final image = img.Image(width: w, height: h);
  for (final p in image) {
    final g = gray(p.x, p.y);
    p.setRgb(g, g, g);
  }
  return img.encodePng(image);
}

num lum(img.Image i, int x, int y) => i.getPixel(x, y).r;

void main() {
  test('a sideways camera photo is stored upright', () {
    final photo = img.Image(width: 80, height: 40);
    for (final p in photo) {
      final v = p.x < 40 ? 0 : 255; // dark on the left
      p.setRgb(v, v, v);
    }
    photo.exif.imageIfd.orientation = 6; // "rotate 90 degrees clockwise to view"
    final out = img.decodeJpg(normalizeOrientationSync(img.encodeJpg(photo)))!;
    expect((out.width, out.height), (40, 80));
    expect(out.exif.imageIfd.orientation ?? 1, 1);
    expect(lum(out, 20, 10), lessThan(40)); // left edge is now the top
    expect(lum(out, 20, 70), greaterThan(215));
  });

  test('an upright picture is not recompressed', () {
    final bytes = img.encodeJpg(img.Image(width: 10, height: 10));
    expect(identical(normalizeOrientationSync(bytes), bytes), isTrue);
  });

  // Paper fading from bright to deep shadow, with a stripe of ink every 40px.
  bool ink(int x) => x % 40 < 6;
  int shadowed(int x, int y) => ((230 - 150 * x / 400) * (ink(x) ? 0.35 : 1)).round();

  for (final filter in [ScanFilter.blackAndWhite, ScanFilter.document]) {
    test('${filter.label} keeps ink and clears shadow across the page', () {
      final out = img.decodeJpg(renderEditSync(page(400, 300, shadowed), PageEdit(filter: filter))!)!;
      for (final x in [23, 183, 343]) {
        expect(lum(out, x, 150), greaterThan(225), reason: 'paper at $x');
        expect(lum(out, x - 20, 150), lessThan(110), reason: 'ink at ${x - 20}');
      }
    });
  }

  test('every filter keeps the size; a quarter turn swaps it', () {
    final source = page(60, 40, (x, y) => 128);
    for (final filter in ScanFilter.values) {
      final out = img.decodeJpg(renderEditSync(source, PageEdit(filter: filter))!)!;
      expect((out.width, out.height), (60, 40), reason: filter.label);
    }
    final turned = img.decodeJpg(renderEditSync(source, const PageEdit(quarterTurns: 1))!)!;
    expect((turned.width, turned.height), (40, 60));
  });

  test('brightness and contrast move the right way and never wrap round', () {
    num at(PageEdit e, int g) => lum(img.decodeJpg(renderEditSync(page(16, 16, (_, __) => g), e)!)!, 8, 8);
    expect(at(const PageEdit(brightness: 50), 128), greaterThan(170));
    expect(at(const PageEdit(brightness: -50), 128), lessThan(85));
    expect(at(const PageEdit(contrast: 60), 200), greaterThan(220));
    expect(at(const PageEdit(contrast: -60), 200), lessThan(175));
    expect(at(const PageEdit(brightness: 100, contrast: 100), 250), greaterThan(250));
    expect(at(const PageEdit(brightness: -100, contrast: 100), 5), lessThan(5));
  });

  test('an unreadable file is reported, not a crash', () {
    expect(renderEditSync(Uint8List.fromList([1, 2, 3]), const PageEdit(contrast: 5)), isNull);
  });
}
