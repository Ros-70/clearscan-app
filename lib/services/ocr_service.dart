import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// On-device text recognition using ML Kit's bundled (in-APK) Latin model —
/// no model download, works immediately offline. See DECISIONS.md.
class OcrService {
  final TextRecognizer _recognizer = TextRecognizer(script: TextRecognitionScript.latin);

  Future<String> recognizeText(String imagePath) async {
    final input = InputImage.fromFilePath(imagePath);
    final result = await _recognizer.processImage(input);
    return result.text;
  }

  Future<String> recognizeTextForPages(List<String> imagePaths) async {
    final texts = <String>[];
    for (final path in imagePaths) {
      texts.add(await recognizeText(path));
    }
    return texts.join('\n\n');
  }

  void dispose() {
    _recognizer.close();
  }
}
