import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

enum ScanFilter { original, enhance, grayscale, blackAndWhite, sepia, cool, warm, vignette, aged }

extension ScanFilterX on ScanFilter {
  String get label => switch (this) {
        ScanFilter.original => 'Original',
        ScanFilter.enhance => 'Enhance',
        ScanFilter.grayscale => 'Grayscale',
        ScanFilter.blackAndWhite => 'Black & White',
        ScanFilter.sepia => 'Sepia',
        ScanFilter.cool => 'Cool',
        ScanFilter.warm => 'Warm',
        ScanFilter.vignette => 'Vignette',
        ScanFilter.aged => 'Aged',
      };
}

/// Corrections applied on top of a [ScanFilter] preset. Brightness/contrast
/// are in the familiar -100..100 range; 0 means "no change" for both.
class ScanAdjustments {
  final double brightness;
  final double contrast;

  const ScanAdjustments({this.brightness = 0, this.contrast = 0});

  bool get isIdentity => brightness == 0 && contrast == 0;
}

/// Pixel-level filters. The four original presets (original/enhance/
/// grayscale/blackAndWhite) are ported from the HTML prototype's canvas
/// filter pass (same per-channel math); sepia/cool/warm/vignette/aged are
/// new presets added for the native app. Brightness/contrast are a separate,
/// composable adjustment layer applied after whichever preset is chosen.
class ImageFilters {
  static Uint8List apply(Uint8List bytes, ScanFilter filter, {ScanAdjustments adjustments = const ScanAdjustments()}) {
    if (filter == ScanFilter.original && adjustments.isIdentity) return bytes;
    final image = img.decodeImage(bytes);
    if (image == null) return bytes;

    final cx = image.width / 2;
    final cy = image.height / 2;
    final maxDist = math.sqrt(cx * cx + cy * cy);

    // adjustments.contrast in [-100,100] -> a multiplicative factor.
    final contrastFactor = (259 * (adjustments.contrast + 255)) / (255 * (259 - adjustments.contrast));

    for (final pixel in image) {
      double r = pixel.r.toDouble();
      double g = pixel.g.toDouble();
      double b = pixel.b.toDouble();

      switch (filter) {
        case ScanFilter.original:
          break;
        case ScanFilter.enhance:
          const c = 1.18;
          r = (r - 128) * c + 128 + 8;
          g = (g - 128) * c + 128 + 8;
          b = (b - 128) * c + 128 + 8;
        case ScanFilter.grayscale:
          final gray = 0.299 * r + 0.587 * g + 0.114 * b;
          r = g = b = gray;
        case ScanFilter.blackAndWhite:
          final gray = 0.299 * r + 0.587 * g + 0.114 * b;
          final v = gray > 150 ? 255.0 : 0.0;
          r = g = b = v;
        case ScanFilter.sepia:
          final sr = 0.393 * r + 0.769 * g + 0.189 * b;
          final sg = 0.349 * r + 0.686 * g + 0.168 * b;
          final sb = 0.272 * r + 0.534 * g + 0.131 * b;
          r = sr;
          g = sg;
          b = sb;
        case ScanFilter.cool:
          r -= 12;
          b += 18;
        case ScanFilter.warm:
          r += 18;
          b -= 12;
        case ScanFilter.vignette:
          break; // color unchanged; darkening applied below
        case ScanFilter.aged:
          final sr = 0.393 * r + 0.769 * g + 0.189 * b;
          final sg = 0.349 * r + 0.686 * g + 0.168 * b;
          final sb = 0.272 * r + 0.534 * g + 0.131 * b;
          r = (sr - 128) * 0.85 + 128;
          g = (sg - 128) * 0.85 + 128;
          b = (sb - 128) * 0.85 + 128;
      }

      if (filter == ScanFilter.vignette || filter == ScanFilter.aged) {
        final dx = pixel.x - cx;
        final dy = pixel.y - cy;
        final dist = math.sqrt(dx * dx + dy * dy) / maxDist;
        final darken = 1.0 - (dist * dist * 0.55);
        r *= darken;
        g *= darken;
        b *= darken;
      }

      if (adjustments.brightness != 0) {
        r += adjustments.brightness * 2.55;
        g += adjustments.brightness * 2.55;
        b += adjustments.brightness * 2.55;
      }
      if (adjustments.contrast != 0) {
        r = contrastFactor * (r - 128) + 128;
        g = contrastFactor * (g - 128) + 128;
        b = contrastFactor * (b - 128) + 128;
      }

      pixel.r = r.clamp(0, 255);
      pixel.g = g.clamp(0, 255);
      pixel.b = b.clamp(0, 255);
    }

    return Uint8List.fromList(img.encodeJpg(image, quality: 92));
  }

  static Future<File> applyAndSave(
    File source,
    ScanFilter filter,
    String destPath, {
    ScanAdjustments adjustments = const ScanAdjustments(),
  }) async {
    final bytes = await source.readAsBytes();
    final filtered = apply(bytes, filter, adjustments: adjustments);
    final destFile = File(destPath);
    await destFile.writeAsBytes(filtered);
    return destFile;
  }
}
