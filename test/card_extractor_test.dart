import 'package:clearscan/services/card_extractor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void check(String text, {String name = '', String company = '', String phone = '', String email = ''}) {
    final f = extractCardFields(text);
    expect((f.name, f.company, f.phone, f.email), (name, company, phone, email));
  }

  test('a clean card', () {
    check('Jane Doe\nAcme Corp\n+1 555-123-4567\njane.doe@acme.com',
        name: 'Jane Doe', company: 'Acme Corp', phone: '+1 555-123-4567', email: 'jane.doe@acme.com');
  });
  test('phone and email on one line', () {
    check('John Smith\nBuilders LLC\n555-867-5309 john@builders.com',
        name: 'John Smith', company: 'Builders LLC', phone: '555-867-5309', email: 'john@builders.com');
  });
  test('no email, and an area code in brackets is kept', () {
    check('Alex Kim\nKim Consulting\n(02) 9876 5432', name: 'Alex Kim', company: 'Kim Consulting', phone: '(02) 9876 5432');
  });
  test('company printed above the name, with a job title', () {
    check('ACME INDUSTRIES LTD\nJane Doe\nSales Manager\nTel: +91 98765 43210\nwww.acme.in\nE: jane@acme.in',
        name: 'Jane Doe', company: 'ACME INDUSTRIES LTD', phone: '+91 98765 43210', email: 'jane@acme.in');
  });
  test('street address and fax are not mistaken for name, company or phone', () {
    check('Pat Lee\nLee Design Studio\n12 High Street\nFax: 020 7946 0999\nTel: 020 7946 0123',
        name: 'Pat Lee', company: 'Lee Design Studio', phone: '020 7946 0123');
  });
  test('digits on neighbouring lines never join into one number', () {
    check('Sam\n020 7946 0123\n020 7946 0456', name: 'Sam', phone: '020 7946 0123');
  });
  test('one line, and nothing at all', () {
    check('Just One Line', name: 'Just One Line');
    check('');
  });
}
