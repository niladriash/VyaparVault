import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../models/invoice_record.dart';

/// Parameterized SQL statements and variable bindings for `invoices` writes.
abstract final class InvoiceRepoSql {
  /// Inserts a new `DRAFT` invoice row with frozen party/seller snapshots.
  static Future<void> insertDraftRow(
    AppDatabase db,
    InvoiceRecord record,
  ) => db.customInsert(
    'INSERT INTO invoices ('
    'id, updated_at_utc, sync_version, origin_device_id, deleted_at_utc, '
    'company_id, inv_no, inv_date, challan_no, challan_date, vehicle_no, '
    'supply_dt, place_of_supply, receiver_id, receiver_snapshot_json, '
    'consignee_id, consignee_snapshot_json, seller_snapshot_json, '
    'gross_paise, fwd_mode, fwd_rate_paise, fwd_total_paise, frt_paise, '
    'taxable_paise, tax_type, gst_bps, cgst_paise, sgst_paise, igst_paise, '
    'net_paise, packing_note, enclosures, payment_terms, '
    'reference_no_date, dispatched_through, destination, delivery_terms, '
    'irn, ack_no, ack_date, signed_qr_code, '
    'status, signed_pdf_path, '
    'signed_pdf_sha256, signed_at_utc, signer_cn'
    ') VALUES (?, ?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, NULL, NULL, NULL)',
    variables: <Variable<Object>>[
      Variable.withString(record.id),
      Variable.withInt(record.updatedAtUtc),
      Variable.withInt(record.syncVersion),
      Variable.withString(record.originDeviceId),
      Variable.withString(record.companyId),
      Variable.withString(record.invNo),
      Variable.withString(record.invDate),
      Variable.withString(record.challanNo),
      Variable.withString(record.challanDate),
      Variable.withString(record.vehicleNo),
      Variable.withString(record.supplyDt),
      Variable.withString(record.placeOfSupply),
      Variable.withString(record.receiverId),
      Variable.withString(record.receiverSnapshotJson),
      Variable.withString(record.consigneeId),
      Variable.withString(record.consigneeSnapshotJson),
      Variable.withString(record.sellerSnapshotJson),
      Variable.withInt(record.grossPaise),
      Variable.withString(record.fwdMode),
      Variable.withInt(record.fwdRatePaise),
      Variable.withInt(record.fwdTotalPaise),
      Variable.withInt(record.frtPaise),
      Variable.withInt(record.taxablePaise),
      Variable.withString(record.taxType),
      Variable.withInt(record.gstBps),
      Variable.withInt(record.cgstPaise),
      Variable.withInt(record.sgstPaise),
      Variable.withInt(record.igstPaise),
      Variable.withInt(record.netPaise),
      Variable.withString(record.packingNote),
      Variable.withString(record.enclosures),
      Variable.withString(record.paymentTerms),
      Variable.withString(record.referenceNoDate),
      Variable.withString(record.dispatchedThrough),
      Variable.withString(record.destination),
      Variable.withString(record.deliveryTerms),
      Variable.withString(record.irn),
      Variable.withString(record.ackNo),
      Variable.withString(record.ackDate),
      Variable.withString(record.signedQrCode),
      Variable.withString(record.status.dbValue),
    ],
  );

  /// Updates mutable header columns of an existing `DRAFT` invoice row.
  static Future<void> updateDraftRow(
    AppDatabase db, {
    required InvoiceRecord draft,
    required int updatedAtUtc,
    required int nextVersion,
  }) => db.customUpdate(
    'UPDATE invoices SET '
    'updated_at_utc = ?, sync_version = ?, inv_date = ?, challan_no = ?, '
    'challan_date = ?, vehicle_no = ?, supply_dt = ?, place_of_supply = ?, '
    'gross_paise = ?, fwd_mode = ?, fwd_rate_paise = ?, fwd_total_paise = ?, '
    'frt_paise = ?, taxable_paise = ?, tax_type = ?, gst_bps = ?, '
    'cgst_paise = ?, sgst_paise = ?, igst_paise = ?, net_paise = ?, '
    'packing_note = ?, enclosures = ?, payment_terms = ?, '
    'reference_no_date = ?, dispatched_through = ?, destination = ?, '
    'delivery_terms = ?, irn = ?, ack_no = ?, ack_date = ?, '
    'signed_qr_code = ? '
    "WHERE id = ? AND status = 'DRAFT' AND deleted_at_utc IS NULL",
    variables: <Variable<Object>>[
      Variable.withInt(updatedAtUtc),
      Variable.withInt(nextVersion),
      Variable.withString(draft.invDate),
      Variable.withString(draft.challanNo),
      Variable.withString(draft.challanDate),
      Variable.withString(draft.vehicleNo),
      Variable.withString(draft.supplyDt),
      Variable.withString(draft.placeOfSupply),
      Variable.withInt(draft.grossPaise),
      Variable.withString(draft.fwdMode),
      Variable.withInt(draft.fwdRatePaise),
      Variable.withInt(draft.fwdTotalPaise),
      Variable.withInt(draft.frtPaise),
      Variable.withInt(draft.taxablePaise),
      Variable.withString(draft.taxType),
      Variable.withInt(draft.gstBps),
      Variable.withInt(draft.cgstPaise),
      Variable.withInt(draft.sgstPaise),
      Variable.withInt(draft.igstPaise),
      Variable.withInt(draft.netPaise),
      Variable.withString(draft.packingNote),
      Variable.withString(draft.enclosures),
      Variable.withString(draft.paymentTerms),
      Variable.withString(draft.referenceNoDate),
      Variable.withString(draft.dispatchedThrough),
      Variable.withString(draft.destination),
      Variable.withString(draft.deliveryTerms),
      Variable.withString(draft.irn),
      Variable.withString(draft.ackNo),
      Variable.withString(draft.ackDate),
      Variable.withString(draft.signedQrCode),
      Variable.withString(draft.id),
    ],
  );
}
