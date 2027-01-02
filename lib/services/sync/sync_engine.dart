import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';

import '../../core/security/crypto_service.dart';
import '../../data/db/app_database.dart';
import '../../data/models/audit_and_sync_records.dart';
import '../../data/repositories/audit_repo.dart';
import '../../data/repositories/sync_outbox_repo.dart';
import '../pdf/pdf_signer_service.dart';
import 'cloud_sync_provider.dart';
import 'sync_crypto.dart';
import 'sync_remote_applier.dart';

/// Summary of a completed [SyncEngine.syncNow] cycle.
final class SyncSummary {
  /// Creates a [SyncSummary].
  const SyncSummary({
    required this.pushedDeltas,
    required this.pulledDeltas,
    required this.uploadedBlobs,
    required this.hydratedBlobs,
    required this.conflictsLogged,
    required this.newCursor,
  });

  /// Number of local delta entries uploaded during this cycle.
  final int pushedDeltas;

  /// Number of remote delta entries decrypted and merged locally.
  final int pulledDeltas;

  /// Number of signed PDF blobs encrypted and uploaded.
  final int uploadedBlobs;

  /// Number of missing signed PDF blobs downloaded and SHA-256 verified.
  final int hydratedBlobs;

  /// Number of merge conflicts recorded in the audit trail.
  final int conflictsLogged;

  /// Highest remote sync cursor processed during this cycle.
  final int newCursor;
}

/// Zero-knowledge multi-device sync engine operating over `sync_outbox`,
/// `blob_manifest`, `audit_logs`, and a pluggable [CloudSyncProvider].
///
/// Delegates remote delta merging & conflict resolution to [SyncRemoteApplier].
class SyncEngine {
  /// Creates a [SyncEngine].
  SyncEngine({
    required this._db,
    required this._outboxRepo,
    required AuditRepo auditRepo,
    required this._provider,
    required this._blobDir,
    SyncCrypto? syncCrypto,
  }) : _syncCrypto = syncCrypto ?? SyncCrypto(),
       _applier = SyncRemoteApplier(
         db: _db,
         auditRepo: auditRepo,
         blobDir: _blobDir,
       );

  final AppDatabase _db;
  final SyncOutboxRepo _outboxRepo;
  final CloudSyncProvider _provider;
  final Directory _blobDir;
  final SyncCrypto _syncCrypto;
  final SyncRemoteApplier _applier;

  /// Runs a full push → blob upload → pull/merge → blob hydrate cycle using
  /// [masterDek] to derive the HKDF-SHA256 Sync Key.
  Future<SyncSummary> syncNow({required Uint8List masterDek}) async {
    final Uint8List syncKey = await _syncCrypto.deriveSyncKey(masterDek);
    try {
      final String localDeviceId = await _db.getDeviceId();
      final int uploadedBlobs = await _uploadPendingBlobs(syncKey);
      final int pushedDeltas = await _pushPendingDeltas(syncKey);

      final int sinceCursor = await _readCursor();
      final List<EncryptedSyncEnvelope> incoming = await _provider.pullDelta(
        sinceCursor: sinceCursor,
      );

      int applied = 0;
      int conflicts = 0;
      int maxCursor = sinceCursor;

      for (final EncryptedSyncEnvelope env in incoming) {
        if (env.cursor > maxCursor) {
          maxCursor = env.cursor;
        }
        final Map<String, Object?> delta = await _syncCrypto.decryptDelta(
          envelope: env,
          syncKey: syncKey,
        );
        if (delta['origin_device_id'] == localDeviceId) {
          continue;
        }
        final bool hadConflict = await _applier.applyDelta(delta);
        if (hadConflict) {
          conflicts++;
        }
        applied++;
      }

      if (maxCursor > sinceCursor) {
        await _writeCursor(maxCursor);
      }

      final int hydratedBlobs = await _hydrateMissingBlobs(syncKey);

      return SyncSummary(
        pushedDeltas: pushedDeltas,
        pulledDeltas: applied,
        uploadedBlobs: uploadedBlobs,
        hydratedBlobs: hydratedBlobs,
        conflictsLogged: conflicts,
        newCursor: maxCursor,
      );
    } finally {
      CryptoService.zeroBytes(syncKey);
    }
  }

  Future<int> _uploadPendingBlobs(Uint8List syncKey) async {
    final List<QueryRow> rows = await _db.customSelect(
      'SELECT id, invoice_id, file_sha256, local_path, remote_key, sync_status '
      "FROM blob_manifest WHERE sync_status != 'SYNCED'",
    ).get();
    int count = 0;
    for (final QueryRow row in rows) {
      final String localPath = row.read<String>('local_path');
      final File file = File(localPath);
      if (!file.existsSync()) {
        continue;
      }
      final String id = row.read<String>('id');
      final String sha = row.read<String>('file_sha256');
      final String remoteKey = 'pdf_$sha.enc';
      final Uint8List plain = await file.readAsBytes();
      final Uint8List cipher = await _syncCrypto.encryptBlob(
        plaintext: plain,
        syncKey: syncKey,
      );
      await _provider.uploadEncryptedBlob(remoteKey, cipher);
      await _db.customUpdate(
        "UPDATE blob_manifest SET remote_key = ?, sync_status = 'SYNCED' WHERE id = ?",
        variables: <Variable<Object>>[
          Variable.withString(remoteKey),
          Variable.withString(id),
        ],
      );
      count++;
    }
    return count;
  }

  Future<int> _pushPendingDeltas(Uint8List syncKey) async {
    final List<SyncOutboxEntry> pending = await _outboxRepo.listPending();
    if (pending.isEmpty) {
      return 0;
    }
    final String deviceId = await _db.getDeviceId();
    final List<EncryptedSyncEnvelope> envelopes = <EncryptedSyncEnvelope>[];
    final List<String> ids = <String>[];

    for (final SyncOutboxEntry entry in pending) {
      final Map<String, Object?> payload =
          jsonDecode(entry.payloadJson) as Map<String, Object?>;
      final Map<String, Object?> envelopeBody = <String, Object?>{
        'entity_type': entry.entityType,
        'entity_id': entry.entityId,
        'op': entry.op.dbValue,
        'origin_device_id': deviceId,
        'payload': payload,
      };
      envelopes.add(
        await _syncCrypto.encryptDelta(
          envelopeId: entry.id,
          payload: envelopeBody,
          syncKey: syncKey,
        ),
      );
      ids.add(entry.id);
    }

    await _provider.pushDelta(envelopes);
    await _outboxRepo.markSynced(ids);
    return envelopes.length;
  }

  Future<int> _hydrateMissingBlobs(Uint8List syncKey) async {
    final List<QueryRow> rows = await _db.customSelect(
      'SELECT id, file_sha256, local_path, remote_key, sync_status '
      "FROM blob_manifest WHERE remote_key IS NOT NULL AND sync_status = 'PENDING'",
    ).get();
    int count = 0;
    await _blobDir.create(recursive: true);

    for (final QueryRow row in rows) {
      final String id = row.read<String>('id');
      final String expectedSha = row.read<String>('file_sha256');
      final String localPath = row.read<String>('local_path');
      final String remoteKey = row.read<String>('remote_key');

      final Uint8List cipher = await _provider.downloadEncryptedBlob(remoteKey);
      final Uint8List plain = await _syncCrypto.decryptBlob(
        packedCiphertext: cipher,
        syncKey: syncKey,
      );
      final String actualSha = await PdfSignerService.sha256Hex(plain);
      if (!CryptoService.constantTimeEquals(actualSha, expectedSha)) {
        throw StateError('Hydrated signed PDF SHA-256 mismatch for blob $id.');
      }
      final File target = File(localPath);
      await target.parent.create(recursive: true);
      await target.writeAsBytes(plain, flush: true);
      await _db.customUpdate(
        "UPDATE blob_manifest SET sync_status = 'SYNCED' WHERE id = ?",
        variables: <Variable<Object>>[Variable.withString(id)],
      );
      count++;
    }
    return count;
  }

  Future<int> _readCursor() async {
    final QueryRow row = await _db.customSelect(
      'SELECT last_sync_cursor FROM device_meta LIMIT 1',
    ).getSingle();
    return row.read<int>('last_sync_cursor');
  }

  Future<void> _writeCursor(int cursor) async {
    await _db.customUpdate(
      'UPDATE device_meta SET last_sync_cursor = ?',
      variables: <Variable<Object>>[Variable.withInt(cursor)],
    );
  }
}
