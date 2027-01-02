/// Immutable product catalog entry storing monetary defaults in integer paise.
final class ProductRecord {
  /// Creates a [ProductRecord].
  const ProductRecord({
    required this.id,
    required this.updatedAtUtc,
    required this.syncVersion,
    required this.originDeviceId,
    this.deletedAtUtc,
    this.companyId,
    required this.shortName,
    this.specs = '',
    required this.fullDescription,
    required this.hsnCode,
    required this.defaultUnit,
    required this.defaultRatePaise,
    required this.defaultGstBps,
    this.defaultFwdPaise = 0,
  });

  final String id;
  final int updatedAtUtc;
  final int syncVersion;
  final String originDeviceId;
  final int? deletedAtUtc;
  final String? companyId;
  final String shortName;
  final String specs;
  final String fullDescription;

  /// Canonical UI display label: `Product Name - (Specs)` when [specs] is set.
  String get displayName {
    final String s = specs.trim();
    return s.isEmpty ? shortName : '$shortName - ($s)';
  }

  /// Harmonized System of Nomenclature (HSN) or SAC code.
  final String hsnCode;

  /// Default unit of measurement (e.g., `'NOS'`, `'KG'`).
  final String defaultUnit;

  /// Default unit rate stored in integer paise.
  final int defaultRatePaise;

  /// Default GST rate in basis points (`1800` = `18%`).
  final int defaultGstBps;

  /// Default forwarding charge per unit in integer paise.
  final int defaultFwdPaise;

  /// Serializes this product record for sync outbox payloads.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'updated_at_utc': updatedAtUtc,
    'sync_version': syncVersion,
    'origin_device_id': originDeviceId,
    'deleted_at_utc': deletedAtUtc,
    'company_id': companyId,
    'short_name': shortName,
    'specs': specs,
    'full_description': fullDescription,
    'hsn_code': hsnCode,
    'default_unit': defaultUnit,
    'default_rate_paise': defaultRatePaise,
    'default_gst_bps': defaultGstBps,
    'default_fwd_paise': defaultFwdPaise,
  };
}
