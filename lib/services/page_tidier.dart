import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'image_filters.dart';
import 'page_store.dart';

/// Finishing touches for freshly scanned pages, so they rarely need adjusting:
/// turns the page the right way up by its text and, if [clean], removes shadows.
/// Both are ordinary edits, undone with Reset in the Adjust screen.
class PageTidier {
  final bool clean;
  const PageTidier({required this.clean});

  Future<void> tidy(String path) async {
    final store = PageStore();
    if (!(await store.editOf(path)).isIdentity) return;
    final edit = PageEdit(
      filter: clean ? ScanFilter.document : ScanFilter.original,
      quarterTurns: await _turnsNeeded(path),
    );
    if (!edit.isIdentity) await store.applyEdit(path, edit);
  }

  Future<int> _turnsNeeded(String path) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final text = await recognizer.processImage(InputImage.fromFilePath(path));
      return quarterTurnsToUpright([
        for (final block in text.blocks)
          for (final line in block.lines)
            if (line.angle != null) (angle: line.angle!, letters: line.text.length),
      ]);
    } finally {
      await recognizer.close();
    }
  }
}

/// Clockwise quarter turns that make text lines at these angles (degrees,
/// clockwise) upright. Zero unless most of the text clearly agrees.
int quarterTurnsToUpright(List<({double angle, int letters})> lines) {
  final votes = [0, 0, 0, 0];
  for (final line in lines) {
    if (line.letters < 4) continue; // too short to have a reliable direction
    votes[(line.angle / 90).round() % 4] += line.letters;
  }
  final total = votes.reduce((a, b) => a + b);
  for (var quarter = 1; quarter < 4; quarter++) {
    if (total >= 20 && votes[quarter] > total * 0.7) return 4 - quarter;
  }
  return 0;
}
