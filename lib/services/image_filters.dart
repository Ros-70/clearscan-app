import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

enum ScanFilter {
  original('Original'),
  document('Document'),
  enhance('Enhance'),
  blackAndWhite('B & W'),
  grayscale('Grayscale'),
  warm('Warm'),
  cool('Cool'),
  sepia('Sepia'),
  aged('Aged'),
  vignette('Vignette');

  const ScanFilter(this.label);
  final String label;
}

/// Everything the Adjust screen can change about a page. Always applied to the
/// untouched original, so edits never compound and can always be undone.
@immutable
class PageEdit {
  final ScanFilter filter;

  /// Both in -100..100, 0 meaning no change.
  final double brightness;
  final double contrast;

  /// Clockwise quarter turns, 0..3.
  final int quarterTurns;

  const PageEdit({
    this.filter = ScanFilter.original,
    this.brightness = 0,
    this.contrast = 0,
    this.quarterTurns = 0,
  });

  bool get isIdentity =>
      filter == ScanFilter.original && brightness == 0 && contrast == 0 && quarterTurns == 0;

  PageEdit copyWith({ScanFilter? filter, double? brightness, double? contrast, int? quarterTurns}) => PageEdit(
        filter: filter ?? this.filter,
        brightness: brightness ?? this.brightness,
        contrast: contrast ?? this.contrast,
        quarterTurns: quarterTurns ?? this.quarterTurns,
      );

  @override
  bool operator ==(Object other) =>
      other is PageEdit &&
      other.filter == filter &&
      other.brightness == brightness &&
      other.contrast == contrast &&
      other.quarterTurns == quarterTurns;

  @override
  int get hashCode => Object.hash(filter, brightness, contrast, quarterTurns);

  Map<String, Object?> toJson() => {
        'filter': filter.name,
        'brightness': brightness,
        'contrast': contrast,
        'quarterTurns': quarterTurns,
      };

  factory PageEdit.fromJson(Map<String, Object?> json) => PageEdit(
        filter: ScanFilter.values.asNameMap()[json['filter']] ?? ScanFilter.original,
        brightness: (json['brightness'] as num?)?.toDouble() ?? 0,
        contrast: (json['contrast'] as num?)?.toDouble() ?? 0,
        quarterTurns: (json['quarterTurns'] as num?)?.toInt() ?? 0,
      );
}

/// Applies [edit] to an encoded image, off the UI thread. Null if undecodable.
Future<Uint8List?> renderEdit(Uint8List bytes, PageEdit edit) => compute(_renderJob, (bytes, edit));

Uint8List? _renderJob((Uint8List, PageEdit) job) => renderEditSync(job.$1, job.$2);

/// A small upright copy for fast interactive previews, off the UI thread.
Future<Uint8List?> makePreview(Uint8List bytes) => compute(_previewJob, bytes);

Uint8List? _previewJob(Uint8List bytes) {
  final image = _tryDecode(bytes);
  if (image == null) return null;
  final upright = img.bakeOrientation(image);
  return img.encodeJpg(_fitWithin(upright, 900), quality: 90);
}

const _maxPageSide = 4096;

/// Returns bytes whose pixels are physically upright. Cameras often store the
/// picture sideways plus an EXIF "rotate me" flag, which filters, OCR line
/// boxes and some viewers ignore. Already-upright images come back unchanged.
Future<Uint8List> normalizeOrientation(Uint8List bytes) => compute(normalizeOrientationSync, bytes);

@visibleForTesting
Uint8List normalizeOrientationSync(Uint8List bytes) {
  final exif = img.decodeJpgExif(bytes);
  final orientation = exif?.imageIfd.orientation ?? 1;
  if (orientation == 1) return bytes;
  final image = _tryDecode(bytes);
  if (image == null) return bytes;
  return img.encodeJpg(_fitWithin(img.bakeOrientation(image), _maxPageSide), quality: 94);
}

img.Image? _tryDecode(Uint8List bytes) {
  try {
    return img.decodeImage(bytes);
  } catch (_) {
    return null;
  }
}

img.Image _fitWithin(img.Image image, int maxSide) {
  if (math.max(image.width, image.height) <= maxSide) return image;
  return image.width >= image.height
      ? img.copyResize(image, width: maxSide, interpolation: img.Interpolation.average)
      : img.copyResize(image, height: maxSide, interpolation: img.Interpolation.average);
}

@visibleForTesting
Uint8List? renderEditSync(Uint8List bytes, PageEdit edit) {
  final decoded = _tryDecode(bytes);
  if (decoded == null) return null;
  var image = img.bakeOrientation(decoded);
  if (edit.quarterTurns % 4 != 0) image = img.copyRotate(image, angle: 90 * (edit.quarterTurns % 4));

  final w = image.width, h = image.height;
  final rgb = image.getBytes(order: img.ChannelOrder.rgb);

  switch (edit.filter) {
    case ScanFilter.blackAndWhite:
      _adaptiveThreshold(rgb, w, h);
    case ScanFilter.document:
      _whitenPaper(rgb, w, h);
    default:
      _colourFilter(rgb, w, h, edit.filter);
  }
  _brightnessContrast(rgb, edit.brightness, edit.contrast);

  final out = img.Image.fromBytes(width: w, height: h, bytes: rgb.buffer, bytesOffset: rgb.offsetInBytes, numChannels: 3);
  return img.encodeJpg(out, quality: 92);
}

int _clamp(double v) => v < 0 ? 0 : (v > 255 ? 255 : v.round());

int _luma(Uint8List rgb, int i) => (rgb[i] * 299 + rgb[i + 1] * 587 + rgb[i + 2] * 114) ~/ 1000;

void _colourFilter(Uint8List rgb, int w, int h, ScanFilter filter) {
  if (filter == ScanFilter.original) return;
  final cx = w / 2, cy = h / 2;
  final maxDistSq = cx * cx + cy * cy;
  final darkens = filter == ScanFilter.vignette || filter == ScanFilter.aged;
  var i = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++, i += 3) {
      double r = rgb[i].toDouble(), g = rgb[i + 1].toDouble(), b = rgb[i + 2].toDouble();
      switch (filter) {
        case ScanFilter.enhance:
          r = (r - 128) * 1.18 + 136;
          g = (g - 128) * 1.18 + 136;
          b = (b - 128) * 1.18 + 136;
        case ScanFilter.grayscale:
          r = g = b = 0.299 * r + 0.587 * g + 0.114 * b;
        case ScanFilter.cool:
          r -= 12;
          b += 18;
        case ScanFilter.warm:
          r += 18;
          b -= 12;
        case ScanFilter.sepia || ScanFilter.aged:
          final sr = 0.393 * r + 0.769 * g + 0.189 * b;
          final sg = 0.349 * r + 0.686 * g + 0.168 * b;
          final sb = 0.272 * r + 0.534 * g + 0.131 * b;
          final fade = filter == ScanFilter.aged ? 0.85 : 1.0;
          r = (sr - 128) * fade + 128;
          g = (sg - 128) * fade + 128;
          b = (sb - 128) * fade + 128;
        default:
          break;
      }
      if (darkens) {
        final dx = x - cx, dy = y - cy;
        final k = 1 - 0.55 * (dx * dx + dy * dy) / maxDistSq;
        r *= k;
        g *= k;
        b *= k;
      }
      rgb[i] = _clamp(r);
      rgb[i + 1] = _clamp(g);
      rgb[i + 2] = _clamp(b);
    }
  }
}

void _brightnessContrast(Uint8List rgb, double brightness, double contrast) {
  if (brightness == 0 && contrast == 0) return;
  // Slider units -> 0..255 units; the usual contrast curve needs |c| < 259.
  final c = contrast * 1.6;
  final factor = (259 * (c + 255)) / (255 * (259 - c));
  final lut = Uint8List(256);
  for (var v = 0; v < 256; v++) {
    lut[v] = _clamp(factor * (v - 128) + 128 + brightness * 1.28);
  }
  for (var i = 0; i < rgb.length; i++) {
    rgb[i] = lut[rgb[i]];
  }
}

/// Black & white against the local neighbourhood rather than one global
/// cut-off, so a shadow across the page doesn't turn into a black blob.
void _adaptiveThreshold(Uint8List rgb, int w, int h) {
  final gray = Uint8List(w * h);
  final integral = Int64List((w + 1) * (h + 1));
  for (var y = 0; y < h; y++) {
    var row = 0;
    for (var x = 0; x < w; x++) {
      final g = _luma(rgb, (y * w + x) * 3);
      gray[y * w + x] = g;
      row += g;
      integral[(y + 1) * (w + 1) + x + 1] = integral[y * (w + 1) + x + 1] + row;
    }
  }
  final r = math.max(4, math.min(w, h) ~/ 24);
  for (var y = 0; y < h; y++) {
    final y0 = math.max(0, y - r), y1 = math.min(h, y + r + 1);
    for (var x = 0; x < w; x++) {
      final x0 = math.max(0, x - r), x1 = math.min(w, x + r + 1);
      final sum = integral[y1 * (w + 1) + x1] -
          integral[y0 * (w + 1) + x1] -
          integral[y1 * (w + 1) + x0] +
          integral[y0 * (w + 1) + x0];
      final v = gray[y * w + x] * (x1 - x0) * (y1 - y0) * 100 < sum * 86 ? 0 : 255;
      final i = (y * w + x) * 3;
      rgb[i] = rgb[i + 1] = rgb[i + 2] = v;
    }
  }
}

/// Estimates how bright blank paper is in each part of the page and divides it
/// out: paper becomes white and shadows vanish, while ink and colour survive.
void _whitenPaper(Uint8List rgb, int w, int h) {
  final tile = math.max(16, math.max(w, h) ~/ 24);
  final tw = (w / tile).ceil(), th = (h / tile).ceil();
  final paper = List.generate(3, (_) => Float64List(tw * th));
  for (var ty = 0; ty < th; ty++) {
    for (var tx = 0; tx < tw; tx++) {
      for (var ch = 0; ch < 3; ch++) {
        final hist = List.filled(256, 0);
        var n = 0;
        for (var y = ty * tile; y < math.min(h, (ty + 1) * tile); y += 2) {
          for (var x = tx * tile; x < math.min(w, (tx + 1) * tile); x += 2) {
            hist[rgb[(y * w + x) * 3 + ch]]++;
            n++;
          }
        }
        var seen = 0, v = 255;
        while (v > 0 && (seen += hist[v]) < n * 0.15) {
          v--;
        }
        paper[ch][ty * tw + tx] = math.max(70, v).toDouble();
      }
    }
  }
  for (var y = 0; y < h; y++) {
    final fy = ((y + 0.5) / tile - 0.5).clamp(0, th - 1).toDouble();
    final y0 = fy.floor(), y1 = math.min(th - 1, y0 + 1);
    final wy = fy - y0;
    for (var x = 0; x < w; x++) {
      final fx = ((x + 0.5) / tile - 0.5).clamp(0, tw - 1).toDouble();
      final x0 = fx.floor(), x1 = math.min(tw - 1, x0 + 1);
      final wx = fx - x0;
      final i = (y * w + x) * 3;
      for (var ch = 0; ch < 3; ch++) {
        final p = paper[ch];
        final bg = (p[y0 * tw + x0] * (1 - wx) + p[y0 * tw + x1] * wx) * (1 - wy) +
            (p[y1 * tw + x0] * (1 - wx) + p[y1 * tw + x1] * wx) * wy;
        final t = rgb[i + ch] / bg;
        // Slight extra contrast so faint ink reads clearly on the white.
        rgb[i + ch] = _clamp((t - 0.5) * 1.15 * 255 + 0.5 * 255);
      }
    }
  }
}
