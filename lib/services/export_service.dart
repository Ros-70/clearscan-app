import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/scan_set.dart';

class ExportResult {
  final List<File> files;
  ExportResult(this.files);
}

/// Builds the three export formats described in the brief: a combined PDF,
/// per-page images, and a Word-openable .rtf of the recognized text / card
/// fields. RTF was chosen over a full .docx writer for simplicity — it is a
/// plain-text format Word opens natively (see DECISIONS.md).
class ExportService {
  Future<Directory> _exportDir(String scanSetId) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'exports', scanSetId));
    await dir.create(recursive: true);
    return dir;
  }

  Future<File> exportPdf(ScanSet scanSet, {String? reuseExistingPdfPath}) async {
    final dir = await _exportDir(scanSet.id);
    final outFile = File(p.join(dir.path, '${_safeName(scanSet.name)}.pdf'));

    if (reuseExistingPdfPath != null && File(reuseExistingPdfPath).existsSync()) {
      await File(reuseExistingPdfPath).copy(outFile.path);
      return outFile;
    }

    final doc = pw.Document();
    for (final page in scanSet.pages) {
      final bytes = await File(page.imagePath).readAsBytes();
      final image = pw.MemoryImage(bytes);
      doc.addPage(
        pw.Page(
          build: (context) => pw.Center(child: pw.Image(image)),
        ),
      );
    }
    await outFile.writeAsBytes(await doc.save());
    return outFile;
  }

  Future<List<File>> exportImages(ScanSet scanSet) async {
    final dir = await _exportDir(scanSet.id);
    final files = <File>[];
    for (var i = 0; i < scanSet.pages.length; i++) {
      final src = File(scanSet.pages[i].imagePath);
      final ext = p.extension(src.path).isEmpty ? '.jpg' : p.extension(src.path);
      final dest = File(p.join(dir.path, '${_safeName(scanSet.name)}_page${i + 1}$ext'));
      await src.copy(dest.path);
      files.add(dest);
    }
    return files;
  }

  Future<File> exportWordCompatible(ScanSet scanSet) async {
    final dir = await _exportDir(scanSet.id);
    final outFile = File(p.join(dir.path, '${_safeName(scanSet.name)}.rtf'));

    final body = scanSet.cardFields != null
        ? [
            'Name: ${scanSet.cardFields!.name}',
            'Company: ${scanSet.cardFields!.company}',
            'Phone: ${scanSet.cardFields!.phone}',
            'Email: ${scanSet.cardFields!.email}',
          ].join('\\par ')
        : scanSet.recognizedText.replaceAll('\n', '\\par ');

    final rtf = '{\\rtf1\\ansi\\deff0 {\\fonttbl{\\f0 Arial;}}\\f0\\fs24 $body}';
    await outFile.writeAsString(rtf);
    return outFile;
  }

  String _safeName(String name) => name.replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '_');
}
