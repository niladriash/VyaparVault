import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/utils/uuid_v7.dart';
import '../db/app_database.dart';
import '../models/audit_and_sync_records.dart';

/// Repository for recording and tracking local mutations awaiting E2EE sync.
class SyncOutboxRepo {
  /// Creates a [SyncOutboxRepo] backed by [db].
  SyncOutboxRepo(this._db);

  final AppDatabase _db;

  /// Enqueues an `UPSERT` or `DELETE` delta inside the caller's active
  /// transaction.
  Future<String> enqueue({
    required String entityType,
    required String entityId,
    required SyncOp op,
    required Map<String, Object?> payload,
    int? createdUtc,
  }) async {
    final String id = UuidV7.generate();
    final int timestamp = createdUtc ?? _db.nowUtcMs();
    await _db.customInsert(
      'INSERT INTO sync_outbox (id, entity_type, entity_id, op, payload_json, created_utc, synced_at_utc) VALUES (?, ?, ?, ?, ?, ?, NULL)',
      variables: <Variable<Object>>[
        Variable.withString(id),
        Variable.withString(entityType),
        Variable.withString(entityId),
        Variable.withString(op.dbValue),
        Variable.withString(jsonEncode(payload)),
        Variable.withInt(timestamp),
      ],
    );
    return id;
  }

  /// Returns unsynced outbox entries ordered chronologically.
  Future<List<SyncOutboxEntry>> listPending({int limit = 500}) async {
    final List<QueryRow> rows = await _db.customSelect(
      'SELECT id, entity_type, entity_id, op, payload_json, created_utc, synced_at_utc '
      'FROM sync_outbox WHERE synced_at_utc IS NULL ORDER BY created_utc ASC, id ASC LIMIT ?',
      variables: <Variable<Object>>[Variable.withInt(limit)],
    ).get();
    return rows.map(_mapRow).toList(growable: false);
  }

  /// Marks [ids] as synced at [syncedAtUtc] (defaults to current UTC time).
  Future<void> markSynced(List<String> ids, {int? syncedAtUtc}) async {
    if (ids.isEmpty) {
      return;
    }
    final int ts = syncedAtUtc ?? _db.nowUtcMs();
    await _db.transaction(() async {
      for (final String id in ids) {
        await _db.customUpdate(
          'UPDATE sync_outbox SET synced_at_utc = ? WHERE id = ?',
          variables: <Variable<Object>>[
            Variable.withInt(ts),
            Variable.withString(id),
          ],
        );
      }
    });
  }

  static SyncOutboxEntry _mapRow(QueryRow row) => SyncOutboxEntry(
    id: row.read<String>('id'),
    entityType: row.read<String>('entity_type'),
    entityId: row.read<String>('entity_id'),
    op: SyncOp.fromDb(row.read<String>('op')),
    payloadJson: row.read<String>('payload_json'),
    createdUtc: row.read<int>('created_utc'),
    syncedAtUtc: row.readNullable<int>('synced_at_utc'),
  );
}
