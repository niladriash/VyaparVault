import 'package:drift/drift.dart';

import '../../core/utils/uuid_v7.dart';
import '../db/app_database.dart';
import '../db/tables.dart';
import '../models/audit_and_sync_records.dart';
import '../models/party_record.dart';
import 'sync_outbox_repo.dart';

/// Repository for Receiver / Consignee party master records.
class PartyRepo {
  /// Creates a [PartyRepo] backed by [db] and [outbox].
  PartyRepo(this._db, this._outbox);

  final AppDatabase _db;
  final SyncOutboxRepo _outbox;

  /// Creates a party and records a `sync_outbox` `UPSERT` in one transaction.
  Future<PartyRecord> create({
    String? id,
    String? companyId,
    required PartyRole role,
    required String name,
    required String address,
    required String stateName,
    required String stateCode,
    required String gstin,
    required String defaultPos,
    String phone = '',
    String email = '',
    String? defaultReceiverId,
    String railwayDivision = '',
  }) async {
    return _db.transaction(() async {
      final String deviceId = await _db.getDeviceId();
      final int now = _db.nowUtcMs();
      final PartyRecord record = PartyRecord(
        id: id ?? UuidV7.generate(),
        updatedAtUtc: now,
        syncVersion: 1,
        originDeviceId: deviceId,
        companyId: companyId,
        role: role,
        name: name,
        address: address,
        stateName: stateName,
        stateCode: stateCode,
        gstin: gstin,
        defaultPos: defaultPos,
        phone: phone,
        email: email,
        defaultReceiverId: defaultReceiverId,
        railwayDivision: railwayDivision.trim().toUpperCase(),
      );

      await _db.customInsert(
        'INSERT INTO parties ('
        'id, updated_at_utc, sync_version, origin_device_id, deleted_at_utc, '
        'company_id, role, name, address, state_name, state_code, gstin, '
        'default_pos, phone, email, default_receiver_id, railway_division'
        ') VALUES (?, ?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        variables: <Variable<Object>>[
          Variable.withString(record.id),
          Variable.withInt(record.updatedAtUtc),
          Variable.withInt(record.syncVersion),
          Variable.withString(record.originDeviceId),
          Variable<String>(record.companyId),
          Variable.withString(record.role.dbValue),
          Variable.withString(record.name),
          Variable.withString(record.address),
          Variable.withString(record.stateName),
          Variable.withString(record.stateCode),
          Variable.withString(record.gstin),
          Variable.withString(record.defaultPos),
          Variable.withString(record.phone),
          Variable.withString(record.email),
          Variable<String>(record.defaultReceiverId),
          Variable.withString(record.railwayDivision),
        ],
      );

      await _outbox.enqueue(
        entityType: DbTables.parties,
        entityId: record.id,
        op: SyncOp.upsert,
        payload: record.toJson(),
        createdUtc: now,
      );
      return record;
    });
  }

  /// Updates a party and enqueues a `sync_outbox` `UPSERT`.
  Future<PartyRecord> update(PartyRecord party) async {
    return _db.transaction(() async {
      final int now = _db.nowUtcMs();
      final PartyRecord updated = PartyRecord(
        id: party.id,
        updatedAtUtc: now,
        syncVersion: party.syncVersion + 1,
        originDeviceId: party.originDeviceId,
        deletedAtUtc: party.deletedAtUtc,
        companyId: party.companyId,
        role: party.role,
        name: party.name,
        address: party.address,
        stateName: party.stateName,
        stateCode: party.stateCode,
        gstin: party.gstin,
        defaultPos: party.defaultPos,
        phone: party.phone,
        email: party.email,
        defaultReceiverId: party.defaultReceiverId,
        railwayDivision: party.railwayDivision.trim().toUpperCase(),
      );

      await _db.customUpdate(
        'UPDATE parties SET '
        'updated_at_utc = ?, sync_version = ?, company_id = ?, role = ?, '
        'name = ?, address = ?, state_name = ?, state_code = ?, gstin = ?, '
        'default_pos = ?, phone = ?, email = ?, default_receiver_id = ?, '
        'railway_division = ? '
        'WHERE id = ? AND deleted_at_utc IS NULL',
        variables: <Variable<Object>>[
          Variable.withInt(updated.updatedAtUtc),
          Variable.withInt(updated.syncVersion),
          Variable<String>(updated.companyId),
          Variable.withString(updated.role.dbValue),
          Variable.withString(updated.name),
          Variable.withString(updated.address),
          Variable.withString(updated.stateName),
          Variable.withString(updated.stateCode),
          Variable.withString(updated.gstin),
          Variable.withString(updated.defaultPos),
          Variable.withString(updated.phone),
          Variable.withString(updated.email),
          Variable<String>(updated.defaultReceiverId),
          Variable.withString(updated.railwayDivision),
          Variable.withString(updated.id),
        ],
      );

      await _outbox.enqueue(
        entityType: DbTables.parties,
        entityId: updated.id,
        op: SyncOp.upsert,
        payload: updated.toJson(),
        createdUtc: now,
      );
      return updated;
    });
  }

  /// Soft-deletes a party and enqueues a `sync_outbox` `DELETE`.
  Future<void> softDelete(String id) async {
    await _db.transaction(() async {
      final int now = _db.nowUtcMs();
      await _db.customUpdate(
        'UPDATE parties SET deleted_at_utc = ?, updated_at_utc = ?, sync_version = sync_version + 1 '
        'WHERE id = ? AND deleted_at_utc IS NULL',
        variables: <Variable<Object>>[
          Variable.withInt(now),
          Variable.withInt(now),
          Variable.withString(id),
        ],
      );
      await _outbox.enqueue(
        entityType: DbTables.parties,
        entityId: id,
        op: SyncOp.delete,
        payload: <String, Object?>{'id': id, 'deleted_at_utc': now},
        createdUtc: now,
      );
    });
  }

  /// Fetches a party by [id].
  Future<PartyRecord?> getById(
    String id, {
    bool includeDeleted = false,
  }) async {
    final String query = includeDeleted
        ? 'SELECT * FROM parties WHERE id = ? LIMIT 1'
        : 'SELECT * FROM parties WHERE id = ? AND deleted_at_utc IS NULL LIMIT 1';
    final List<QueryRow> rows = await _db.customSelect(
      query,
      variables: <Variable<Object>>[Variable.withString(id)],
    ).get();
    return rows.isEmpty ? null : _mapRow(rows.first);
  }

  /// Lists parties visible to [companyId] (including shared `NULL` parties).
  Future<List<PartyRecord>> listForCompany({
    required String companyId,
    PartyRole? role,
    String search = '',
  }) async {
    final String term = '%${search.trim().toLowerCase()}%';
    final String roleFilter = role?.dbValue ?? '';
    final List<QueryRow> rows = await _db.customSelect(
      'SELECT * FROM parties '
      'WHERE deleted_at_utc IS NULL '
      'AND (company_id IS NULL OR company_id = ?) '
      "AND (? = '' OR role = ? OR role = 'BOTH') "
      "AND (? = '%%' OR lower(name) LIKE ? OR lower(gstin) LIKE ?) "
      'ORDER BY name ASC',
      variables: <Variable<Object>>[
        Variable.withString(companyId),
        Variable.withString(roleFilter),
        Variable.withString(roleFilter),
        Variable.withString(term),
        Variable.withString(term),
        Variable.withString(term),
      ],
    ).get();
    return rows.map(_mapRow).toList(growable: false);
  }

  static PartyRecord _mapRow(QueryRow row) => PartyRecord(
    id: row.read<String>('id'),
    updatedAtUtc: row.read<int>('updated_at_utc'),
    syncVersion: row.read<int>('sync_version'),
    originDeviceId: row.read<String>('origin_device_id'),
    deletedAtUtc: row.readNullable<int>('deleted_at_utc'),
    companyId: row.readNullable<String>('company_id'),
    role: PartyRole.fromDb(row.read<String>('role')),
    name: row.read<String>('name'),
    address: row.read<String>('address'),
    stateName: row.read<String>('state_name'),
    stateCode: row.read<String>('state_code'),
    gstin: row.read<String>('gstin'),
    defaultPos: row.read<String>('default_pos'),
    phone: row.read<String>('phone'),
    email: row.read<String>('email'),
    defaultReceiverId: row.readNullable<String>('default_receiver_id'),
    railwayDivision: row.read<String>('railway_division'),
  );
}
