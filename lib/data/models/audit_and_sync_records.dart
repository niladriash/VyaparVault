/// Append-only SHA-256 hash-chained audit trail record.
final class AuditLogEntry {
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

  final int id;
  final String eventType;
  final String authMode;
  final String entityType;
  final String entityId;
  final String metaJson;
  final int createdUtc;
  final String prevHash;
  final String rowHash;
}

/// Sync queue operation type.
enum SyncOp {
  upsert('UPSERT'),
  delete('DELETE');

  const SyncOp(this.dbValue);
  final String dbValue;

  static SyncOp fromDb(String value) => switch (value) {
    'UPSERT' => SyncOp.upsert,
    'DELETE' => SyncOp.delete,
    _ => throw ArgumentError.value(value, 'value', 'Unknown SyncOp.'),
  };
}

/// Local mutation entry awaiting client-side E2EE upload in Phase 8.
final class SyncOutboxEntry {
  const SyncOutboxEntry({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.op,
    required this.payloadJson,
    required this.createdUtc,
    this.syncedAtUtc,
  });

  final String id;
  final String entityType;
  final String entityId;
  final SyncOp op;
  final String payloadJson;
  final int createdUtc;
  final int? syncedAtUtc;
}

/// Signed PDF blob manifest entry tracking local and future remote sync state.
final class BlobManifestEntry {
  const BlobManifestEntry({
    required this.id,
    required this.invoiceId,
    required this.fileSha256,
    required this.localPath,
    this.remoteKey,
    required this.syncStatus,
  });

  final String id;
  final String invoiceId;
  final String fileSha256;
  final String localPath;
  final String? remoteKey;
  final String syncStatus;
}
