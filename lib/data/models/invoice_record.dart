/// Invoice lifecycle state (`DRAFT` is mutable; `SIGNED` is immutable).
enum InvoiceStatus {
  /// Editable draft invoice not yet locked by signature.
  draft('DRAFT'),

  /// Finalized immutable invoice protected by database triggers.
  signed('SIGNED');

  const InvoiceStatus(this.dbValue);

  /// Database string value stored in the `status` column.
  final String dbValue;

  /// Parses a persisted [value] into its corresponding [InvoiceStatus].
  ///
  /// Throws an [ArgumentError] if [value] is unrecognized.
  static InvoiceStatus fromDb(String value) => switch (value) {
    'DRAFT' => InvoiceStatus.draft,
    'SIGNED' => InvoiceStatus.signed,
    _ => throw ArgumentError.value(value, 'value', 'Unknown InvoiceStatus.'),
  };
}

/// Immutable invoice line item record.
final class InvoiceItemRecord {
  /// Creates an [InvoiceItemRecord].
  const InvoiceItemRecord({
    required this.id,
    required this.updatedAtUtc,
    required this.syncVersion,
    required this.originDeviceId,
    this.deletedAtUtc,
    required this.invoiceId,
    required this.slNo,
    this.productId,
    this.orderNoDate = '',
    required this.description,
    required this.hsnCode,
    required this.qtyDecimal,
    required this.unit,
    required this.ratePaise,
    required this.amountPaise,
    this.gstBps,
  });

  final String id;
  final int updatedAtUtc;
  final int syncVersion;
  final String originDeviceId;
  final int? deletedAtUtc;
  final String invoiceId;
  final int slNo;
  final String? productId;
  final String orderNoDate;
  final String description;
  final String hsnCode;
  final String qtyDecimal;
  final String unit;
  final int ratePaise;
  final int amountPaise;

  /// Optional per-line GST rate in basis points (`1200` = `12%`, `1800` = `18%`).
  ///
  /// When `null`, inherits the invoice header's [InvoiceRecord.gstBps].
  final int? gstBps;

  /// Serializes this line item for sync outbox payloads and exports.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'updated_at_utc': updatedAtUtc,
    'sync_version': syncVersion,
    'origin_device_id': originDeviceId,
    'deleted_at_utc': deletedAtUtc,
    'invoice_id': invoiceId,
    'sl_no': slNo,
    'product_id': productId,
    'order_no_date': orderNoDate,
    'description': description,
    'hsn_code': hsnCode,
    'qty_decimal': qtyDecimal,
    'unit': unit,
    'rate_paise': ratePaise,
    'amount_paise': amountPaise,
    'gst_bps': gstBps,
  };
}

/// Immutable invoice header record with frozen seller/receiver/consignee JSON.
///
/// All monetary values are stored in integer paise to avoid floating-point drift.
final class InvoiceRecord {
  /// Creates an [InvoiceRecord].
  const InvoiceRecord({
    required this.id,
    required this.updatedAtUtc,
    required this.syncVersion,
    required this.originDeviceId,
    this.deletedAtUtc,
    required this.companyId,
    required this.invNo,
    required this.invDate,
    this.challanNo = '',
    this.challanDate = '',
    this.vehicleNo = '',
    this.supplyDt = '',
    required this.placeOfSupply,
    required this.receiverId,
    required this.receiverSnapshotJson,
    required this.consigneeId,
    required this.consigneeSnapshotJson,
    required this.sellerSnapshotJson,
    required this.grossPaise,
    required this.fwdMode,
    this.fwdRatePaise = 0,
    this.fwdTotalPaise = 0,
    this.frtPaise = 0,
    required this.taxablePaise,
    required this.taxType,
    required this.gstBps,
    this.cgstPaise = 0,
    this.sgstPaise = 0,
    this.igstPaise = 0,
    required this.netPaise,
    this.packingNote = '',
    this.enclosures = '',
    this.paymentTerms = '',
    this.referenceNoDate = '',
    this.dispatchedThrough = '',
    this.destination = '',
    this.deliveryTerms = '',
    this.irn = '',
    this.ackNo = '',
    this.ackDate = '',
    this.signedQrCode = '',
    this.ewbNo = '',
    this.ewbDt = '',
    this.ewbValidTill = '',
    this.status = InvoiceStatus.draft,
    this.signedPdfPath,
    this.signedPdfSha256,
    this.signedAtUtc,
    this.signerCn,
  });

  final String id;
  final int updatedAtUtc;
  final int syncVersion;
  final String originDeviceId;
  final int? deletedAtUtc;
  final String companyId;
  final String invNo;
  final String invDate;
  final String challanNo;
  final String challanDate;
  final String vehicleNo;
  final String supplyDt;
  final String placeOfSupply;
  final String receiverId;
  final String receiverSnapshotJson;
  final String consigneeId;
  final String consigneeSnapshotJson;
  final String sellerSnapshotJson;
  final int grossPaise;
  final String fwdMode;
  final int fwdRatePaise;
  final int fwdTotalPaise;
  final int frtPaise;
  final int taxablePaise;
  final String taxType;
  final int gstBps;
  final int cgstPaise;
  final int sgstPaise;
  final int igstPaise;
  final int netPaise;
  final String packingNote;
  final String enclosures;
  final String paymentTerms;
  final String referenceNoDate;
  final String dispatchedThrough;
  final String destination;
  final String deliveryTerms;
  final String irn;
  final String ackNo;
  final String ackDate;
  final String signedQrCode;
  final String ewbNo;
  final String ewbDt;
  final String ewbValidTill;
  final InvoiceStatus status;

  /// Whether a NIC-IRP IRN has been attached to this invoice.
  bool get hasIrn => irn.trim().isNotEmpty;

  /// Returns a copy with overlaid NIC-IRP e-Invoice or e-Way Bill metadata.
  ///
  /// Leaves financial amounts, party snapshots, and [status] untouched so
  /// `SIGNED` invoice immutability is preserved.
  InvoiceRecord copyWithEinvoice({
    String? irn,
    String? ackNo,
    String? ackDate,
    String? signedQrCode,
    String? ewbNo,
    String? ewbDt,
    String? ewbValidTill,
  }) => InvoiceRecord(
    id: id,
    updatedAtUtc: updatedAtUtc,
    syncVersion: syncVersion,
    originDeviceId: originDeviceId,
    deletedAtUtc: deletedAtUtc,
    companyId: companyId,
    invNo: invNo,
    invDate: invDate,
    challanNo: challanNo,
    challanDate: challanDate,
    vehicleNo: vehicleNo,
    supplyDt: supplyDt,
    placeOfSupply: placeOfSupply,
    receiverId: receiverId,
    receiverSnapshotJson: receiverSnapshotJson,
    consigneeId: consigneeId,
    consigneeSnapshotJson: consigneeSnapshotJson,
    sellerSnapshotJson: sellerSnapshotJson,
    grossPaise: grossPaise,
    fwdMode: fwdMode,
    fwdRatePaise: fwdRatePaise,
    fwdTotalPaise: fwdTotalPaise,
    frtPaise: frtPaise,
    taxablePaise: taxablePaise,
    taxType: taxType,
    gstBps: gstBps,
    cgstPaise: cgstPaise,
    sgstPaise: sgstPaise,
    igstPaise: igstPaise,
    netPaise: netPaise,
    packingNote: packingNote,
    enclosures: enclosures,
    paymentTerms: paymentTerms,
    referenceNoDate: referenceNoDate,
    dispatchedThrough: dispatchedThrough,
    destination: destination,
    deliveryTerms: deliveryTerms,
    irn: irn ?? this.irn,
    ackNo: ackNo ?? this.ackNo,
    ackDate: ackDate ?? this.ackDate,
    signedQrCode: signedQrCode ?? this.signedQrCode,
    ewbNo: ewbNo ?? this.ewbNo,
    ewbDt: ewbDt ?? this.ewbDt,
    ewbValidTill: ewbValidTill ?? this.ewbValidTill,
    status: status,
    signedPdfPath: signedPdfPath,
    signedPdfSha256: signedPdfSha256,
    signedAtUtc: signedAtUtc,
    signerCn: signerCn,
  );
  /// Local path to the signed PDF file, or `null` for unsigned drafts.
  final String? signedPdfPath;

  /// Hex-encoded SHA-256 hash of [signedPdfPath], or `null` if unsigned.
  final String? signedPdfSha256;

  /// Unix timestamp in milliseconds when the invoice was signed.
  final int? signedAtUtc;

  /// Common name (CN) of the DSC certificate used to sign, if any.
  final String? signerCn;

  /// Serializes this invoice header for sync outbox payloads and exports.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'updated_at_utc': updatedAtUtc,
    'sync_version': syncVersion,
    'origin_device_id': originDeviceId,
    'deleted_at_utc': deletedAtUtc,
    'company_id': companyId,
    'inv_no': invNo,
    'inv_date': invDate,
    'challan_no': challanNo,
    'challan_date': challanDate,
    'vehicle_no': vehicleNo,
    'supply_dt': supplyDt,
    'place_of_supply': placeOfSupply,
    'receiver_id': receiverId,
    'receiver_snapshot_json': receiverSnapshotJson,
    'consignee_id': consigneeId,
    'consignee_snapshot_json': consigneeSnapshotJson,
    'seller_snapshot_json': sellerSnapshotJson,
    'gross_paise': grossPaise,
    'fwd_mode': fwdMode,
    'fwd_rate_paise': fwdRatePaise,
    'fwd_total_paise': fwdTotalPaise,
    'frt_paise': frtPaise,
    'taxable_paise': taxablePaise,
    'tax_type': taxType,
    'gst_bps': gstBps,
    'cgst_paise': cgstPaise,
    'sgst_paise': sgstPaise,
    'igst_paise': igstPaise,
    'net_paise': netPaise,
    'packing_note': packingNote,
    'enclosures': enclosures,
    'payment_terms': paymentTerms,
    'reference_no_date': referenceNoDate,
    'dispatched_through': dispatchedThrough,
    'destination': destination,
    'delivery_terms': deliveryTerms,
    'irn': irn,
    'ack_no': ackNo,
    'ack_date': ackDate,
    'signed_qr_code': signedQrCode,
    'ewb_no': ewbNo,
    'ewb_dt': ewbDt,
    'ewb_valid_till': ewbValidTill,
    'status': status.dbValue,
    'signed_pdf_path': signedPdfPath,
    'signed_pdf_sha256': signedPdfSha256,
    'signed_at_utc': signedAtUtc,
    'signer_cn': signerCn,
  };
}
