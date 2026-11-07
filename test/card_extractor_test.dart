import 'package:flutter_test/flutter_test.dart';
import 'package:clearscan/services/card_extractor.dart';

void main() {
  group('extractCardFields', () {
    test('clean card with name, title line, phone and email', () {
      const text = 'Jane Doe\nAcme Corp\n+1 555-123-4567\njane.doe@acme.com';
      final fields = extractCardFields(text);
      expect(fields.name, 'Jane Doe');
      expect(fields.company, 'Acme Corp');
      expect(fields.phone, '+1 555-123-4567');
      expect(fields.email, 'jane.doe@acme.com');
    });

    test('phone and email share one line', () {
      const text = 'John Smith\nBuilders LLC\n555-867-5309 john@builders.com';
      final fields = extractCardFields(text);
      expect(fields.name, 'John Smith');
      expect(fields.company, 'Builders LLC');
      expect(fields.phone, '555-867-5309');
      expect(fields.email, 'john@builders.com');
    });

    test('card with no email at all', () {
      // The phone regex (ported from the prototype) matches runs of
      // digits/spaces/dashes, so a leading "(02)" with parentheses is not
      // picked up as part of the phone number - same limitation as the HTML
      // prototype it's ported from.
      const text = 'Alex Kim\nKim Consulting\n(02) 9876 5432';
      final fields = extractCardFields(text);
      expect(fields.name, 'Alex Kim');
      expect(fields.company, 'Kim Consulting');
      expect(fields.phone, '9876 5432');
      expect(fields.email, '');
    });

    test('single line of text only sets name, leaves company blank', () {
      const text = 'Just One Line';
      final fields = extractCardFields(text);
      expect(fields.name, 'Just One Line');
      expect(fields.company, '');
    });

    test('empty text yields empty fields', () {
      final fields = extractCardFields('');
      expect(fields.name, '');
      expect(fields.company, '');
      expect(fields.phone, '');
      expect(fields.email, '');
    });

    test('blank lines are ignored when picking name/company', () {
      const text = '\n\nPat Lee\n\nLee Design Studio\n\nhello@leedesign.io';
      final fields = extractCardFields(text);
      expect(fields.name, 'Pat Lee');
      expect(fields.company, 'Lee Design Studio');
      expect(fields.email, 'hello@leedesign.io');
    });
  });
}
