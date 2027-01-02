import 'package:drift/drift.dart';

import '../models/invoice_record.dart';

/// Shared SQL select clauses and row-mapping helpers for [InvoiceRepo].
abstract final class InvoiceRepoMapper {
  /// Column projection overlaying `invoice_einvoice_meta` onto `invoices`.
  static const String selectJoinedPrefix =
      'SELECT i.*, '
      'm.irn AS meta_irn, m.ack_no AS meta_ack_no, m.ack_date AS meta_ack_date, '
      'm.signed_qr_code AS meta_signed_qr_code, '
      'm.ewb_no AS meta_ewb_no, m.ewb_dt AS meta_ewb_dt, m.ewb_valid_till AS meta_ewb_valid_till '
      'FROM invoices i '
      'LEFT JOIN invoice_einvoice_meta m ON m.invoice_id = i.id ';

  /// Maps a joined `invoices` + `invoice_einvoice_meta` row to [InvoiceRecord].
  static InvoiceRecord mapInvoiceRow(QueryRow row) => InvoiceRecord(
    id: row.read<String>('id'),
    updatedAtUtc: row.read<int>('updated_at_utc'),
    syncVersion: row.read<int>('sync_version'),
    originDeviceId: row.read<String>('origin_device_id'),
    deletedAtUtc: row.readNullable<int>('deleted_at_utc'),
    companyId: row.read<String>('company_id'),
    invNo: row.read<String>('inv_no'),
    invDate: row.read<String>('inv_date'),
    challanNo: row.read<String>('challan_no'),
    challanDate: row.read<String>('challan_date'),
    vehicleNo: row.read<String>('vehicle_no'),
    supplyDt: row.read<String>('supply_dt'),
    placeOfSupply: row.read<String>('place_of_supply'),
    receiverId: row.read<String>('receiver_id'),
    receiverSnapshotJson: row.read<String>('receiver_snapshot_json'),
    consigneeId: row.read<String>('consignee_id'),
    consigneeSnapshotJson: row.read<String>('consignee_snapshot_json'),
    sellerSnapshotJson: row.read<String>('seller_snapshot_json'),
    grossPaise: row.read<int>('gross_paise'),
    fwdMode: row.read<String>('fwd_mode'),
    fwdRatePaise: row.read<int>('fwd_rate_paise'),
    fwdTotalPaise: row.read<int>('fwd_total_paise'),
    frtPaise: row.read<int>('frt_paise'),
    taxablePaise: row.read<int>('taxable_paise'),
    taxType: row.read<String>('tax_type'),
    gstBps: row.read<int>('gst_bps'),
    cgstPaise: row.read<int>('cgst_paise'),
    sgstPaise: row.read<int>('sgst_paise'),
    igstPaise: row.read<int>('igst_paise'),
    netPaise: row.read<int>('net_paise'),
    packingNote: row.read<String>('packing_note'),
    enclosures: row.read<String>('enclosures'),
    paymentTerms: row.read<String>('payment_terms'),
    referenceNoDate: row.read<String>('reference_no_date'),
    dispatchedThrough: row.read<String>('dispatched_through'),
    destination: row.read<String>('destination'),
    deliveryTerms: row.read<String>('delivery_terms'),
    irn: _preferMeta(row, 'meta_irn', 'irn'),
    ackNo: _preferMeta(row, 'meta_ack_no', 'ack_no'),
    ackDate: _preferMeta(row, 'meta_ack_date', 'ack_date'),
    signedQrCode: _preferMeta(row, 'meta_signed_qr_code', 'signed_qr_code'),
    ewbNo: row.readNullable<String>('meta_ewb_no') ?? '',
    ewbDt: row.readNullable<String>('meta_ewb_dt') ?? '',
    ewbValidTill: row.readNullable<String>('meta_ewb_valid_till') ?? '',
    status: InvoiceStatus.fromDb(row.read<String>('status')),
    signedPdfPath: row.readNullable<String>('signed_pdf_path'),
    signedPdfSha256: row.readNullable<String>('signed_pdf_sha256'),
    signedAtUtc: row.readNullable<int>('signed_at_utc'),
    signerCn: row.readNullable<String>('signer_cn'),
  );

  /// Maps an `invoice_items` row to [InvoiceItemRecord].
  static InvoiceItemRecord mapItemRow(QueryRow row) => InvoiceItemRecord(
    id: row.read<String>('id'),
    updatedAtUtc: row.read<int>('updated_at_utc'),
    syncVersion: row.read<int>('sync_version'),
    originDeviceId: row.read<String>('origin_device_id'),
    deletedAtUtc: row.readNullable<int>('deleted_at_utc'),
    invoiceId: row.read<String>('invoice_id'),
    slNo: row.read<int>('sl_no'),
    productId: row.readNullable<String>('product_id'),
    orderNoDate: row.read<String>('order_no_date'),
    description: row.read<String>('description'),
    hsnCode: row.read<String>('hsn_code'),
    qtyDecimal: row.read<String>('qty_decimal'),
    unit: row.read<String>('unit'),
    ratePaise: row.read<int>('rate_paise'),
    amountPaise: row.read<int>('amount_paise'),
    gstBps: row.readNullable<int>('gst_bps'),
  );

  static String _preferMeta(QueryRow row, String metaCol, String baseCol) {
    final String? meta = row.readNullable<String>(metaCol);
    if (meta != null && meta.trim().isNotEmpty) {
      return meta;
    }
    return row.read<String>(baseCol);
  }
}
