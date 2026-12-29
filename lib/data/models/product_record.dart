/// Immutable product catalog entry storing monetary defaults in integer paise.
final class ProductRecord {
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
  final String hsnCode;
  final String defaultUnit;
  final int defaultRatePaise;
  final int defaultGstBps;
  final int defaultFwdPaise;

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
