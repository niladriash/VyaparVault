import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../models/audit_and_sync_records.dart';

/// Result returned by [AuditRepo.verifyChain].
final class AuditChainVerification {
  /// Creates an [AuditChainVerification] summary.
  const AuditChainVerification({
    required this.isValid,
    required this.checkedCount,
    this.brokenAtId,
    this.reason,
  });

  /// Whether every audit row matches the SHA-256 hash chain from genesis.
  final bool isValid;

  /// Number of rows inspected before completion or first detected mismatch.
  final int checkedCount;

  /// Row ID where tampering or chain break was first detected, if any.
  final int? brokenAtId;

  /// Non-sensitive diagnostic reason for chain verification failure.
  final String? reason;
}

/// Append-only SHA-256 hash-chained audit trail repository.
class AuditRepo {
  /// Creates an [AuditRepo] backed by [db].
  AuditRepo(this._db);

  /// Previous hash value linked by the very first row in an empty audit log.
  static final String genesisHash = '0' * 64;

  static final Sha256 _sha256 = Sha256();

  final AppDatabase _db;

  /// Appends a new hash-chained event inside the current/new transaction.
  Future<AuditLogEntry> append({
    required String eventType,
    required String authMode,
    required String entityType,
    required String entityId,
    Map<String, Object?> meta = const <String, Object?>{},
    int? createdUtc,
  }) async {
    return _db.transaction(() async {
      final List<QueryRow> lastRows = await _db.customSelect(
        'SELECT row_hash FROM audit_logs ORDER BY id DESC LIMIT 1',
      ).get();
      final String prevHash = lastRows.isEmpty
          ? genesisHash
          : lastRows.first.read<String>('row_hash');
      final int timestamp = createdUtc ?? _db.nowUtcMs();
      final String metaJson = jsonEncode(meta);
      final String rowHash = await computeRowHash(
        prevHash: prevHash,
        eventType: eventType,
        authMode: authMode,
        entityType: entityType,
        entityId: entityId,
        metaJson: metaJson,
        createdUtc: timestamp,
      );

      final int id = await _db.customInsert(
        'INSERT INTO audit_logs (event_type, auth_mode, entity_type, entity_id, meta_json, created_utc, prev_hash, row_hash) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        variables: <Variable<Object>>[
          Variable.withString(eventType),
          Variable.withString(authMode),
          Variable.withString(entityType),
          Variable.withString(entityId),
          Variable.withString(metaJson),
          Variable.withInt(timestamp),
          Variable.withString(prevHash),
          Variable.withString(rowHash),
        ],
      );

      return AuditLogEntry(
        id: id,
        eventType: eventType,
        authMode: authMode,
        entityType: entityType,
        entityId: entityId,
        metaJson: metaJson,
        createdUtc: timestamp,
        prevHash: prevHash,
        rowHash: rowHash,
      );
    });
  }

  /// Returns all audit log rows ordered ascending by ID.
  Future<List<AuditLogEntry>> listAll() async {
    final List<QueryRow> rows = await _db.customSelect(
      'SELECT id, event_type, auth_mode, entity_type, entity_id, meta_json, created_utc, prev_hash, row_hash '
      'FROM audit_logs ORDER BY id ASC',
    ).get();
    return rows.map(_mapRow).toList(growable: false);
  }

  /// Verifies the full SHA-256 hash chain from [genesisHash] to latest entry.
  Future<AuditChainVerification> verifyChain() async {
    final List<AuditLogEntry> entries = await listAll();
    String expectedPrev = genesisHash;

    for (int i = 0; i < entries.length; i++) {
      final AuditLogEntry entry = entries[i];
      if (entry.prevHash != expectedPrev) {
        return AuditChainVerification(
          isValid: false,
          checkedCount: i + 1,
          brokenAtId: entry.id,
          reason: 'prev_hash link mismatch',
        );
      }

      final String expectedRowHash = await computeRowHash(
        prevHash: entry.prevHash,
        eventType: entry.eventType,
        authMode: entry.authMode,
        entityType: entry.entityType,
        entityId: entry.entityId,
        metaJson: entry.metaJson,
        createdUtc: entry.createdUtc,
      );
      if (entry.rowHash != expectedRowHash) {
        return AuditChainVerification(
          isValid: false,
          checkedCount: i + 1,
          brokenAtId: entry.id,
          reason: 'row_hash integrity mismatch',
        );
      }

      expectedPrev = entry.rowHash;
    }

    return AuditChainVerification(isValid: true, checkedCount: entries.length);
  }

  /// Computes the canonical lowercase hex SHA-256 digest for an audit entry.
  static Future<String> computeRowHash({
    required String prevHash,
    required String eventType,
    required String authMode,
    required String entityType,
    required String entityId,
    required String metaJson,
    required int createdUtc,
  }) async {
    final String canonical = jsonEncode(<Object>[
      prevHash,
      eventType,
      authMode,
      entityType,
      entityId,
      metaJson,
      createdUtc,
    ]);
    final Hash digest = await _sha256.hash(utf8.encode(canonical));
    final StringBuffer hex = StringBuffer();
    for (final int byte in digest.bytes) {
      hex.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return hex.toString();
  }

  static AuditLogEntry _mapRow(QueryRow row) => AuditLogEntry(
    id: row.read<int>('id'),
    eventType: row.read<String>('event_type'),
    authMode: row.read<String>('auth_mode'),
    entityType: row.read<String>('entity_type'),
    entityId: row.read<String>('entity_id'),
    metaJson: row.read<String>('meta_json'),
    createdUtc: row.read<int>('created_utc'),
    prevHash: row.read<String>('prev_hash'),
    rowHash: row.read<String>('row_hash'),
  );
}
