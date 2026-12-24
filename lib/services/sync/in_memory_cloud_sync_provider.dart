import 'dart:typed_data';

import 'cloud_sync_provider.dart';

/// In-memory remote backend simulator for zero-knowledge multi-device sync tests.
///
/// Stores strictly opaque [EncryptedSyncEnvelope]s and ciphertext blobs.
final class InMemoryCloudSyncProvider implements CloudSyncProvider {
  final List<EncryptedSyncEnvelope> _envelopes = <EncryptedSyncEnvelope>[];
  final Map<String, Uint8List> _blobs = <String, Uint8List>{};
  int _nextCursor = 1;

  /// Read-only view of stored envelopes for ciphertext-opacity assertions.
  List<EncryptedSyncEnvelope> get storedEnvelopes =>
      List<EncryptedSyncEnvelope>.unmodifiable(_envelopes);

  /// Read-only view of stored encrypted blobs for opacity assertions.
  Map<String, Uint8List> get storedBlobs =>
      Map<String, Uint8List>.unmodifiable(_blobs);

  @override
  Future<void> pushDelta(List<EncryptedSyncEnvelope> envelopes) async {
    for (final EncryptedSyncEnvelope env in envelopes) {
      _envelopes.add(
        EncryptedSyncEnvelope(
          id: env.id,
          cursor: _nextCursor++,
          ciphertext: Uint8List.fromList(env.ciphertext),
          nonce: Uint8List.fromList(env.nonce),
          mac: Uint8List.fromList(env.mac),
        ),
      );
    }
  }

  @override
  Future<List<EncryptedSyncEnvelope>> pullDelta({
    required int sinceCursor,
  }) async => _envelopes
      .where((EncryptedSyncEnvelope e) => e.cursor > sinceCursor)
      .toList(growable: false);

  @override
  Future<void> uploadEncryptedBlob(
    String remoteKey,
    Uint8List ciphertext,
  ) async {
    _blobs[remoteKey] = Uint8List.fromList(ciphertext);
  }

  @override
  Future<Uint8List> downloadEncryptedBlob(String remoteKey) async {
    final Uint8List? blob = _blobs[remoteKey];
    if (blob == null) {
      throw StateError('Remote encrypted blob not found: $remoteKey');
    }
    return Uint8List.fromList(blob);
  }
}
