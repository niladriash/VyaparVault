/// Append-only SHA-256 hash-chained audit trail record.
final class AuditLogEntry {
  /// Creates an [AuditLogEntry].
  const AuditLogEntry({
    required this.id,
    required this.eventType,
    required this.authMode,
    required this.entityType,
    required this.entityId,
    required this.metaJson,
    required this.createdUtc,
    required this.prevHash,
    required this.rowHash,
  });

  /// Monotonic primary key assigned by SQLite.
  final int id;

  /// Event name describing the recorded action.
  final String eventType;

  /// Authentication mode active when the event occurred.
  final String authMode;

  /// Target table or domain entity type (e.g., `'invoice'`).
  final String entityType;

  /// Identifier of the affected entity record.
  final String entityId;

  /// Non-sensitive JSON metadata attached to the event.
  final String metaJson;

  /// Unix timestamp in milliseconds when the entry was recorded.
  final int createdUtc;

  /// SHA-256 hash of the preceding audit row to detect tampering.
  final String prevHash;

  /// SHA-256 hash covering this row and [prevHash].
  final String rowHash;
}

/// Sync queue operation type.
enum SyncOp {
  /// Inserts or updates the target record.
  upsert('UPSERT'),

  /// Marks the target record as deleted (tombstone).
  delete('DELETE');

  const SyncOp(this.dbValue);

  /// Database string value persisted in the outbox table.
  final String dbValue;

  /// Parses a persisted [value] into its corresponding [SyncOp].
  ///
  /// Throws an [ArgumentError] if [value] is unrecognized.
  static SyncOp fromDb(String value) => switch (value) {
    'UPSERT' => SyncOp.upsert,
    'DELETE' => SyncOp.delete,
    _ => throw ArgumentError.value(value, 'value', 'Unknown SyncOp.'),
  };
}

/// Local mutation entry awaiting client-side E2EE upload.
final class SyncOutboxEntry {
  /// Creates a [SyncOutboxEntry].
  const SyncOutboxEntry({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.op,
    required this.payloadJson,
    required this.createdUtc,
    this.syncedAtUtc,
  });

  /// Unique outbox entry identifier.
  final String id;

  /// Target entity collection name.
  final String entityType;

  /// Identifier of the mutated entity record.
  final String entityId;

  /// Mutation operation to apply remotely.
  final SyncOp op;

  /// Serialized JSON snapshot of the mutation payload.
  final String payloadJson;

  /// Unix timestamp in milliseconds when the mutation was enqueued.
  final int createdUtc;

  /// Unix timestamp in milliseconds when upload completed, or `null` if pending.
  final int? syncedAtUtc;
}

/// Signed PDF blob manifest entry tracking local and remote sync state.
final class BlobManifestEntry {
  /// Creates a [BlobManifestEntry].
  const BlobManifestEntry({
    required this.id,
    required this.invoiceId,
    required this.fileSha256,
    required this.localPath,
    this.remoteKey,
    required this.syncStatus,
  });

  /// Unique manifest entry identifier.
  final String id;

  /// Identifier of the owning invoice.
  final String invoiceId;

  /// Hex-encoded SHA-256 digest of the signed PDF file.
  final String fileSha256;

  /// Absolute path to the signed PDF on local disk.
  final String localPath;

  /// Encrypted remote storage key once uploaded, or `null` if local-only.
  final String? remoteKey;

  /// Current blob replication status string.
  final String syncStatus;
}
