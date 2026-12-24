import 'dart:typed_data';

/// Metadata describing an X.509 signing certificate discovered on a DSC token.
final class DscCertificate {
  /// Creates a [DscCertificate] descriptor.
  const DscCertificate({
    required this.thumbprint,
    required this.subjectCommonName,
    required this.serialNumber,
    required this.spkiBase64,
    required this.notAfterUtc,
    this.certDer,
  });

  /// Hex-encoded certificate thumbprint (SHA-1/SHA-256 depending on provider).
  final String thumbprint;

  /// Subject Common Name (CN) displayed on invoice signatures.
  final String subjectCommonName;

  /// Certificate serial number in hex format.
  final String serialNumber;

  /// Base64-encoded SubjectPublicKeyInfo (DER) for independent verification.
  final String spkiBase64;

  /// Certificate expiration timestamp in UTC.
  final DateTime notAfterUtc;

  /// Optional DER-encoded X.509 certificate bytes required for PDF CMS signing.
  final Uint8List? certDer;
}

/// Platform-agnostic contract for hardware DSC certificate discovery & signing.
///
/// Windows CNG implementation is wired in Phase 3; Linux PKCS#11 and mobile
/// adapters are deferred behind this interface.
abstract interface class DscProvider {
  /// Whether this platform adapter supports hardware DSC operations.
  bool get isSupported;

  /// Enumerates valid, non-expired signing certificates available to the OS.
  Future<List<DscCertificate>> listCertificates();

  /// Signs a SHA-256 [digest] using the certificate matching [thumbprint].
  ///
  /// The private key must never leave the hardware token.
  Future<Uint8List> signDigest({
    required String thumbprint,
    required Uint8List digest,
  });
}
