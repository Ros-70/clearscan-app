import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/scan_set.dart';

enum ExportFormat {
  pdf('PDF', 'All pages in one file'),
  images('Images', 'One JPEG per page'),
  word('Word document', 'The text only, as .rtf');

  const ExportFormat(this.label, this.description);
  final String label;
  final String description;
}

/// Builds export files in a temporary folder, ready to share or copy elsewhere.
class ExportService {
  Future<List<File>> export(ScanSet scan, Set<ExportFormat> formats) async {
    final temp = await getTemporaryDirectory();
    final dir = Directory(p.join(temp.path, 'exports'));
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    final base = p.join(dir.path, safeFileName(scan.name));
    return [
      if (formats.contains(ExportFormat.pdf)) await _pdf(scan, '$base.pdf'),
      if (formats.contains(ExportFormat.images)) ...await _images(scan, base),
      if (formats.contains(ExportFormat.word)) await File('$base.rtf').writeAsString(buildRtf(exportText(scan))),
    ];
  }

  Future<File> _pdf(ScanSet scan, String path) async {
    final doc = pw.Document(title: scan.name, creator: 'ClearScan');
    for (final page in scan.pages) {
      final image = pw.MemoryImage(await File(page.imagePath).readAsBytes());
      // A4-width sheet cut to the picture's own shape: no margins, no cropping.
      final width = PdfPageFormat.a4.width;
      final format = PdfPageFormat(width, width * image.height! / image.width!);
      doc.addPage(pw.Page(
        pageFormat: format,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(image, fit: pw.BoxFit.fill),
      ));
    }
    return File(path).writeAsBytes(await doc.save());
  }

  Future<List<File>> _images(ScanSet scan, String base) async => [
        for (final (i, page) in scan.pages.indexed)
          await File(page.imagePath).copy(scan.pages.length == 1 ? '$base.jpg' : '$base - page ${i + 1}.jpg'),
      ];
}

String exportText(ScanSet scan) {
  final card = scan.cardFields;
  if (card == null) return scan.recognizedText;
  return [
    if (card.name.isNotEmpty) 'Name: ${card.name}',
    if (card.company.isNotEmpty) 'Company: ${card.company}',
    if (card.phone.isNotEmpty) 'Phone: ${card.phone}',
    if (card.email.isNotEmpty) 'Email: ${card.email}',
  ].join('\n');
}

/// Drops only what file systems forbid, so names in any language survive.
String safeFileName(String name) {
  final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '-').replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  if (cleaned.isEmpty) return 'Scan';
  final runes = cleaned.runes;
  return runes.length <= 80 ? cleaned : String.fromCharCodes(runes.take(80)).trim();
}

/// RTF is ASCII with escapes: braces and backslashes are syntax, and anything
/// non-English must be written as \uN or Word shows garbage.
String buildRtf(String text) {
  final out = StringBuffer(r'{\rtf1\ansi\ansicpg1252\deff0\uc1{\fonttbl{\f0 Calibri;}}\f0\fs24 ');
  for (final unit in text.replaceAll('\r\n', '\n').codeUnits) {
    switch (unit) {
      case 0x0a:
        out.write('\\par\n');
      case 0x09:
        out.write(r'\tab ');
      case 0x5c || 0x7b || 0x7d:
        out.write('\\${String.fromCharCode(unit)}');
      case > 0x7e:
        out.write('\\u${unit > 32767 ? unit - 65536 : unit}?');
      case >= 0x20:
        out.writeCharCode(unit);
    }
  }
  return (out..write('}')).toString();
}
