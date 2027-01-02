/// Immutable seller company record with banking, GST, FY series, and SMTP meta.
final class CompanyRecord {
  /// Creates a [CompanyRecord].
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

  /// Unique company identifier (UUID v7).
  final String id;

  /// Unix timestamp in milliseconds of the last update.
  final int updatedAtUtc;

  /// Monotonic sync version incremented on each local or remote mutation.
  final int syncVersion;

  /// Identifier of the device that last mutated this record.
  final String originDeviceId;

  /// Soft-delete timestamp in Unix milliseconds, or `null` when active.
  final int? deletedAtUtc;

  /// Legal or trading name printed on invoices.
  final String name;

  /// Full registered postal address.
  final String address;

  /// Display name of the seller's GST registration state.
  final String stateName;

  /// Two-digit GST state code (e.g., `'19'`).
  final String stateCode;

  /// 15-character GST Identification Number.
  final String gstin;

  /// 10-character Permanent Account Number.
  final String pan;

  /// Contact phone number printed on documents.
  final String phone;

  /// Contact email address printed on documents.
  final String email;

  /// Bank name for remittance details.
  final String bankName;

  /// Bank branch name.
  final String branchName;

  /// Bank account number.
  final String accountNo;

  /// Indian Financial System Code (IFSC).
  final String ifsc;

  /// Magnetic Ink Character Recognition (MICR) code.
  final String micr;

  /// Authorized signatory designation printed above the signature line.
  final String signatoryTitle;

  /// Default legal declaration text shown on invoices.
  final String declaration;

  /// Default enclosures text pre-filled on new invoices.
  final String defaultEnclosures;

  /// Invoice numbering prefix for this company.
  final String invPrefix;

  /// Optional device-scoped tag to prevent offline invoice number collisions.
  final String deviceSeriesTag;

  /// Next sequential invoice number to allocate for [currentFy].
  final int nextSeq;

  /// Active financial year label (e.g., `'26-27'`).
  final String currentFy;

  /// SMTP server hostname used for invoice dispatch.
  final String smtpHost;

  /// SMTP server port (defaults to `587`).
  final int smtpPort;

  /// SMTP login username; passwords are stored separately in secure storage.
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
