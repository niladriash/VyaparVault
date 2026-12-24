import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/utils/indian_words.dart';

void main() {
  group('IndianWords', () {
    test('matches golden invoice fixture strings verbatim', () {
      expect(
        IndianWords.formatQuantityWords(Decimal.parse('1950'), 'NOS'),
        'One Thousand Nine Hundred Fifty Nos only',
      );
      expect(IndianWords.formatRateWords(9000), 'Rupees Ninety Only.');
      expect(
        IndianWords.formatCurrencyWords(21744450),
        'Two Lakh Seventeen Thousand Four Hundred Forty Four And Paise Fifty Only.',
      );
    });

    test('handles zero, paise-only, crores, negatives, and rate paise', () {
      expect(IndianWords.formatCurrencyWords(0), 'Zero Only.');
      expect(
        IndianWords.formatCurrencyWords(0, includeRupeesPrefix: true),
        'Rupees Zero Only.',
      );
      expect(IndianWords.formatCurrencyWords(50), 'Paise Fifty Only.');
      expect(
        IndianWords.formatCurrencyWords(-1200000000),
        'Minus One Crore Twenty Lakh Only.',
      );
      expect(
        IndianWords.formatRateWords(9050),
        'Rupees Ninety And Paise Fifty Only.',
      );
      expect(
        IndianWords.integerToIndianWords(BigInt.from(-15)),
        'Minus Fifteen',
      );
      expect(IndianWords.integerToIndianWords(BigInt.zero), 'Zero');
    });

    test('handles fractional, negative, empty-unit, and single-char units', () {
      expect(
        IndianWords.formatQuantityWords(Decimal.parse('12.05'), 'KG'),
        'Twelve Point Zero Five Kg only',
      );
      expect(
        IndianWords.formatQuantityWords(Decimal.parse('-3'), 'M'),
        'Minus Three M only',
      );
      expect(
        IndianWords.formatQuantityWords(Decimal.parse('10'), '   '),
        'Ten only',
      );
    });
  });
}
