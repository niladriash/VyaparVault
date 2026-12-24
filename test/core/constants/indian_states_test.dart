import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/constants/indian_states.dart';

void main() {
  group('IndianStates', () {
    test('contains all 38 GST state codes 01 through 38', () {
      expect(IndianStates.all.length, 38);
      for (int i = 1; i <= 38; i++) {
        final String code = i.toString().padLeft(2, '0');
        expect(IndianStates.isValidCode(code), isTrue, reason: 'Missing $code');
      }
      expect(IndianStates.isValidCode('00'), isFalse);
      expect(IndianStates.isValidCode('39'), isFalse);
    });

    test('resolves key states and marks legacy codes inactive', () {
      expect(IndianStates.byCode('19')?.name, 'West Bengal');
      expect(IndianStates.byCode(' 10 ')?.name, 'Bihar');
      expect(IndianStates.byCode('37')?.name, 'Andhra Pradesh');
      expect(IndianStates.byCode('38')?.name, 'Ladakh');
      expect(IndianStates.byCode('25')?.isActive, isFalse);
      expect(IndianStates.byCode('28')?.isActive, isFalse);
      expect(IndianStates.active.length, 36);
      expect(IndianStates.byCode('99'), isNull);
    });

    test('looks up states by case-insensitive name', () {
      expect(IndianStates.byName('west bengal')?.code, '19');
      expect(IndianStates.byName('  LADAKH ')?.code, '38');
      expect(IndianStates.byName('Atlantis'), isNull);
    });
  });
}
