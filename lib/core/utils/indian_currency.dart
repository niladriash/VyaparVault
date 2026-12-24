import 'package:decimal/decimal.dart';

/// Exact Indian currency formatting and integer-paise conversions.
///
/// Uses [int] paise, [BigInt], and [Decimal] exclusively — zero
/// floating-point (`double`/`float`) arithmetic.
abstract final class IndianCurrency {
  static final BigInt _paisePerRupeeBig = BigInt.from(100);
  static final Decimal _half = Decimal.parse('0.5');

  /// Rounds a [Decimal] to the nearest integer (half away from zero).
  static int roundDecimalHalfUp(Decimal value) {
    final bool negative = value < Decimal.zero;
    final Decimal absValue = value.abs();
    final BigInt truncated = absValue.truncate().toBigInt();
    final Decimal fraction = absValue - Decimal.fromBigInt(truncated);
    final BigInt rounded = fraction >= _half
        ? truncated + BigInt.one
        : truncated;
    return (negative ? -rounded : rounded).toInt();
  }

  /// Rounds [numerator] / [denominator] to the nearest integer (half-up).
  ///
  /// Throws [ArgumentError] if [denominator] is not strictly positive.
  static int roundRatioHalfUp(BigInt numerator, BigInt denominator) {
    if (denominator <= BigInt.zero) {
      throw ArgumentError.value(
        denominator,
        'denominator',
        'Denominator must be positive.',
      );
    }
    final bool negative = numerator < BigInt.zero;
    final BigInt absNum = numerator.abs();
    final BigInt quotient = absNum ~/ denominator;
    final BigInt remainder = absNum % denominator;
    final BigInt rounded = (remainder * BigInt.two >= denominator)
        ? quotient + BigInt.one
        : quotient;
    return (negative ? -rounded : rounded).toInt();
  }

  /// Converts an integer paise value to an exact [Decimal] in rupees.
  static Decimal paiseToDecimal(int paise) => Decimal.fromInt(paise).shift(-2);

  /// Converts a rupee [Decimal] to integer paise using half-up rounding.
  static int decimalToPaise(Decimal rupees) =>
      roundDecimalHalfUp(rupees.shift(2));

  /// Parses a rupee string (optionally containing commas) into integer paise.
  ///
  /// Throws [FormatException] on invalid numeric input.
  static int parseRupeesToPaise(String input) {
    final String cleaned = input.trim().replaceAll(',', '');
    if (cleaned.isEmpty) {
      throw const FormatException('Currency input cannot be empty.');
    }
    return decimalToPaise(Decimal.parse(cleaned));
  }

  /// Formats integer [paise] using Indian numbering groups (e.g., `1,75,500.00`).
  static String formatPaise(
    int paise, {
    String symbol = '',
    bool includePaise = true,
  }) {
    final BigInt value = BigInt.from(paise);
    final bool negative = value < BigInt.zero;
    final BigInt absValue = value.abs();

    final BigInt rupees = absValue ~/ _paisePerRupeeBig;
    final BigInt remPaise = absValue % _paisePerRupeeBig;

    final String groupedRupees = _groupIndianDigits(rupees.toString());
    final String sign = negative ? '-' : '';

    if (!includePaise) {
      return '$sign$symbol$groupedRupees';
    }
    final String paiseStr = remPaise.toString().padLeft(2, '0');
    return '$sign$symbol$groupedRupees.$paiseStr';
  }

  /// Formats a rupee [Decimal] using Indian numbering groups (`1,75,500.00`).
  static String formatDecimal(
    Decimal rupees, {
    String symbol = '',
    bool includePaise = true,
  }) => formatPaise(
    decimalToPaise(rupees),
    symbol: symbol,
    includePaise: includePaise,
  );

  /// Formats a basis-points GST rate (e.g., `1800` -> `'18'`, `900` -> `'9'`,
  /// `250` -> `'2.5'`).
  static String formatGstBps(int gstBps) {
    final bool negative = gstBps < 0;
    final int absBps = gstBps.abs();
    final int whole = absBps ~/ 100;
    final int frac = absBps % 100;
    final String sign = negative ? '-' : '';
    if (frac == 0) {
      return '$sign$whole';
    }
    final String fracStr = frac.toString().padLeft(2, '0').replaceFirst(
      RegExp(r'0+$'),
      '',
    );
    return '$sign$whole.$fracStr';
  }

  static String _groupIndianDigits(String digits) {
    if (digits.length <= 3) {
      return digits;
    }
    final String lastThree = digits.substring(digits.length - 3);
    String rest = digits.substring(0, digits.length - 3);
    final List<String> groups = <String>[];
    while (rest.length > 2) {
      groups.add(rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) {
      groups.add(rest);
    }
    return '${groups.reversed.join(',')},$lastThree';
  }
}
