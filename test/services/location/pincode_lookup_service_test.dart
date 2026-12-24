import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/services/location/pincode_lookup_service.dart';

void main() {
  group('PincodeLookupService', () {
    test('validates 6-digit Indian pincodes', () {
      expect(PincodeLookupService.isValidPincode('711101'), isTrue);
      expect(PincodeLookupService.isValidPincode(' 800001 '), isTrue);
      expect(PincodeLookupService.isValidPincode('011101'), isFalse);
      expect(PincodeLookupService.isValidPincode('71110'), isFalse);
      expect(PincodeLookupService.isValidPincode('ABCDEF'), isFalse);
    });

    test('parses India Post API response including state aliases', () async {
      final PincodeLookupService service = PincodeLookupService(
        fetcher: (Uri uri) async {
          expect(uri.scheme, 'https');
          expect(uri.host, 'api.postalpincode.in');
          if (uri.path.endsWith('110001')) {
            return '[{"Status":"Success","PostOffice":[{"District":"New Delhi","State":"NCT of Delhi"}]}]';
          }
          return '[{"Status":"Success","PostOffice":[{"District":"Howrah","State":"West Bengal"}]}]';
        },
      );

      final PincodeInfo? wb = await service.lookup('711101');
      expect(wb?.city, 'Howrah');
      expect(wb?.stateCode, '19');
      expect(wb?.stateName, 'West Bengal');

      final PincodeInfo? dl = await service.lookup('110001');
      expect(dl?.city, 'New Delhi');
      expect(dl?.stateCode, '07');
      expect(dl?.stateName, 'Delhi');
    });

    test('returns null cleanly when invalid, not found, or offline', () async {
      final PincodeLookupService offline = PincodeLookupService(
        fetcher: (_) async => throw Exception('No network'),
      );
      expect(await offline.lookup('711101'), isNull);
      expect(await offline.lookup('123'), isNull);

      expect(
        PincodeLookupService.parseApiResponse('711101', '[{"Status":"Error"}]'),
        isNull,
      );
    });
  });

  group('StructuredAddress', () {
    test('formats and round-trip parses street, city, and pincode', () {
      const StructuredAddress addr = StructuredAddress(
        street: '12 Industrial Estate, Howrah Road',
        city: 'Howrah',
        pincode: '711101',
      );
      final String formatted = addr.format();
      expect(formatted, '12 Industrial Estate, Howrah Road\nHowrah - 711101');

      final StructuredAddress parsed = StructuredAddress.parse(formatted);
      expect(parsed.street, '12 Industrial Estate, Howrah Road');
      expect(parsed.city, 'Howrah');
      expect(parsed.pincode, '711101');

      expect(
        const StructuredAddress(street: '10 Park St', pincode: '700016')
            .format(),
        '10 Park St\nPIN - 700016',
      );
      expect(StructuredAddress.parse('Legacy single line').street,
          'Legacy single line');
    });
  });
}
