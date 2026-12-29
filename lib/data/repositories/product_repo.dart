import 'package:drift/drift.dart';

import '../../core/utils/uuid_v7.dart';
import '../db/app_database.dart';
import '../db/tables.dart';
import '../models/audit_and_sync_records.dart';
import '../models/product_record.dart';
import 'sync_outbox_repo.dart';

/// Repository for product catalog master records.
class ProductRepo {
  /// Creates a [ProductRepo] backed by [db] and [outbox].
  ProductRepo(this._db, this._outbox);

  final AppDatabase _db;
  final SyncOutboxRepo _outbox;

  /// Creates a product and enqueues a `sync_outbox` `UPSERT`.
  Future<ProductRecord> create({
    String? id,
    String? companyId,
    required String shortName,
    String specs = '',
    required String fullDescription,
    required String hsnCode,
    required String defaultUnit,
    required int defaultRatePaise,
    required int defaultGstBps,
    int defaultFwdPaise = 0,
  }) async {
    return _db.transaction(() async {
      final String deviceId = await _db.getDeviceId();
      final int now = _db.nowUtcMs();
      final ProductRecord record = ProductRecord(
        id: id ?? UuidV7.generate(),
        updatedAtUtc: now,
        syncVersion: 1,
        originDeviceId: deviceId,
        companyId: companyId,
        shortName: shortName,
        specs: specs.trim(),
        fullDescription: fullDescription,
        hsnCode: hsnCode,
        defaultUnit: defaultUnit,
        defaultRatePaise: defaultRatePaise,
        defaultGstBps: defaultGstBps,
        defaultFwdPaise: defaultFwdPaise,
      );

      await _db.customInsert(
        'INSERT INTO products ('
        'id, updated_at_utc, sync_version, origin_device_id, deleted_at_utc, '
        'company_id, short_name, specs, full_description, hsn_code, default_unit, '
        'default_rate_paise, default_gst_bps, default_fwd_paise'
        ') VALUES (?, ?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        variables: <Variable<Object>>[
          Variable.withString(record.id),
          Variable.withInt(record.updatedAtUtc),
          Variable.withInt(record.syncVersion),
          Variable.withString(record.originDeviceId),
          Variable<String>(record.companyId),
          Variable.withString(record.shortName),
          Variable.withString(record.specs),
          Variable.withString(record.fullDescription),
          Variable.withString(record.hsnCode),
          Variable.withString(record.defaultUnit),
          Variable.withInt(record.defaultRatePaise),
          Variable.withInt(record.defaultGstBps),
          Variable.withInt(record.defaultFwdPaise),
        ],
      );

      await _outbox.enqueue(
        entityType: DbTables.products,
        entityId: record.id,
        op: SyncOp.upsert,
        payload: record.toJson(),
        createdUtc: now,
      );
      return record;
    });
  }

  /// Updates a product and enqueues a `sync_outbox` `UPSERT`.
  Future<ProductRecord> update(ProductRecord product) async {
    return _db.transaction(() async {
      final int now = _db.nowUtcMs();
      final ProductRecord updated = ProductRecord(
        id: product.id,
        updatedAtUtc: now,
        syncVersion: product.syncVersion + 1,
        originDeviceId: product.originDeviceId,
        deletedAtUtc: product.deletedAtUtc,
        companyId: product.companyId,
        shortName: product.shortName,
        specs: product.specs.trim(),
        fullDescription: product.fullDescription,
        hsnCode: product.hsnCode,
        defaultUnit: product.defaultUnit,
        defaultRatePaise: product.defaultRatePaise,
        defaultGstBps: product.defaultGstBps,
        defaultFwdPaise: product.defaultFwdPaise,
      );

      await _db.customUpdate(
        'UPDATE products SET '
        'updated_at_utc = ?, sync_version = ?, company_id = ?, short_name = ?, '
        'specs = ?, full_description = ?, hsn_code = ?, default_unit = ?, '
        'default_rate_paise = ?, default_gst_bps = ?, default_fwd_paise = ? '
        'WHERE id = ? AND deleted_at_utc IS NULL',
        variables: <Variable<Object>>[
          Variable.withInt(updated.updatedAtUtc),
          Variable.withInt(updated.syncVersion),
          Variable<String>(updated.companyId),
          Variable.withString(updated.shortName),
          Variable.withString(updated.specs),
          Variable.withString(updated.fullDescription),
          Variable.withString(updated.hsnCode),
          Variable.withString(updated.defaultUnit),
          Variable.withInt(updated.defaultRatePaise),
          Variable.withInt(updated.defaultGstBps),
          Variable.withInt(updated.defaultFwdPaise),
          Variable.withString(updated.id),
        ],
      );

      await _outbox.enqueue(
        entityType: DbTables.products,
        entityId: updated.id,
        op: SyncOp.upsert,
        payload: updated.toJson(),
        createdUtc: now,
      );
      return updated;
    });
  }

  /// Soft-deletes a product and enqueues a `sync_outbox` `DELETE`.
  Future<void> softDelete(String id) async {
    await _db.transaction(() async {
      final int now = _db.nowUtcMs();
      await _db.customUpdate(
        'UPDATE products SET deleted_at_utc = ?, updated_at_utc = ?, sync_version = sync_version + 1 '
        'WHERE id = ? AND deleted_at_utc IS NULL',
        variables: <Variable<Object>>[
          Variable.withInt(now),
          Variable.withInt(now),
          Variable.withString(id),
        ],
      );
      await _outbox.enqueue(
        entityType: DbTables.products,
        entityId: id,
        op: SyncOp.delete,
        payload: <String, Object?>{'id': id, 'deleted_at_utc': now},
        createdUtc: now,
      );
    });
  }

  /// Fetches a product by [id].
  Future<ProductRecord?> getById(
    String id, {
    bool includeDeleted = false,
  }) async {
    final String query = includeDeleted
        ? 'SELECT * FROM products WHERE id = ? LIMIT 1'
        : 'SELECT * FROM products WHERE id = ? AND deleted_at_utc IS NULL LIMIT 1';
    final List<QueryRow> rows = await _db.customSelect(
      query,
      variables: <Variable<Object>>[Variable.withString(id)],
    ).get();
    return rows.isEmpty ? null : _mapRow(rows.first);
  }

  /// Lists products visible to [companyId] (including shared `NULL` entries).
  Future<List<ProductRecord>> listForCompany({
    required String companyId,
    String search = '',
  }) async {
    final String term = '%${search.trim().toLowerCase()}%';
    final List<QueryRow> rows = await _db.customSelect(
      'SELECT * FROM products '
      'WHERE deleted_at_utc IS NULL '
      'AND (company_id IS NULL OR company_id = ?) '
      "AND (? = '%%' OR lower(short_name) LIKE ? OR lower(specs) LIKE ? OR lower(hsn_code) LIKE ? OR lower(full_description) LIKE ?) "
      'ORDER BY short_name ASC, specs ASC',
      variables: <Variable<Object>>[
        Variable.withString(companyId),
        Variable.withString(term),
        Variable.withString(term),
        Variable.withString(term),
        Variable.withString(term),
        Variable.withString(term),
      ],
    ).get();
    return rows.map(_mapRow).toList(growable: false);
  }

  static ProductRecord _mapRow(QueryRow row) => ProductRecord(
    id: row.read<String>('id'),
    updatedAtUtc: row.read<int>('updated_at_utc'),
    syncVersion: row.read<int>('sync_version'),
    originDeviceId: row.read<String>('origin_device_id'),
    deletedAtUtc: row.readNullable<int>('deleted_at_utc'),
    companyId: row.readNullable<String>('company_id'),
    shortName: row.read<String>('short_name'),
    specs: row.read<String>('specs'),
    fullDescription: row.read<String>('full_description'),
    hsnCode: row.read<String>('hsn_code'),
    defaultUnit: row.read<String>('default_unit'),
    defaultRatePaise: row.read<int>('default_rate_paise'),
    defaultGstBps: row.read<int>('default_gst_bps'),
    defaultFwdPaise: row.read<int>('default_fwd_paise'),
  );
}
