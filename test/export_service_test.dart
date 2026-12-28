import 'dart:io';

import 'package:clearscan/models/scan_mode.dart';
import 'package:clearscan/models/scan_set.dart';
import 'package:clearscan/services/export_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'test_support.dart';

void main() {
  final temp = setUpTestEnvironment();

  ScanSet scan({int pages = 2, String name = 'Tax: 2024/25'}) => ScanSet(
        id: 'x',
        name: name,
        mode: ScanMode.document,
        createdAt: DateTime(2026),
        recognizedText: 'Hello',
        pages: [
          for (var i = 0; i < pages; i++)
            ScanPage(scanSetId: 'x', pageOrder: i, imagePath: writeJpeg(temp, 'src$i.jpg', width: 300, height: 400)),
        ],
      );

  test('all formats produce real files with usable names', () async {
    final files = await ExportService().export(scan(), ExportFormat.values.toSet());
    expect(files.map((f) => p.basename(f.path)),
        ['Tax- 2024-25.pdf', 'Tax- 2024-25 - page 1.jpg', 'Tax- 2024-25 - page 2.jpg', 'Tax- 2024-25.rtf']);
    final pdf = String.fromCharCodes(files.first.readAsBytesSync());
    expect(pdf, startsWith('%PDF-'));
    expect(RegExp(r'/Type\s*/Page\b').allMatches(pdf), hasLength(2));
    // The sheet has the picture's 3:4 shape, so nothing is cropped or padded.
    final box = RegExp(r'/MediaBox\s*\[\s*0 0 ([\d.]+) ([\d.]+)').firstMatch(pdf)!;
    expect(double.parse(box[1]!) / double.parse(box[2]!), closeTo(0.75, 0.001));
    expect(img.decodeJpg(files[1].readAsBytesSync()), isNotNull);
  });

  test('a missing page file fails loudly instead of exporting a partial PDF', () {
    final s = scan();
    File(s.pages[1].imagePath).deleteSync();
    expect(ExportService().export(s, {ExportFormat.pdf}), throwsA(isA<FileSystemException>()));
  });

  test('names in other scripts survive; empty ones get a fallback', () {
    expect(safeFileName('बिल मार्च'), 'बिल मार्च');
    expect(safeFileName('...'), 'Scan');
    expect(safeFileName('a' * 200).length, 80);
  });

  test('RTF escapes syntax and writes non-English text as Unicode', () {
    expect(buildRtf('a{b}\\c\n'), contains(r'a\{b\}\\c\par'));
    expect(buildRtf('é€'), contains(r'\u233?\u8364?'));
    expect(buildRtf('😀'), contains(r'\u-10179?\u-8704?'));
  });
}
