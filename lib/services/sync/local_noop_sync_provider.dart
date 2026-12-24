import 'dart:typed_data';

import 'cloud_sync_provider.dart';

/// Offline-only no-op [CloudSyncProvider] used until Phase 8 cloud sync.
final class LocalNoopSyncProvider implements CloudSyncProvider {
  /// Creates a [LocalNoopSyncProvider].
  const LocalNoopSyncProvider();

  @override
  Future<void> pushDelta(List<EncryptedSyncEnvelope> envelopes) async {}

  @override
  Future<List<EncryptedSyncEnvelope>> pullDelta({
    required int sinceCursor,
  }) async => const <EncryptedSyncEnvelope>[];

  @override
  Future<void> uploadEncryptedBlob(
    String remoteKey,
    Uint8List ciphertext,
  ) async {}

  @override
  Future<Uint8List> downloadEncryptedBlob(String remoteKey) =>
      Future<Uint8List>.error(
        UnsupportedError('Cloud sync is not configured in offline-only mode.'),
      );
}
