import 'package:flutter_test/flutter_test.dart';
import 'package:clearscan/services/tags.dart';

void main() {
  group('parseTags', () {
    test('splits, trims, lowercases, dedupes and sorts', () {
      expect(parseTags('Taxes, receipts,TAXES ,  2024'), ['2024', 'receipts', 'taxes']);
    });

    test('empty or blank input yields an empty list', () {
      expect(parseTags(''), isEmpty);
      expect(parseTags('   '), isEmpty);
    });

    test('ignores empty entries from stray commas', () {
      expect(parseTags('receipts,,taxes,'), ['receipts', 'taxes']);
    });
  });

  group('formatTags', () {
    test('round-trips through parseTags', () {
      final formatted = formatTags(['Taxes', 'Receipts', 'taxes']);
      expect(formatted, 'receipts,taxes');
      expect(parseTags(formatted), ['receipts', 'taxes']);
    });

    test('empty list formats to an empty string', () {
      expect(formatTags([]), '');
    });
  });

  group('parseTagInput', () {
    test('behaves the same as parseTags for user-typed text', () {
      expect(parseTagInput('Work, 2024'), ['2024', 'work']);
    });
  });
}
