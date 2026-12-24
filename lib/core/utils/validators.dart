import '../constants/indian_states.dart';

/// Pure validation and filename-sanitization utilities for GST domain inputs.
abstract final class Validators {
  static const String _gstinCharset = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';

  static final RegExp _gstinPattern = RegExp(
    r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$',
  );
  static final RegExp _panPattern = RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$');
  static final RegExp _ifscPattern = RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$');
  static final RegExp _emailPattern = RegExp(
    r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$',
  );
  static final RegExp _phoneDigitsPattern = RegExp(r'^(?:\+91|91|0)?([6-9][0-9]{9})$');
  static final RegExp _unsafeFileChars = RegExp(r'[^A-Za-z0-9._\-]+');
  static final RegExp _multiUnderscore = RegExp(r'_+');
  static final Set<String> _windowsReservedNames = <String>{
    'CON',
    'PRN',
    'AUX',
    'NUL',
    'COM1',
    'COM2',
    'COM3',
    'COM4',
    'COM5',
    'COM6',
    'COM7',
    'COM8',
    'COM9',
    'LPT1',
    'LPT2',
    'LPT3',
    'LPT4',
    'LPT5',
    'LPT6',
    'LPT7',
    'LPT8',
    'LPT9',
  };

  /// Computes the official GSTIN mod-36 check character for a 14-char prefix.
  ///
  /// Throws [ArgumentError] if [prefix14] is not exactly 14 alphanumeric chars.
  static String computeGstinCheckDigit(String prefix14) {
    final String normalized = prefix14.trim().toUpperCase();
    if (normalized.length != 14) {
      throw ArgumentError.value(
        prefix14,
        'prefix14',
        'Must be exactly 14 characters.',
      );
    }

    int sum = 0;
    for (int i = 0; i < 14; i++) {
      final int codePoint = _gstinCharset.indexOf(normalized[i]);
      if (codePoint < 0) {
        throw ArgumentError.value(
          prefix14,
          'prefix14',
          'Contains non-alphanumeric character at index $i.',
        );
      }
      final int factor = i.isEven ? 1 : 2;
      final int product = codePoint * factor;
      sum += (product ~/ 36) + (product % 36);
    }

    final int checkCodePoint = (36 - (sum % 36)) % 36;
    return _gstinCharset[checkCodePoint];
  }

  /// Validates a 15-char Indian GSTIN (format, state code, and mod-36 check).
  static bool isValidGstin(String gstin) {
    final String normalized = gstin.trim().toUpperCase();
    if (!_gstinPattern.hasMatch(normalized)) {
      return false;
    }
    final String stateCode = normalized.substring(0, 2);
    if (!IndianStates.isValidCode(stateCode)) {
      return false;
    }
    final String expectedCheck = computeGstinCheckDigit(
      normalized.substring(0, 14),
    );
    return normalized[14] == expectedCheck;
  }

  /// Validates a 10-char Indian PAN (`AAAAA9999A`).
  static bool isValidPan(String pan) =>
      _panPattern.hasMatch(pan.trim().toUpperCase());

  /// Validates an 11-char Indian IFSC code (`AAAA0XXXXXX`).
  static bool isValidIfsc(String ifsc) =>
      _ifscPattern.hasMatch(ifsc.trim().toUpperCase());

  /// Validates an email address format.
  static bool isValidEmail(String email) {
    final String trimmed = email.trim();
    if (trimmed.isEmpty || trimmed.length > 254 || trimmed.contains('..')) {
      return false;
    }
    return _emailPattern.hasMatch(trimmed);
  }

  /// Validates an Indian 10-digit mobile number (optional `+91`/`91`/`0`).
  static bool isValidIndianPhone(String phone) {
    final String compact = phone.replaceAll(RegExp(r'[\s\-()]'), '');
    return _phoneDigitsPattern.hasMatch(compact);
  }

  /// Normalizes a valid Indian phone number to its 10-digit core form, or `null`.
  static String? normalizeIndianPhone(String phone) {
    final String compact = phone.replaceAll(RegExp(r'[\s\-()]'), '');
    final RegExpMatch? match = _phoneDigitsPattern.firstMatch(compact);
    return match?.group(1);
  }

  /// Sanitizes an invoice number into a safe single-segment filename stem.
  ///
  /// Blocks path traversal (`..`, `/`, `\`), Windows reserved characters and
  /// device names, control characters, and trailing dots/spaces.
  static String sanitizeInvoiceFilename(
    String invoiceNo, {
    String fallback = 'invoice',
  }) {
    String sanitized = invoiceNo.trim();
    // Neutralize traversal sequences and directory separators first.
    sanitized = sanitized
        .replaceAll('..', '_')
        .replaceAll('/', '_')
        .replaceAll(r'\', '_')
        .replaceAll(_unsafeFileChars, '_')
        .replaceAll(_multiUnderscore, '_');

    // Strip leading/trailing underscores and dots that could hide files or
    // violate Windows filename rules.
    sanitized = sanitized.replaceAll(RegExp(r'^[._]+|[._]+$'), '');

    if (sanitized.isEmpty) {
      return fallback;
    }

    // Limit length so full paths stay well within Windows MAX_PATH.
    if (sanitized.length > 100) {
      sanitized = sanitized.substring(0, 100).replaceAll(RegExp(r'[._]+$'), '');
    }

    final String stemUpper = sanitized.split('.').first.toUpperCase();
    if (_windowsReservedNames.contains(stemUpper)) {
      sanitized = '_$sanitized';
    }

    return sanitized.isEmpty ? fallback : sanitized;
  }
}
