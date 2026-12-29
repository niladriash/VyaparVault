/// Pure Indian invoice date formatting, parsing, and Financial Year helpers.
///
/// Canonical display format is **`DD/MM/YYYY`** (with optional **`HH:mm`** time
/// for Supply Date & Time). Parsing also accepts legacy `DD-MM-YYYY` and
/// `DD.MM.YYYY` strings cleanly.
abstract final class DateFormatUtils {
  static final RegExp _dmyPattern = RegExp(
    r'^(\d{1,2})[-./](\d{1,2})[-./](\d{4})(?:\s+(\d{1,2}):(\d{2}))?$',
  );

  /// Formats [date] as `DD/MM/YYYY`.
  static String formatDdMmYyyy(DateTime date) {
    final String d = date.day.toString().padLeft(2, '0');
    final String m = date.month.toString().padLeft(2, '0');
    final String y = date.year.toString().padLeft(4, '0');
    return '$d/$m/$y';
  }

  /// Formats [date] and [hour]/[minute] as `DD/MM/YYYY HH:mm`.
  static String formatDdMmYyyyTime(DateTime date, int hour, int minute) {
    final String hh = hour.toString().padLeft(2, '0');
    final String mm = minute.toString().padLeft(2, '0');
    return '${formatDdMmYyyy(date)} $hh:$mm';
  }

  /// Returns today's local date formatted as `DD/MM/YYYY`.
  static String todayDdMmYyyy() => formatDdMmYyyy(DateTime.now());

  /// Normalizes a stored date string for display as `DD/MM/YYYY` (preserving
  /// `HH:mm` when present). Returns [raw] unchanged if not parseable.
  static String displayDdMmYyyy(String raw) {
    final RegExpMatch? match = _dmyPattern.firstMatch(raw.trim());
    if (match == null) {
      return raw;
    }
    final DateTime? parsed = tryParseDate(raw);
    if (parsed == null) {
      return raw;
    }
    if (match.group(4) != null && match.group(5) != null) {
      return formatDdMmYyyyTime(parsed, parsed.hour, parsed.minute);
    }
    return formatDdMmYyyy(parsed);
  }

  /// Parses `DD/MM/YYYY`, `DD-MM-YYYY`, or `DD.MM.YYYY` (with optional `HH:mm`).
  ///
  /// Returns `null` if [raw] is empty or invalid.
  static DateTime? tryParseDate(String raw) {
    final RegExpMatch? match = _dmyPattern.firstMatch(raw.trim());
    if (match == null) {
      return null;
    }
    final int day = int.parse(match.group(1)!);
    final int month = int.parse(match.group(2)!);
    final int year = int.parse(match.group(3)!);
    final int hour = match.group(4) == null ? 0 : int.parse(match.group(4)!);
    final int minute = match.group(5) == null ? 0 : int.parse(match.group(5)!);

    if (month < 1 ||
        month > 12 ||
        day < 1 ||
        day > 31 ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      return null;
    }
    final DateTime candidate = DateTime(year, month, day, hour, minute);
    if (candidate.year != year ||
        candidate.month != month ||
        candidate.day != day) {
      return null;
    }
    return candidate;
  }

  /// Computes the Indian Financial Year label (e.g., `'26-27'`) for [date].
  ///
  /// April 1 through March 31 forms one FY (`2026-04-01` → `'26-27'`,
  /// `2026-03-31` → `'25-26'`).
  static String financialYearFromDate(DateTime date) {
    final int startYear = date.month >= 4 ? date.year : date.year - 1;
    final int endYear = startYear + 1;
    final String startShort = (startYear % 100).toString().padLeft(2, '0');
    final String endShort = (endYear % 100).toString().padLeft(2, '0');
    return '$startShort-$endShort';
  }

  /// Computes the Financial Year label from a formatted date string, or `null`.
  static String? financialYearFromString(String raw) {
    final DateTime? parsed = tryParseDate(raw);
    return parsed == null ? null : financialYearFromDate(parsed);
  }
}
