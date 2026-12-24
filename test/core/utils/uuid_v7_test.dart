import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/utils/uuid_v7.dart';

void main() {
  group('UuidV7', () {
    test('generates valid RFC 9562 UUIDv7 strings', () {
      final String id = UuidV7.generate();
      expect(UuidV7.isValid(id), isTrue);
      expect(id.length, 36);
      expect(id[14], '7');
      expect(<String>{'8', '9', 'a', 'b'}, contains(id[19]));
    });

    test('encodes timestamp in leading 48 bits for chronological sorting', () {
      final DateTime t1 = DateTime.utc(2026, 1, 1, 0, 0, 0);
      final DateTime t2 = DateTime.utc(2026, 1, 1, 0, 0, 1);

      final String id1 = UuidV7.generate(nowUtc: t1, random: Random(1));
      final String id2 = UuidV7.generate(nowUtc: t2, random: Random(1));

      expect(id1.compareTo(id2), lessThan(0));
      expect(UuidV7.isValid(id1), isTrue);
      expect(UuidV7.isValid(id2), isTrue);
    });

    test('rejects timestamps before Unix epoch and detects invalid UUIDv7', () {
      expect(
        () => UuidV7.generate(nowUtc: DateTime.utc(1969, 12, 31)),
        throwsArgumentError,
      );
      expect(UuidV7.isValid('not-a-uuid'), isFalse);
      expect(
        UuidV7.isValid('01950000-0000-4000-8000-000000000000'),
        isFalse,
      );
    });
  });
}
