import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../core/utils/validators.dart';
import '../../data/db/app_database.dart';
import '../../data/db/tables.dart';
import '../../data/repositories/audit_repo.dart';

/// Applies decrypted remote sync deltas into local SQLite while strictly
/// protecting `SIGNED` invoices and logging LWW conflicts.
final class SyncRemoteApplier {
  /// Creates a [SyncRemoteApplier].
  const SyncRemoteApplier({
    required this.db,
    required this.auditRepo,
    required this.blobDir,
  });

  final AppDatabase db;
  final AuditRepo auditRepo;
  final Directory blobDir;

  /// Merges a single decrypted remote [delta] envelope. Returns `true` if a
  /// conflict was detected and logged.
  Future<bool> applyDelta(Map<String, Object?> delta) async {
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
    final List<QueryRow> existing = await db.customSelect(
      'SELECT status, updated_at_utc FROM invoices WHERE id = ? LIMIT 1',
      variables: <Variable<Object>>[Variable.withString(entityId)],
    ).get();

    if (existing.isNotEmpty &&
        existing.first.read<String>('status') == 'SIGNED') {
      await auditRepo.append(
        eventType: 'SYNC_CONFLICT_SIGNED_PROTECTED',
        authMode: 'SYNC',
        entityType: DbTables.invoices,
        entityId: entityId,
        meta: const <String, Object?>{'resolution': 'KEPT_LOCAL_SIGNED'},
      );
      return true;
    }

    if (op == 'DELETE') {
      final int deletedAt = (payload['deleted_at_utc'] as int?) ?? db.nowUtcMs();
      await db.customUpdate(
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

    await db.customInsert(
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

    final Object? rawItems = payload['items'];
    if (rawItems is List<Object?>) {
      await db.customUpdate(
        'DELETE FROM invoice_items WHERE invoice_id = ?',
        variables: <Variable<Object>>[Variable.withString(entityId)],
      );
      for (final Object? entry in rawItems) {
        if (entry is! Map<String, Object?>) {
          continue;
        }
        await db.customInsert(
          'INSERT INTO invoice_items ('
          'id, updated_at_utc, sync_version, origin_device_id, deleted_at_utc, '
          'invoice_id, sl_no, product_id, order_no_date, description, hsn_code, '
          'qty_decimal, unit, rate_paise, amount_paise, gst_bps'
          ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          variables: <Variable<Object>>[
            Variable.withString(entry['id'] as String),
            Variable.withInt(
              (entry['updated_at_utc'] as int?) ?? remoteUpdated,
            ),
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
      await db.customInsert(
        'INSERT OR IGNORE INTO blob_manifest '
        '(id, invoice_id, file_sha256, local_path, remote_key, sync_status) '
        "VALUES (?, ?, ?, ?, ?, 'PENDING')",
        variables: <Variable<Object>>[
          Variable.withString('blob_$entityId'),
          Variable.withString(entityId),
          Variable.withString(signedSha),
          Variable.withString(
            p.join(
              blobDir.path,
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
    final List<QueryRow> existing = await db.customSelect(
      selectQuery,
      variables: <Variable<Object>>[Variable.withString(entityId)],
    ).get();

    final int remoteUpdated = (payload['updated_at_utc'] as int?) ?? 0;
    bool hadConflict = false;
    if (existing.isNotEmpty) {
      final int localUpdated = existing.first.read<int>('updated_at_utc');
      if (localUpdated != remoteUpdated) {
        hadConflict = true;
        final String winner = remoteUpdated >= localUpdated
            ? 'REMOTE'
            : 'LOCAL';
        await auditRepo.append(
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
      final int deletedAt = (payload['deleted_at_utc'] as int?) ?? db.nowUtcMs();
      await db.customUpdate(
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

  Future<void> _upsertCompany(String id, Map<String, Object?> data) => db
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
          Variable.withInt((data['updated_at_utc'] as int?) ?? 0),
          Variable.withInt((data['sync_version'] as int?) ?? 1),
          Variable.withString((data['origin_device_id'] as String?) ?? ''),
          Variable<int>(data['deleted_at_utc'] as int?),
          Variable.withString((data['name'] as String?) ?? ''),
          Variable.withString((data['address'] as String?) ?? ''),
          Variable.withString((data['state_name'] as String?) ?? ''),
          Variable.withString((data['state_code'] as String?) ?? ''),
          Variable.withString((data['gstin'] as String?) ?? ''),
          Variable.withString((data['pan'] as String?) ?? ''),
          Variable.withString((data['phone'] as String?) ?? ''),
          Variable.withString((data['email'] as String?) ?? ''),
          Variable.withString((data['bank_name'] as String?) ?? ''),
          Variable.withString((data['branch_name'] as String?) ?? ''),
          Variable.withString((data['account_no'] as String?) ?? ''),
          Variable.withString((data['ifsc'] as String?) ?? ''),
          Variable.withString((data['micr'] as String?) ?? ''),
          Variable.withString((data['signatory_title'] as String?) ?? ''),
          Variable.withString((data['declaration'] as String?) ?? ''),
          Variable.withString((data['default_enclosures'] as String?) ?? ''),
          Variable.withString((data['inv_prefix'] as String?) ?? ''),
          Variable.withString((data['device_series_tag'] as String?) ?? ''),
          Variable.withInt((data['next_seq'] as int?) ?? 1),
          Variable.withString((data['current_fy'] as String?) ?? ''),
          Variable.withString((data['smtp_host'] as String?) ?? ''),
          Variable.withInt((data['smtp_port'] as int?) ?? 587),
          Variable.withString((data['smtp_user'] as String?) ?? ''),
        ],
      );

  Future<void> _upsertParty(String id, Map<String, Object?> data) => db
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
          Variable.withInt((data['updated_at_utc'] as int?) ?? 0),
          Variable.withInt((data['sync_version'] as int?) ?? 1),
          Variable.withString((data['origin_device_id'] as String?) ?? ''),
          Variable<int>(data['deleted_at_utc'] as int?),
          Variable<String>(data['company_id'] as String?),
          Variable.withString((data['role'] as String?) ?? 'BOTH'),
          Variable.withString((data['name'] as String?) ?? ''),
          Variable.withString((data['address'] as String?) ?? ''),
          Variable.withString((data['state_name'] as String?) ?? ''),
          Variable.withString((data['state_code'] as String?) ?? ''),
          Variable.withString((data['gstin'] as String?) ?? ''),
          Variable.withString((data['default_pos'] as String?) ?? ''),
          Variable.withString((data['phone'] as String?) ?? ''),
          Variable.withString((data['email'] as String?) ?? ''),
          Variable<String>(data['default_receiver_id'] as String?),
        ],
      );

  Future<void> _upsertProduct(String id, Map<String, Object?> data) => db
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
          Variable.withInt((data['updated_at_utc'] as int?) ?? 0),
          Variable.withInt((data['sync_version'] as int?) ?? 1),
          Variable.withString((data['origin_device_id'] as String?) ?? ''),
          Variable<int>(data['deleted_at_utc'] as int?),
          Variable<String>(data['company_id'] as String?),
          Variable.withString((data['short_name'] as String?) ?? ''),
          Variable.withString((data['full_description'] as String?) ?? ''),
          Variable.withString((data['hsn_code'] as String?) ?? ''),
          Variable.withString((data['default_unit'] as String?) ?? 'NOS'),
          Variable.withInt((data['default_rate_paise'] as int?) ?? 0),
          Variable.withInt((data['default_gst_bps'] as int?) ?? 1800),
          Variable.withInt((data['default_fwd_paise'] as int?) ?? 0),
        ],
      );
}
