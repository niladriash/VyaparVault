/// Encrypted Master DEK recovery payload uploaded to Google Drive `appDataFolder`.
///
/// Contains **zero** plaintext secrets — only the PBKDF2 salt, iteration count,
/// Google account subject hash binding, and AES-256-GCM wrapped Master DEK.
final class RecoveryEnvelopeResult {
  /// Creates a [RecoveryEnvelopeResult].
  const RecoveryEnvelopeResult({
    required this.recoveryKey,
    required this.encryptedEnvelopeJson,
  });

  /// Human-readable one-time recovery key (display once, never persist).
  final String recoveryKey;

  /// Ciphertext JSON safe to upload to Google Drive `appDataFolder`.
  final String encryptedEnvelopeJson;
}

/// Optional audit hook invoked for authentication events (never receives secrets).
typedef AuthAuditCallback = Future<void> Function(
  String eventType,
  String authMode,
  Map<String, Object?> meta,
);
