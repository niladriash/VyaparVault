/// Party role classification for B2B receivers and consignees.
enum PartyRole {
  /// Billing party (Bill To).
  receiver('RECEIVER'),

  /// Delivery party (Ship To).
  consignee('CONSIGNEE'),

  /// Party eligible as both receiver and consignee.
  both('BOTH');

  const PartyRole(this.dbValue);

  /// Database string value persisted in the `role` column.
  final String dbValue;

  /// Parses a persisted [value] into its corresponding [PartyRole].
  ///
  /// Throws an [ArgumentError] if [value] is unrecognized.
  static PartyRole fromDb(String value) => switch (value) {
    'RECEIVER' => PartyRole.receiver,
    'CONSIGNEE' => PartyRole.consignee,
    'BOTH' => PartyRole.both,
    _ => throw ArgumentError.value(value, 'value', 'Unknown PartyRole.'),
  };
}

/// Immutable party record (Receiver, Consignee, or Both).
final class PartyRecord {
  /// Creates a [PartyRecord].
  const PartyRecord({
    required this.id,
    required this.updatedAtUtc,
    required this.syncVersion,
    required this.originDeviceId,
    this.deletedAtUtc,
    this.companyId,
    required this.role,
    required this.name,
    required this.address,
    required this.stateName,
    required this.stateCode,
    required this.gstin,
    required this.defaultPos,
    this.phone = '',
    this.email = '',
    this.defaultReceiverId,
    this.railwayDivision = '',
  });

  final String id;
  final int updatedAtUtc;
  final int syncVersion;
  final String originDeviceId;
  final int? deletedAtUtc;
  final String? companyId;
  final PartyRole role;
  final String name;
  final String address;
  final String stateName;
  final String stateCode;
  final String gstin;
  final String defaultPos;
  final String phone;
  final String email;
  final String? defaultReceiverId;
  final String railwayDivision;

  /// Serializes this party record for sync outbox payloads.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'updated_at_utc': updatedAtUtc,
    'sync_version': syncVersion,
    'origin_device_id': originDeviceId,
    'deleted_at_utc': deletedAtUtc,
    'company_id': companyId,
    'role': role.dbValue,
    'name': name,
    'address': address,
    'state_name': stateName,
    'state_code': stateCode,
    'gstin': gstin,
    'default_pos': defaultPos,
    'phone': phone,
    'email': email,
    'default_receiver_id': defaultReceiverId,
    'railway_division': railwayDivision,
  };

  /// Frozen party snapshot stored on invoices.
  Map<String, Object?> toInvoiceSnapshot() => <String, Object?>{
    'id': id,
    'role': role.dbValue,
    'name': name,
    'address': address,
    'state_name': stateName,
    'state_code': stateCode,
    'gstin': gstin,
    'default_pos': defaultPos,
    'phone': phone,
    'email': email,
    'railway_division': railwayDivision,
  };
}
