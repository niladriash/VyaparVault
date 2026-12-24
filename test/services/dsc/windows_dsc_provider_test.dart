import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/services/dsc/dsc_provider.dart';
import 'package:gst_billing_suite/services/dsc/windows_dsc_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(WindowsDscProvider.channelName);
  late WindowsDscProvider provider;

  setUp(() {
    provider = WindowsDscProvider(channel: channel);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          switch (call.method) {
            case 'listCertificates':
              return <Map<String, Object>>[
                <String, Object>{
                  'thumbprint': 'AABBCCDD',
                  'subjectCn': 'TEST SIGNER',
                  'serialHex': '012345',
                  'notAfterMs': DateTime.utc(2027, 6, 1).millisecondsSinceEpoch,
                  'spkiDer': Uint8List.fromList(<int>[1, 2, 3]),
                },
              ];
            case 'signDigest':
              return Uint8List.fromList(<int>[9, 8, 7, 6]);
            case 'dpapiProtect':
              return Uint8List.fromList(<int>[10, 20, 30]);
            case 'dpapiUnprotect':
              return Uint8List.fromList(<int>[1, 2, 3]);
            case 'copyFileToClipboard':
              return true;
            default:
              return null;
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('lists certs, signs digest, DPAPI wraps, and copies clipboard drop', () async {
    expect(provider.isSupported, isTrue);

    final List<DscCertificate> certs = await provider.listCertificates();
    expect(certs, hasLength(1));
    expect(certs.first.subjectCommonName, 'TEST SIGNER');
    expect(certs.first.spkiBase64, base64Encode(<int>[1, 2, 3]));

    await expectLater(
      provider.signDigest(thumbprint: 'AABBCCDD', digest: Uint8List(16)),
      throwsArgumentError,
    );
    final Uint8List sig = await provider.signDigest(
      thumbprint: 'AABBCCDD',
      digest: Uint8List(32),
    );
    expect(sig, equals(Uint8List.fromList(<int>[9, 8, 7, 6])));

    expect(
      await provider.dpapiProtect(Uint8List.fromList(<int>[1, 2, 3])),
      equals(Uint8List.fromList(<int>[10, 20, 30])),
    );
    expect(
      await provider.dpapiUnprotect(Uint8List.fromList(<int>[10, 20, 30])),
      equals(Uint8List.fromList(<int>[1, 2, 3])),
    );
    expect(await provider.copyFileToClipboard(r'C:\temp\inv.pdf'), isTrue);
  });
}
