import 'dart:typed_data';

/// Client-side encrypted delta payload prepared for zero-knowledge cloud sync.
///
/// All contents must be encrypted with AES-256-GCM before crossing this
/// interface boundary so remote backends see only opaque ciphertext.
final class EncryptedSyncEnvelope {
  /// Creates an [EncryptedSyncEnvelope].
  const EncryptedSyncEnvelope({
    required this.id,
    required this.cursor,
    required this.ciphertext,
    required this.nonce,
    required this.mac,
  });

  /// Globally unique UUIDv7 identifier for the envelope.
  final String id;

  /// Monotonic sync cursor assigned by the remote backend.
  final int cursor;

  /// AES-256-GCM ciphertext bytes.
  final Uint8List ciphertext;

  /// AES-256-GCM nonce/IV bytes.
  final Uint8List nonce;

  /// AES-256-GCM authentication tag bytes.
  final Uint8List mac;
}

/// Pluggable contract for zero-knowledge E2EE cloud sync (Phase 8).
abstract interface class CloudSyncProvider {
  /// Uploads encrypted delta [envelopes] to the remote backend.
  Future<void> pushDelta(List<EncryptedSyncEnvelope> envelopes);

  /// Downloads encrypted delta envelopes strictly newer than [sinceCursor].
  Future<List<EncryptedSyncEnvelope>> pullDelta({required int sinceCursor});

  /// Uploads an encrypted binary blob (e.g., signed PDF) to [remoteKey].
  Future<void> uploadEncryptedBlob(String remoteKey, Uint8List ciphertext);

  /// Downloads an encrypted binary blob stored at [remoteKey].
  Future<Uint8List> downloadEncryptedBlob(String remoteKey);
}
