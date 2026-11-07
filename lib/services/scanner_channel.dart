import 'package:flutter/services.dart';

class DocumentScanResult {
  final List<String> pageImagePaths;
  final String? pdfPath;
  final bool cancelled;

  DocumentScanResult({required this.pageImagePaths, this.pdfPath, required this.cancelled});
}

/// Dart side of the hand-written platform channel in MainActivity.kt that
/// launches Google's GmsDocumentScanner (ML Kit Document Scanner UI).
class DocumentScannerChannel {
  static const _channel = MethodChannel('com.skeptonic.clearscan/document_scanner');

  Future<DocumentScanResult> scan({int pageLimit = 20}) async {
    final result = await _channel.invokeMethod<Map<Object?, Object?>>(
      'scanDocument',
      {'pageLimit': pageLimit},
    );
    if (result == null) {
      return DocumentScanResult(pageImagePaths: [], cancelled: true);
    }
    final rawPages = (result['pages'] as List?) ?? const [];
    final pages = rawPages
        .map((p) => Uri.parse(p.toString()).toFilePath())
        .toList(growable: false);
    final pdfUriString = result['pdfUri'] as String?;
    final pdfPath = pdfUriString != null ? Uri.parse(pdfUriString).toFilePath() : null;
    final cancelled = result['cancelled'] as bool? ?? false;
    return DocumentScanResult(pageImagePaths: pages, pdfPath: pdfPath, cancelled: cancelled);
  }
}
