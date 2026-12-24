import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/utils/indian_currency.dart';

void main() {
  group('IndianCurrency', () {
    test('formats paise with Indian digit grouping', () {
      expect(IndianCurrency.formatPaise(0), '0.00');
      expect(IndianCurrency.formatPaise(99), '0.99');
      expect(IndianCurrency.formatPaise(99900), '999.00');
      expect(IndianCurrency.formatPaise(100000), '1,000.00');
      expect(IndianCurrency.formatPaise(17550000), '1,75,500.00');
      expect(IndianCurrency.formatPaise(21744450), '2,17,444.50');
      expect(IndianCurrency.formatPaise(1234567890), '1,23,45,678.90');
      expect(IndianCurrency.formatPaise(-17550000), '-1,75,500.00');
      expect(
        IndianCurrency.formatPaise(17550000, symbol: 'Rs. '),
        'Rs. 1,75,500.00',
      );
      expect(
        IndianCurrency.formatPaise(17550000, includePaise: false),
        '1,75,500',
      );
    });

    test('converts between Decimal, strings, and integer paise exactly', () {
      expect(IndianCurrency.paiseToDecimal(17550050), Decimal.parse('175500.5'));
      expect(IndianCurrency.decimalToPaise(Decimal.parse('90.00')), 9000);
      expect(IndianCurrency.decimalToPaise(Decimal.parse('4.505')), 451);
      expect(IndianCurrency.decimalToPaise(Decimal.parse('-4.505')), -451);
      expect(IndianCurrency.parseRupeesToPaise('1,75,500.00'), 17550000);
      expect(
        IndianCurrency.formatDecimal(Decimal.parse('184275.00')),
        '1,84,275.00',
      );
      expect(
        () => IndianCurrency.parseRupeesToPaise('   '),
        throwsFormatException,
      );
    });

    test('rounds rational ratios half-up and rejects non-positive denominator', () {
      expect(
        IndianCurrency.roundRatioHalfUp(BigInt.from(5), BigInt.from(2)),
        3,
      );
      expect(
        IndianCurrency.roundRatioHalfUp(BigInt.from(-5), BigInt.from(2)),
        -3,
      );
      expect(
        IndianCurrency.roundRatioHalfUp(BigInt.from(4), BigInt.from(3)),
        1,
      );
      expect(
        () => IndianCurrency.roundRatioHalfUp(BigInt.one, BigInt.zero),
        throwsArgumentError,
      );
    });

    test('formats GST basis points cleanly', () {
      expect(IndianCurrency.formatGstBps(1800), '18');
      expect(IndianCurrency.formatGstBps(900), '9');
      expect(IndianCurrency.formatGstBps(250), '2.5');
      expect(IndianCurrency.formatGstBps(25), '0.25');
      expect(IndianCurrency.formatGstBps(-500), '-5');
    });
  });
}
