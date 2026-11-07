import 'scan_mode.dart';

/// In-progress capture session, analogous to the HTML prototype's global
/// `session` object — carried through the screens of one capture flow.
class ScanSession {
  final ScanMode mode;
  final List<String> pageImagePaths;
  String? pdfPath;
  String recognizedText;
  final Map<String, String> cardFields;

  ScanSession({
    required this.mode,
    List<String>? pageImagePaths,
    this.pdfPath,
    this.recognizedText = '',
    Map<String, String>? cardFields,
  })  : pageImagePaths = pageImagePaths ?? [],
        cardFields = cardFields ?? {'name': '', 'company': '', 'phone': '', 'email': ''};
}
