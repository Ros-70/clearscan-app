import '../models/scan_set.dart';

/// Splits raw OCR text from a business card into Name/Company/Phone/Email.
///
/// Ported from the HTML prototype's `extractCardFields()` — a reasonable
/// starting heuristic, not a perfect parser: it reapplies the same regexes
/// to real recognized text instead of a hardcoded sample.
CardFields extractCardFields(String text) {
  final lines = text
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();

  final emailMatch = RegExp(r'[\w.+-]+@[\w-]+\.[\w.-]+').firstMatch(text);
  final phoneMatch = RegExp(r'(\+?\d[\d\s-]{7,}\d)').firstMatch(text);

  final email = emailMatch?.group(0) ?? '';
  final phone = phoneMatch?.group(0)?.trim() ?? '';

  final rest = lines
      .where((l) => !(email.isNotEmpty && l.contains(email)) && !(phone.isNotEmpty && l.contains(phone)))
      .toList();

  final name = rest.isNotEmpty ? rest.first : '';
  final company = (rest.length > 1) ? rest.last : '';

  return CardFields(name: name, company: company, phone: phone, email: email);
}
