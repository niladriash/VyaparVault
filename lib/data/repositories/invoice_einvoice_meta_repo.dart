import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../db/tables.dart';
import 'audit_repo.dart';

/// Persists NIC-IRP e-Invoice / e-Way Bill response metadata into the
/// dedicated `invoice_einvoice_meta` overlay table so `SIGNED` invoice rows
/// remain strictly immutable at the SQLite trigger level.
abstract final class InvoiceEinvoiceMetaRepo {
  /// Inserts or updates metadata for [invoiceId] and appends an audit record.
  static Future<void> upsert({
    required AppDatabase db,
    required AuditRepo auditRepo,
    required String invoiceId,
    required String irn,
    required String ackNo,
    required String ackDate,
    required String signedQrCode,
    String ewbNo = '',
    String ewbDt = '',
    String ewbValidTill = '',
    String authMode = 'PASSWORD',
  }) async {
    final int now = db.nowUtcMs();
    await db.customInsert(
      'INSERT INTO invoice_einvoice_meta ('
      'invoice_id, irn, ack_no, ack_date, signed_qr_code, '
      'ewb_no, ewb_dt, ewb_valid_till, updated_at_utc'
      ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(invoice_id) DO UPDATE SET '
      'irn = excluded.irn, '
      'ack_no = excluded.ack_no, '
      'ack_date = excluded.ack_date, '
      'signed_qr_code = excluded.signed_qr_code, '
      'ewb_no = excluded.ewb_no, '
      'ewb_dt = excluded.ewb_dt, '
      'ewb_valid_till = excluded.ewb_valid_till, '
      'updated_at_utc = excluded.updated_at_utc',
      variables: <Variable<Object>>[
        Variable.withString(invoiceId),
        Variable.withString(irn.trim()),
        Variable.withString(ackNo.trim()),
        Variable.withString(ackDate.trim()),
        Variable.withString(signedQrCode.trim()),
        Variable.withString(ewbNo.trim()),
        Variable.withString(ewbDt.trim()),
        Variable.withString(ewbValidTill.trim()),
        Variable.withInt(now),
      ],
    );
    await auditRepo.append(
      eventType: 'EINVOICE_IMPORTED',
      authMode: authMode,
      entityType: DbTables.invoices,
      entityId: invoiceId,
      meta: <String, Object?>{
        'has_irn': irn.trim().isNotEmpty,
        'has_ewb': ewbNo.trim().isNotEmpty,
      },
      createdUtc: now,
    );
  }
}
