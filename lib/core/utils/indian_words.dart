import 'package:decimal/decimal.dart';

/// Converts Indian currency amounts, rates, and quantities into exact words
/// matching `docs/SAMPLE_INVOICE_SPEC.md`.
///
/// Uses integer/`BigInt`/`Decimal` logic exclusively — zero `double`/`float`.
abstract final class IndianWords {
  static const List<String> _ones = <String>[
    '',
    'One',
    'Two',
    'Three',
    'Four',
    'Five',
    'Six',
    'Seven',
    'Eight',
    'Nine',
    'Ten',
    'Eleven',
    'Twelve',
    'Thirteen',
    'Fourteen',
    'Fifteen',
    'Sixteen',
    'Seventeen',
    'Eighteen',
    'Nineteen',
  ];

  static const List<String> _tens = <String>[
    '',
    '',
    'Twenty',
    'Thirty',
    'Forty',
    'Fifty',
    'Sixty',
    'Seventy',
    'Eighty',
    'Ninety',
  ];

  static final BigInt _zero = BigInt.zero;
  static final BigInt _hundred = BigInt.from(100);
  static final BigInt _thousand = BigInt.from(1000);
  static final BigInt _lakh = BigInt.from(100000);
  static final BigInt _crore = BigInt.from(10000000);

  /// Formats an integer paise amount in Indian Lakh/Crore words.
  ///
  /// Example: `21744450` ->
  /// `'Two Lakh Seventeen Thousand Four Hundred Forty Four And Paise Fifty Only.'`
  static String formatCurrencyWords(
    int paise, {
    bool includeRupeesPrefix = false,
  }) {
    final BigInt value = BigInt.from(paise);
    final bool negative = value < _zero;
    final BigInt absValue = value.abs();

    final BigInt rupees = absValue ~/ _hundred;
    final int remPaise = (absValue % _hundred).toInt();

    final String prefix = <String>[
      if (negative) 'Minus',
      if (includeRupeesPrefix) 'Rupees',
    ].join(' ');

    final String lead = prefix.isEmpty ? '' : '$prefix ';

    if (rupees == _zero && remPaise == 0) {
      return '${lead}Zero Only.';
    }

    final List<String> parts = <String>[];
    if (rupees > _zero) {
      parts.add(integerToIndianWords(rupees));
    }
    if (remPaise > 0) {
      final String paiseWords = integerToIndianWords(BigInt.from(remPaise));
      if (parts.isNotEmpty) {
        parts.add('And Paise $paiseWords');
      } else {
        parts.add('Paise $paiseWords');
      }
    }

    return '$lead${parts.join(' ')} Only.';
  }

  /// Formats a unit rate (in paise) as words prefixed with `'Rupees'`.
  ///
  /// Example: `9000` -> `'Rupees Ninety Only.'`
  static String formatRateWords(int ratePaise) =>
      formatCurrencyWords(ratePaise, includeRupeesPrefix: true);

  /// Formats a line-item quantity and unit into invoice words.
  ///
  /// Example: `(Decimal.parse('1950'), 'NOS')` ->
  /// `'One Thousand Nine Hundred Fifty Nos only'`
  static String formatQuantityWords(Decimal quantity, String unit) {
    final bool negative = quantity < Decimal.zero;
    final String raw = quantity.abs().toString();
    final List<String> segments = raw.split('.');
    final BigInt whole = BigInt.parse(segments[0]);

    final StringBuffer buffer = StringBuffer();
    if (negative) {
      buffer.write('Minus ');
    }
    buffer.write(integerToIndianWords(whole));

    if (segments.length == 2) {
      final String frac = segments[1].replaceFirst(RegExp(r'0+$'), '');
      if (frac.isNotEmpty) {
        buffer.write(' Point');
        for (int i = 0; i < frac.length; i++) {
          final int digit = int.parse(frac[i]);
          buffer.write(' ');
          buffer.write(digit == 0 ? 'Zero' : _ones[digit]);
        }
      }
    }

    final String formattedUnit = _toTitleCase(unit);
    if (formattedUnit.isNotEmpty) {
      buffer
        ..write(' ')
        ..write(formattedUnit);
    }
    buffer.write(' only');
    return buffer.toString();
  }

  /// Converts a non-negative [BigInt] into Indian Lakh/Crore English words.
  static String integerToIndianWords(BigInt value) {
    if (value < _zero) {
      return 'Minus ${integerToIndianWords(value.abs())}';
    }
    if (value == _zero) {
      return 'Zero';
    }

    final List<String> parts = <String>[];
    BigInt remaining = value;

    if (remaining >= _crore) {
      final BigInt crores = remaining ~/ _crore;
      remaining %= _crore;
      parts.add('${integerToIndianWords(crores)} Crore');
    }
    if (remaining >= _lakh) {
      final int lakhs = (remaining ~/ _lakh).toInt();
      remaining %= _lakh;
      parts.add('${_twoDigitWords(lakhs)} Lakh');
    }
    if (remaining >= _thousand) {
      final int thousands = (remaining ~/ _thousand).toInt();
      remaining %= _thousand;
      parts.add('${_twoDigitWords(thousands)} Thousand');
    }
    if (remaining >= _hundred) {
      final int hundreds = (remaining ~/ _hundred).toInt();
      remaining %= _hundred;
      parts.add('${_ones[hundreds]} Hundred');
    }
    if (remaining > _zero) {
      parts.add(_twoDigitWords(remaining.toInt()));
    }

    return parts.join(' ');
  }

  static String _twoDigitWords(int n) {
    if (n < 20) {
      return _ones[n];
    }
    final int tensPart = n ~/ 10;
    final int onesPart = n % 10;
    if (onesPart == 0) {
      return _tens[tensPart];
    }
    return '${_tens[tensPart]} ${_ones[onesPart]}';
  }

  static String _toTitleCase(String value) {
    final String trimmed = value.trim();
    if (trimmed.isEmpty) {
      return '';
    }
    return trimmed
        .split(RegExp(r'\s+'))
        .map(
          (String word) => word.length == 1
              ? word.toUpperCase()
              : '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}',
        )
        .join(' ');
  }
}
