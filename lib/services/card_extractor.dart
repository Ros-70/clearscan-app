import '../models/scan_set.dart';

final _email = RegExp(r'[\w.+-]+@[\w-]+(?:\.[\w-]+)+');
final _phone = RegExp(r'(?:\+\s?)?(?:\(\+?\d{1,4}\)|\d)[\d\s().-]{6,}\d');
final _web = RegExp(r'(?:https?://|www\.)\S+|\b[\w-]+\.(?:com|net|org|io|co|in|uk|au|biz|info)\b', caseSensitive: false);
final _companyWord = RegExp(
  r'\b(?:inc|llc|llp|ltd|limited|pvt|plc|corp|corporation|company|co|group|gmbh|bank|studio|consulting|consultants|'
  r'solutions|services|industries|enterprises|technologies|associates|partners|university|institute|hospital|agency)\b\.?',
  caseSensitive: false,
);
final _titleWord = RegExp(
  r'\b(?:manager|director|engineer|officer|president|ceo|cto|cfo|coo|founder|consultant|sales|marketing|executive|'
  r'analyst|developer|designer|assistant|head|lead|professor|advocate|architect|accountant|representative)\b',
  caseSensitive: false,
);
final _label = RegExp(r'^\s*(?:tel|telephone|phone|ph|mobile|mob|cell|office|fax|e-?mail|web|website|[tmpefw])\s*[:.]\s*',
    caseSensitive: false);

/// Best guess at Name/Company/Phone/Email from a business card's raw text. It
/// won't be right for every layout, so every field stays editable.
CardFields extractCardFields(String text) {
  final lines = text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  final email = _email.firstMatch(text)?.group(0) ?? '';

  // Per line, so digits from neighbouring lines never run together.
  final phones = <({String line, String number})>[];
  for (final line in lines) {
    for (final m in _phone.allMatches(line.replaceAll(_email, ' '))) {
      final number = m.group(0)!.trim();
      final digits = number.replaceAll(RegExp(r'\D'), '').length;
      if (digits >= 7 && digits <= 15) phones.add((line: line, number: number));
    }
  }
  final notFax = phones.where((e) => !RegExp(r'^\s*f(?:ax)?\b', caseSensitive: false).hasMatch(e.line));
  final phone = (notFax.isNotEmpty ? notFax : phones).firstOrNull?.number ?? '';

  final words = lines
      .where((l) =>
          !_email.hasMatch(l) &&
          !_web.hasMatch(l) &&
          !phones.any((e) => e.line == l) &&
          l.replaceFirst(_label, '').isNotEmpty)
      .toList();

  var company = words.where((l) => _companyWord.hasMatch(l) && !_titleWord.hasMatch(l)).firstOrNull ?? '';
  final name = words.where((l) => l != company && !_titleWord.hasMatch(l) && !RegExp(r'\d').hasMatch(l)).firstOrNull ?? '';
  if (company.isEmpty) {
    company = words.where((l) => l != name && !_titleWord.hasMatch(l) && !RegExp(r'\d').hasMatch(l)).firstOrNull ?? '';
  }
  return CardFields(name: name, company: company, phone: phone, email: email);
}
