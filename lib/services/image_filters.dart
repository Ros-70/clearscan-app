import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

enum ScanFilter { original, enhance, grayscale, blackAndWhite }

extension ScanFilterX on ScanFilter {
  String get label => switch (this) {
        ScanFilter.original => 'Original',
        ScanFilter.enhance => 'Enhance',
        ScanFilter.grayscale => 'Grayscale',
        ScanFilter.blackAndWhite => 'Black & White',
      };
}

/// Pixel-level filters, ported from the HTML prototype's canvas filter pass
/// (same per-channel math) so Photo mode keeps the same four looks.
class ImageFilters {
  static Uint8List apply(Uint8List bytes, ScanFilter filter) {
    if (filter == ScanFilter.original) return bytes;
    final image = img.decodeImage(bytes);
    if (image == null) return bytes;

    for (final pixel in image) {
      double r = pixel.r.toDouble();
      double g = pixel.g.toDouble();
      double b = pixel.b.toDouble();

      if (filter == ScanFilter.grayscale || filter == ScanFilter.blackAndWhite) {
        final gray = 0.299 * r + 0.587 * g + 0.114 * b;
        r = g = b = gray;
      }
      if (filter == ScanFilter.blackAndWhite) {
        final v = r > 150 ? 255.0 : 0.0;
        r = g = b = v;
      }
      if (filter == ScanFilter.enhance) {
        const c = 1.18;
        r = ((r - 128) * c + 128 + 8).clamp(0, 255);
        g = ((g - 128) * c + 128 + 8).clamp(0, 255);
        b = ((b - 128) * c + 128 + 8).clamp(0, 255);
      }

      pixel.r = r;
      pixel.g = g;
      pixel.b = b;
    }

    return Uint8List.fromList(img.encodeJpg(image, quality: 92));
  }

  static Future<File> applyAndSave(File source, ScanFilter filter, String destPath) async {
    final bytes = await source.readAsBytes();
    final filtered = apply(bytes, filter);
    final destFile = File(destPath);
    await destFile.writeAsBytes(filtered);
    return destFile;
  }
}
