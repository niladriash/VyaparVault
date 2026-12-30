import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../core/security/crypto_service.dart';
import '../../core/utils/validators.dart';
import '../../data/db/app_database.dart';
import '../../data/db/tables.dart';
import '../../data/models/audit_and_sync_records.dart';
import '../../data/repositories/audit_repo.dart';
import '../../data/repositories/sync_outbox_repo.dart';
import '../pdf/pdf_signer_service.dart';
import 'cloud_sync_provider.dart';
import 'sync_crypto.dart';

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

  final int pushedDeltas;
  final int pulledDeltas;
  final int uploadedBlobs;
  final int hydratedBlobs;
  final int conflictsLogged;
  final int newCursor;
}

/// Zero-knowledge multi-device sync engine operating over `sync_outbox`,
/// `blob_manifest`, `audit_logs`, and a pluggable [CloudSyncProvider].
///
/// Conflict rules:
/// - `SIGNED` invoices are strictly append-only and never overwritten.
/// - Master records (`companies`, `parties`, `products`) resolve via
///   Last-Write-Wins (`updated_at_utc`) and log conflicts to `audit_logs`.
class SyncEngine {
  /// Creates a [SyncEngine].
  SyncEngine({
    required this._db,
    required this._outboxRepo,
    required this._auditRepo,
    required this._provider,
    required this._blobDir,
    SyncCrypto? syncCrypto,
  }) : _syncCrypto = syncCrypto ?? SyncCrypto();

  final AppDatabase _db;
  final SyncOutboxRepo _outboxRepo;
  final AuditRepo _auditRepo;
  final CloudSyncProvider _provider;
  final Directory _blobDir;
  final SyncCrypto _syncCrypto;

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
        final bool hadConflict = await _applyDelta(delta);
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

  Future<bool> _applyDelta(Map<String, Object?> delta) async {
    final String entityType = delta['entity_type'] as String;
    final String entityId = delta['entity_id'] as String;
    final String op = delta['op'] as String;
    final Map<String, Object?> payload =
        delta['payload'] as Map<String, Object?>;

    if (entityType == DbTables.invoices) {
      return _mergeInvoice(entityId, op, payload);
    }
    if (entityType == DbTables.companies ||
        entityType == DbTables.parties ||
        entityType == DbTables.products) {
      return _mergeMasterRecord(entityType, entityId, op, payload);
    }
    return false;
  }

  Future<bool> _mergeInvoice(
    String entityId,
    String op,
    Map<String, Object?> payload,
  ) async {
    final List<QueryRow> existing = await _db.customSelect(
      'SELECT status, updated_at_utc FROM invoices WHERE id = ? LIMIT 1',
      variables: <Variable<Object>>[Variable.withString(entityId)],
    ).get();

    if (existing.isNotEmpty && existing.first.read<String>('status') == 'SIGNED') {
      await _auditRepo.append(
        eventType: 'SYNC_CONFLICT_SIGNED_PROTECTED',
        authMode: 'SYNC',
        entityType: DbTables.invoices,
        entityId: entityId,
        meta: const <String, Object?>{'resolution': 'KEPT_LOCAL_SIGNED'},
      );
      return true;
    }

    if (op == 'DELETE') {
      final int deletedAt =
          (payload['deleted_at_utc'] as int?) ?? _db.nowUtcMs();
      await _db.customUpdate(
        "UPDATE invoices SET deleted_at_utc = ?, updated_at_utc = ? WHERE id = ? AND status = 'DRAFT'",
        variables: <Variable<Object>>[
          Variable.withInt(deletedAt),
          Variable.withInt(deletedAt),
          Variable.withString(entityId),
        ],
      );
      return false;
    }

    final int remoteUpdated = (payload['updated_at_utc'] as int?) ?? 0;
    final String remoteStatus = (payload['status'] as String?) ?? 'DRAFT';
    if (existing.isNotEmpty &&
        remoteStatus != 'SIGNED' &&
        remoteUpdated < existing.first.read<int>('updated_at_utc')) {
      return false;
    }

    await _db.customInsert(
      'INSERT INTO invoices ('
      'id, updated_at_utc, sync_version, origin_device_id, deleted_at_utc, '
      'company_id, inv_no, inv_date, challan_no, challan_date, vehicle_no, '
      'supply_dt, place_of_supply, receiver_id, receiver_snapshot_json, '
      'consignee_id, consignee_snapshot_json, seller_snapshot_json, '
      'gross_paise, fwd_mode, fwd_rate_paise, fwd_total_paise, frt_paise, '
      'taxable_paise, tax_type, gst_bps, cgst_paise, sgst_paise, igst_paise, '
      'net_paise, packing_note, enclosures, payment_terms, '
      'reference_no_date, dispatched_through, destination, delivery_terms, '
      'irn, ack_no, ack_date, signed_qr_code, '
      'status, signed_pdf_path, '
      'signed_pdf_sha256, signed_at_utc, signer_cn'
      ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(id) DO UPDATE SET '
      'updated_at_utc = excluded.updated_at_utc, '
      'sync_version = excluded.sync_version, '
      'deleted_at_utc = excluded.deleted_at_utc, '
      'status = excluded.status, '
      'signed_pdf_path = excluded.signed_pdf_path, '
      'signed_pdf_sha256 = excluded.signed_pdf_sha256, '
      'signed_at_utc = excluded.signed_at_utc, '
      'signer_cn = excluded.signer_cn, '
      'packing_note = excluded.packing_note, '
      'enclosures = excluded.enclosures, '
      'payment_terms = excluded.payment_terms, '
      'reference_no_date = excluded.reference_no_date, '
      'dispatched_through = excluded.dispatched_through, '
      'destination = excluded.destination, '
      'delivery_terms = excluded.delivery_terms, '
      'irn = excluded.irn, '
      'ack_no = excluded.ack_no, '
      'ack_date = excluded.ack_date, '
      'signed_qr_code = excluded.signed_qr_code',
      variables: <Variable<Object>>[
        Variable.withString(entityId),
        Variable.withInt(remoteUpdated),
        Variable.withInt((payload['sync_version'] as int?) ?? 1),
        Variable.withString((payload['origin_device_id'] as String?) ?? ''),
        Variable<int>(payload['deleted_at_utc'] as int?),
        Variable.withString(payload['company_id'] as String),
        Variable.withString(payload['inv_no'] as String),
        Variable.withString(payload['inv_date'] as String),
        Variable.withString((payload['challan_no'] as String?) ?? ''),
        Variable.withString((payload['challan_date'] as String?) ?? ''),
        Variable.withString((payload['vehicle_no'] as String?) ?? ''),
        Variable.withString((payload['supply_dt'] as String?) ?? ''),
        Variable.withString(payload['place_of_supply'] as String),
        Variable.withString(payload['receiver_id'] as String),
        Variable.withString(payload['receiver_snapshot_json'] as String),
        Variable.withString(payload['consignee_id'] as String),
        Variable.withString(payload['consignee_snapshot_json'] as String),
        Variable.withString(payload['seller_snapshot_json'] as String),
        Variable.withInt((payload['gross_paise'] as int?) ?? 0),
        Variable.withString((payload['fwd_mode'] as String?) ?? 'FLAT'),
        Variable.withInt((payload['fwd_rate_paise'] as int?) ?? 0),
        Variable.withInt((payload['fwd_total_paise'] as int?) ?? 0),
        Variable.withInt((payload['frt_paise'] as int?) ?? 0),
        Variable.withInt((payload['taxable_paise'] as int?) ?? 0),
        Variable.withString((payload['tax_type'] as String?) ?? 'IGST'),
        Variable.withInt((payload['gst_bps'] as int?) ?? 0),
        Variable.withInt((payload['cgst_paise'] as int?) ?? 0),
        Variable.withInt((payload['sgst_paise'] as int?) ?? 0),
        Variable.withInt((payload['igst_paise'] as int?) ?? 0),
        Variable.withInt((payload['net_paise'] as int?) ?? 0),
        Variable.withString((payload['packing_note'] as String?) ?? ''),
        Variable.withString((payload['enclosures'] as String?) ?? ''),
        Variable.withString((payload['payment_terms'] as String?) ?? ''),
        Variable.withString((payload['reference_no_date'] as String?) ?? ''),
        Variable.withString((payload['dispatched_through'] as String?) ?? ''),
        Variable.withString((payload['destination'] as String?) ?? ''),
        Variable.withString((payload['delivery_terms'] as String?) ?? ''),
        Variable.withString((payload['irn'] as String?) ?? ''),
        Variable.withString((payload['ack_no'] as String?) ?? ''),
        Variable.withString((payload['ack_date'] as String?) ?? ''),
        Variable.withString((payload['signed_qr_code'] as String?) ?? ''),
        Variable.withString(remoteStatus),
        Variable<String>(payload['signed_pdf_path'] as String?),
        Variable<String>(payload['signed_pdf_sha256'] as String?),
        Variable<int>(payload['signed_at_utc'] as int?),
        Variable<String>(payload['signer_cn'] as String?),
      ],
    );

    // Sync invoice line items (including optional per-line gst_bps) so remote
    // devices receive complete invoices instead of header-only rows.
    final Object? rawItems = payload['items'];
    if (rawItems is List<Object?>) {
      await _db.customUpdate(
        'DELETE FROM invoice_items WHERE invoice_id = ?',
        variables: <Variable<Object>>[Variable.withString(entityId)],
      );
      for (final Object? entry in rawItems) {
        if (entry is! Map<String, Object?>) {
          continue;
        }
        await _db.customInsert(
          'INSERT INTO invoice_items ('
          'id, updated_at_utc, sync_version, origin_device_id, deleted_at_utc, '
          'invoice_id, sl_no, product_id, order_no_date, description, hsn_code, '
          'qty_decimal, unit, rate_paise, amount_paise, gst_bps'
          ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          variables: <Variable<Object>>[
            Variable.withString(entry['id'] as String),
            Variable.withInt((entry['updated_at_utc'] as int?) ?? remoteUpdated),
            Variable.withInt((entry['sync_version'] as int?) ?? 1),
            Variable.withString((entry['origin_device_id'] as String?) ?? ''),
            Variable<int>(entry['deleted_at_utc'] as int?),
            Variable.withString(entityId),
            Variable.withInt((entry['sl_no'] as int?) ?? 1),
            Variable<String>(entry['product_id'] as String?),
            Variable.withString((entry['order_no_date'] as String?) ?? ''),
            Variable.withString((entry['description'] as String?) ?? ''),
            Variable.withString((entry['hsn_code'] as String?) ?? ''),
            Variable.withString((entry['qty_decimal'] as String?) ?? '0'),
            Variable.withString((entry['unit'] as String?) ?? 'NOS'),
            Variable.withInt((entry['rate_paise'] as int?) ?? 0),
            Variable.withInt((entry['amount_paise'] as int?) ?? 0),
            Variable<int>(entry['gst_bps'] as int?),
          ],
        );
      }
    }

    final String? signedSha = payload['signed_pdf_sha256'] as String?;
    if (remoteStatus == 'SIGNED' &&
        signedSha != null &&
        signedSha.isNotEmpty) {
      await _db.customInsert(
        'INSERT OR IGNORE INTO blob_manifest '
        '(id, invoice_id, file_sha256, local_path, remote_key, sync_status) '
        "VALUES (?, ?, ?, ?, ?, 'PENDING')",
        variables: <Variable<Object>>[
          Variable.withString('blob_$entityId'),
          Variable.withString(entityId),
          Variable.withString(signedSha),
          Variable.withString(
            p.join(
              _blobDir.path,
              '${Validators.sanitizeInvoiceFilename(payload['inv_no'] as String)}_signed.pdf',
            ),
          ),
          Variable.withString('pdf_$signedSha.enc'),
        ],
      );
    }

    return false;
  }

  Future<bool> _mergeMasterRecord(
    String table,
    String entityId,
    String op,
    Map<String, Object?> payload,
  ) async {
    final String selectQuery = switch (table) {
      DbTables.companies =>
        'SELECT updated_at_utc FROM companies WHERE id = ? LIMIT 1',
      DbTables.parties =>
        'SELECT updated_at_utc FROM parties WHERE id = ? LIMIT 1',
      DbTables.products =>
        'SELECT updated_at_utc FROM products WHERE id = ? LIMIT 1',
      _ => throw ArgumentError.value(table, 'table'),
    };
    final List<QueryRow> existing = await _db.customSelect(
      selectQuery,
      variables: <Variable<Object>>[Variable.withString(entityId)],
    ).get();

    final int remoteUpdated = (payload['updated_at_utc'] as int?) ?? 0;
    bool hadConflict = false;
    if (existing.isNotEmpty) {
      final int localUpdated = existing.first.read<int>('updated_at_utc');
      if (localUpdated != remoteUpdated) {
        hadConflict = true;
        final String winner = remoteUpdated >= localUpdated ? 'REMOTE' : 'LOCAL';
        await _auditRepo.append(
          eventType: 'SYNC_CONFLICT_LWW',
          authMode: 'SYNC',
          entityType: table,
          entityId: entityId,
          meta: <String, Object?>{
            'winner': winner,
            'local_ts': localUpdated,
            'remote_ts': remoteUpdated,
          },
        );
        if (winner == 'LOCAL') {
          return true;
        }
      }
    }

    if (op == 'DELETE') {
      final String delSql = switch (table) {
        DbTables.companies =>
          'UPDATE companies SET deleted_at_utc = ?, updated_at_utc = ? WHERE id = ?',
        DbTables.parties =>
          'UPDATE parties SET deleted_at_utc = ?, updated_at_utc = ? WHERE id = ?',
        DbTables.products =>
          'UPDATE products SET deleted_at_utc = ?, updated_at_utc = ? WHERE id = ?',
        _ => throw ArgumentError.value(table, 'table'),
      };
      final int deletedAt =
          (payload['deleted_at_utc'] as int?) ?? _db.nowUtcMs();
      await _db.customUpdate(
        delSql,
        variables: <Variable<Object>>[
          Variable.withInt(deletedAt),
          Variable.withInt(deletedAt),
          Variable.withString(entityId),
        ],
      );
      return hadConflict;
    }

    switch (table) {
      case DbTables.companies:
        await _upsertCompany(entityId, payload);
      case DbTables.parties:
        await _upsertParty(entityId, payload);
      case DbTables.products:
        await _upsertProduct(entityId, payload);
    }
    return hadConflict;
  }

  Future<void> _upsertCompany(String id, Map<String, Object?> p) => _db
      .customInsert(
        'INSERT INTO companies ('
        'id, updated_at_utc, sync_version, origin_device_id, deleted_at_utc, '
        'name, address, state_name, state_code, gstin, pan, phone, email, '
        'bank_name, branch_name, account_no, ifsc, micr, signatory_title, '
        'declaration, default_enclosures, inv_prefix, device_series_tag, '
        'next_seq, current_fy, smtp_host, smtp_port, smtp_user'
        ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(id) DO UPDATE SET '
        'updated_at_utc = excluded.updated_at_utc, sync_version = excluded.sync_version, '
        'deleted_at_utc = excluded.deleted_at_utc, name = excluded.name, '
        'address = excluded.address, gstin = excluded.gstin',
        variables: <Variable<Object>>[
          Variable.withString(id),
          Variable.withInt((p['updated_at_utc'] as int?) ?? 0),
          Variable.withInt((p['sync_version'] as int?) ?? 1),
          Variable.withString((p['origin_device_id'] as String?) ?? ''),
          Variable<int>(p['deleted_at_utc'] as int?),
          Variable.withString((p['name'] as String?) ?? ''),
          Variable.withString((p['address'] as String?) ?? ''),
          Variable.withString((p['state_name'] as String?) ?? ''),
          Variable.withString((p['state_code'] as String?) ?? ''),
          Variable.withString((p['gstin'] as String?) ?? ''),
          Variable.withString((p['pan'] as String?) ?? ''),
          Variable.withString((p['phone'] as String?) ?? ''),
          Variable.withString((p['email'] as String?) ?? ''),
          Variable.withString((p['bank_name'] as String?) ?? ''),
          Variable.withString((p['branch_name'] as String?) ?? ''),
          Variable.withString((p['account_no'] as String?) ?? ''),
          Variable.withString((p['ifsc'] as String?) ?? ''),
          Variable.withString((p['micr'] as String?) ?? ''),
          Variable.withString((p['signatory_title'] as String?) ?? ''),
          Variable.withString((p['declaration'] as String?) ?? ''),
          Variable.withString((p['default_enclosures'] as String?) ?? ''),
          Variable.withString((p['inv_prefix'] as String?) ?? ''),
          Variable.withString((p['device_series_tag'] as String?) ?? ''),
          Variable.withInt((p['next_seq'] as int?) ?? 1),
          Variable.withString((p['current_fy'] as String?) ?? ''),
          Variable.withString((p['smtp_host'] as String?) ?? ''),
          Variable.withInt((p['smtp_port'] as int?) ?? 587),
          Variable.withString((p['smtp_user'] as String?) ?? ''),
        ],
      );

  Future<void> _upsertParty(String id, Map<String, Object?> p) => _db
      .customInsert(
        'INSERT INTO parties ('
        'id, updated_at_utc, sync_version, origin_device_id, deleted_at_utc, '
        'company_id, role, name, address, state_name, state_code, gstin, '
        'default_pos, phone, email, default_receiver_id'
        ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(id) DO UPDATE SET '
        'updated_at_utc = excluded.updated_at_utc, sync_version = excluded.sync_version, '
        'deleted_at_utc = excluded.deleted_at_utc, name = excluded.name, '
        'address = excluded.address, gstin = excluded.gstin',
        variables: <Variable<Object>>[
          Variable.withString(id),
          Variable.withInt((p['updated_at_utc'] as int?) ?? 0),
          Variable.withInt((p['sync_version'] as int?) ?? 1),
          Variable.withString((p['origin_device_id'] as String?) ?? ''),
          Variable<int>(p['deleted_at_utc'] as int?),
          Variable<String>(p['company_id'] as String?),
          Variable.withString((p['role'] as String?) ?? 'BOTH'),
          Variable.withString((p['name'] as String?) ?? ''),
          Variable.withString((p['address'] as String?) ?? ''),
          Variable.withString((p['state_name'] as String?) ?? ''),
          Variable.withString((p['state_code'] as String?) ?? ''),
          Variable.withString((p['gstin'] as String?) ?? ''),
          Variable.withString((p['default_pos'] as String?) ?? ''),
          Variable.withString((p['phone'] as String?) ?? ''),
          Variable.withString((p['email'] as String?) ?? ''),
          Variable<String>(p['default_receiver_id'] as String?),
        ],
      );

  Future<void> _upsertProduct(String id, Map<String, Object?> p) => _db
      .customInsert(
        'INSERT INTO products ('
        'id, updated_at_utc, sync_version, origin_device_id, deleted_at_utc, '
        'company_id, short_name, full_description, hsn_code, default_unit, '
        'default_rate_paise, default_gst_bps, default_fwd_paise'
        ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(id) DO UPDATE SET '
        'updated_at_utc = excluded.updated_at_utc, sync_version = excluded.sync_version, '
        'deleted_at_utc = excluded.deleted_at_utc, short_name = excluded.short_name, '
        'default_rate_paise = excluded.default_rate_paise',
        variables: <Variable<Object>>[
          Variable.withString(id),
          Variable.withInt((p['updated_at_utc'] as int?) ?? 0),
          Variable.withInt((p['sync_version'] as int?) ?? 1),
          Variable.withString((p['origin_device_id'] as String?) ?? ''),
          Variable<int>(p['deleted_at_utc'] as int?),
          Variable<String>(p['company_id'] as String?),
          Variable.withString((p['short_name'] as String?) ?? ''),
          Variable.withString((p['full_description'] as String?) ?? ''),
          Variable.withString((p['hsn_code'] as String?) ?? ''),
          Variable.withString((p['default_unit'] as String?) ?? 'NOS'),
          Variable.withInt((p['default_rate_paise'] as int?) ?? 0),
          Variable.withInt((p['default_gst_bps'] as int?) ?? 1800),
          Variable.withInt((p['default_fwd_paise'] as int?) ?? 0),
        ],
      );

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
