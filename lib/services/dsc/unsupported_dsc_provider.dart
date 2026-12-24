import 'dart:typed_data';

import 'dsc_provider.dart';

/// Fallback [DscProvider] for platforms without an active hardware DSC bridge.
final class UnsupportedDscProvider implements DscProvider {
  /// Creates an [UnsupportedDscProvider].
  const UnsupportedDscProvider();

  @override
  bool get isSupported => false;

  @override
  Future<List<DscCertificate>> listCertificates() async =>
      const <DscCertificate>[];

  @override
  Future<Uint8List> signDigest({
    required String thumbprint,
    required Uint8List digest,
  }) => Future<Uint8List>.error(
    UnsupportedError('Hardware DSC signing is not available on this platform.'),
  );
}
