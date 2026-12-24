import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/utils/validators.dart';

void main() {
  group('Validators.isValidGstin', () {
    test('accepts valid GSTIN with verified mod-36 check digit', () {
      final String prefix = '19ABCDE1234F1Z';
      final String check = Validators.computeGstinCheckDigit(prefix);
      final String valid = '$prefix$check';
      expect(Validators.isValidGstin(valid), isTrue);
      expect(Validators.isValidGstin('  ${valid.toLowerCase()}  '), isTrue);
    });

    test('rejects bad format, invalid state code, and wrong check digit', () {
      const String prefix = '19ABCDE1234F1Z';
      final String check = Validators.computeGstinCheckDigit(prefix);
      final String wrongCheck = check == '0' ? '1' : '0';
      expect(Validators.isValidGstin('$prefix$wrongCheck'), isFalse);
      expect(Validators.isValidGstin('99ABCDE1234F1Z5'), isFalse);
      expect(Validators.isValidGstin('19ABCDE1234F1A5'), isFalse);
      expect(Validators.isValidGstin('SHORT'), isFalse);
    });

    test('computeGstinCheckDigit rejects invalid prefix length or chars', () {
      expect(
        () => Validators.computeGstinCheckDigit('19ABC'),
        throwsArgumentError,
      );
      expect(
        () => Validators.computeGstinCheckDigit('19ABCDE1234F!Z'),
        throwsArgumentError,
      );
    });
  });

  group('Validators PAN, IFSC, Email, Phone', () {
    test('validates PAN format', () {
      expect(Validators.isValidPan('ABCDE1234F'), isTrue);
      expect(Validators.isValidPan('abcde1234f'), isTrue);
      expect(Validators.isValidPan('12345ABCDE'), isFalse);
      expect(Validators.isValidPan('ABCDE123F'), isFalse);
    });

    test('validates IFSC format', () {
      expect(Validators.isValidIfsc('SBIN0001234'), isTrue);
      expect(Validators.isValidIfsc('hdfc0abc123'), isTrue);
      expect(Validators.isValidIfsc('SBIN1001234'), isFalse);
      expect(Validators.isValidIfsc('SBIN000123'), isFalse);
    });

    test('validates email format', () {
      expect(Validators.isValidEmail('billing@example.com'), isTrue);
      expect(Validators.isValidEmail('bad..addr@example.com'), isFalse);
      expect(Validators.isValidEmail(''), isFalse);
      expect(Validators.isValidEmail('missing-at.example.com'), isFalse);
      expect(Validators.isValidEmail('${'a' * 250}@example.com'), isFalse);
    });

    test('validates and normalizes Indian phone numbers', () {
      expect(Validators.isValidIndianPhone('9876543210'), isTrue);
      expect(Validators.isValidIndianPhone('+91 98765-43210'), isTrue);
      expect(Validators.isValidIndianPhone('09876543210'), isTrue);
      expect(Validators.isValidIndianPhone('5123456789'), isFalse);
      expect(Validators.normalizeIndianPhone('+91 (98765) 43210'), '9876543210');
      expect(Validators.normalizeIndianPhone('12345'), isNull);
    });
  });

  group('Validators.sanitizeInvoiceFilename', () {
    test('sanitizes slashes and preserves readable invoice identifiers', () {
      expect(
        Validators.sanitizeInvoiceFilename('SDI/ER/26-27/W1-0036'),
        'SDI_ER_26-27_W1-0036',
      );
    });

    test('blocks path traversal, invalid chars, and reserved names', () {
      expect(
        Validators.sanitizeInvoiceFilename(r'..\..\etc/passwd'),
        'etc_passwd',
      );
      expect(
        Validators.sanitizeInvoiceFilename('INV:01*?"<>|'),
        'INV_01',
      );
      expect(Validators.sanitizeInvoiceFilename('CON'), '_CON');
      expect(Validators.sanitizeInvoiceFilename('lpt1.pdf'), '_lpt1.pdf');
      expect(Validators.sanitizeInvoiceFilename('...///...'), 'invoice');
      expect(
        Validators.sanitizeInvoiceFilename('A' * 150).length,
        100,
      );
    });
  });
}
