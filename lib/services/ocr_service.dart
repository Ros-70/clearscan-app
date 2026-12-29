import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'native.dart';

enum OcrEngine {
  printed('Printed'),
  handwriting('Handwriting');

  const OcrEngine(this.label);
  final String label;
}

typedef OcrProgress = void Function(double fraction);

/// Text recognition that runs entirely on the phone: ML Kit for print, and
/// for handwriting our own reader (see HandwritingReader.kt).
class OcrService {
  Future<String> recognize(List<String> pages, OcrEngine engine, {OcrProgress? onProgress}) async {
    final read = switch (engine) { OcrEngine.printed => _printed, OcrEngine.handwriting => _handwriting };
    final texts = <String>[];
    try {
      for (final (i, page) in pages.indexed) {
        void report(double f) => onProgress?.call((i + f) / pages.length);
        report(0);
        texts.add((await read(page, report)).trim());
        report(1);
      }
    } finally {
      if (engine == OcrEngine.handwriting) await HandwritingModel().release();
    }
    return texts.where((t) => t.isNotEmpty).join('\n\n');
  }

  Future<String> _printed(String page, OcrProgress report) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      return (await recognizer.processImage(InputImage.fromFilePath(page))).text;
    } finally {
      await recognizer.close();
    }
  }

  Future<String> _handwriting(String page, OcrProgress report) async {
    final model = HandwritingModel();
    final count = await model.open(page);
    final lines = <String>[];
    for (var i = 0; i < count; i++) {
      lines.add(await model.readLine(i));
      report((i + 1) / count);
    }
    return lines.where((l) => l.isNotEmpty).join('\n');
  }
}
