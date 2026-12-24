/// Immutable seller company record with banking, GST, FY series, and SMTP meta.
final class CompanyRecord {
  const CompanyRecord({
    required this.id,
    required this.updatedAtUtc,
    required this.syncVersion,
    required this.originDeviceId,
    this.deletedAtUtc,
    required this.name,
    required this.address,
    required this.stateName,
    required this.stateCode,
    required this.gstin,
    required this.pan,
    required this.phone,
    required this.email,
    required this.bankName,
    required this.branchName,
    required this.accountNo,
    required this.ifsc,
    required this.micr,
    required this.signatoryTitle,
    required this.declaration,
    required this.defaultEnclosures,
    required this.invPrefix,
    this.deviceSeriesTag = '',
    this.nextSeq = 1,
    required this.currentFy,
    this.smtpHost = '',
    this.smtpPort = 587,
    this.smtpUser = '',
  });

  final String id;
  final int updatedAtUtc;
  final int syncVersion;
  final String originDeviceId;
  final int? deletedAtUtc;
  final String name;
  final String address;
  final String stateName;
  final String stateCode;
  final String gstin;
  final String pan;
  final String phone;
  final String email;
  final String bankName;
  final String branchName;
  final String accountNo;
  final String ifsc;
  final String micr;
  final String signatoryTitle;
  final String declaration;
  final String defaultEnclosures;
  final String invPrefix;
  final String deviceSeriesTag;
  final int nextSeq;
  final String currentFy;
  final String smtpHost;
  final int smtpPort;
  final String smtpUser;

  /// Serializes business fields for sync outbox payloads and invoice snapshots.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'updated_at_utc': updatedAtUtc,
    'sync_version': syncVersion,
    'origin_device_id': originDeviceId,
    'deleted_at_utc': deletedAtUtc,
    'name': name,
    'address': address,
    'state_name': stateName,
    'state_code': stateCode,
    'gstin': gstin,
    'pan': pan,
    'phone': phone,
    'email': email,
    'bank_name': bankName,
    'branch_name': branchName,
    'account_no': accountNo,
    'ifsc': ifsc,
    'micr': micr,
    'signatory_title': signatoryTitle,
    'declaration': declaration,
    'default_enclosures': defaultEnclosures,
    'inv_prefix': invPrefix,
    'device_series_tag': deviceSeriesTag,
    'next_seq': nextSeq,
    'current_fy': currentFy,
    'smtp_host': smtpHost,
    'smtp_port': smtpPort,
    'smtp_user': smtpUser,
  };

  /// Frozen seller snapshot stored on invoices (excludes mutable SMTP/seq info).
  Map<String, Object?> toInvoiceSnapshot() => <String, Object?>{
    'id': id,
    'name': name,
    'address': address,
    'state_name': stateName,
    'state_code': stateCode,
    'gstin': gstin,
    'pan': pan,
    'phone': phone,
    'email': email,
    'bank_name': bankName,
    'branch_name': branchName,
    'account_no': accountNo,
    'ifsc': ifsc,
    'micr': micr,
    'signatory_title': signatoryTitle,
    'declaration': declaration,
    'default_enclosures': defaultEnclosures,
  };
}
