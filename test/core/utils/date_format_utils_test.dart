import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/utils/date_format_utils.dart';

void main() {
  group('DateFormatUtils', () {
    test('formats dates and timestamps as DD/MM/YYYY / DD/MM/YYYY HH:mm', () {
      final DateTime dt = DateTime(2026, 4, 5);
      expect(DateFormatUtils.formatDdMmYyyy(dt), '05/04/2026');
      expect(DateFormatUtils.formatDdMmYyyyTime(dt, 9, 7), '05/04/2026 09:07');
      expect(
        DateFormatUtils.todayDdMmYyyy(),
        matches(RegExp(r'^\d{2}/\d{2}/\d{4}$')),
      );
      expect(DateFormatUtils.displayDdMmYyyy('05.04.2026'), '05/04/2026');
      expect(DateFormatUtils.displayDdMmYyyy('05-04-2026'), '05/04/2026');
      expect(
        DateFormatUtils.displayDdMmYyyy('05-04-2026 14:35'),
        '05/04/2026 14:35',
      );
      expect(DateFormatUtils.displayDdMmYyyy('invalid'), 'invalid');
    });

    test('parses DD-MM-YYYY, legacy DD.MM.YYYY, DD/MM/YYYY, and HH:mm', () {
      expect(
        DateFormatUtils.tryParseDate('24-12-2026'),
        DateTime(2026, 12, 24),
      );
      expect(
        DateFormatUtils.tryParseDate('24.12.2026'),
        DateTime(2026, 12, 24),
      );
      expect(
        DateFormatUtils.tryParseDate('24/12/2026'),
        DateTime(2026, 12, 24),
      );
      expect(
        DateFormatUtils.tryParseDate('05-04-2026 14:35'),
        DateTime(2026, 4, 5, 14, 35),
      );
    });

    test('rejects invalid calendar dates and malformed strings', () {
      expect(DateFormatUtils.tryParseDate(''), isNull);
      expect(DateFormatUtils.tryParseDate('31-02-2026'), isNull);
      expect(DateFormatUtils.tryParseDate('29-02-2025'), isNull);
      expect(DateFormatUtils.tryParseDate('10-13-2026'), isNull);
      expect(DateFormatUtils.tryParseDate('10-04-2026 25:00'), isNull);
      expect(DateFormatUtils.tryParseDate('2026-04-10'), isNull);
    });

    test('computes Indian Financial Year across Apr-Mar boundary', () {
      expect(
        DateFormatUtils.financialYearFromDate(DateTime(2026, 3, 31)),
        '25-26',
      );
      expect(
        DateFormatUtils.financialYearFromDate(DateTime(2026, 4, 1)),
        '26-27',
      );
      expect(DateFormatUtils.financialYearFromString('15.01.2026'), '25-26');
      expect(DateFormatUtils.financialYearFromString('15-05-2026'), '26-27');
      expect(DateFormatUtils.financialYearFromString('invalid'), isNull);
    });
  });
}
