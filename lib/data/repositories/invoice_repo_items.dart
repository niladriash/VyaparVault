import 'package:drift/drift.dart';

import '../../core/utils/uuid_v7.dart';
import '../db/app_database.dart';
import '../models/invoice_record.dart';

/// Input payload describing a single line item when saving a draft invoice.
final class InvoiceItemDraftInput {
  /// Creates an [InvoiceItemDraftInput].
  const InvoiceItemDraftInput({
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

  /// Optional linked product master identifier.
  final String? productId;

  /// Combined PO / order number and date text.
  final String orderNoDate;

  /// Line item description persisted on the invoice.
  final String description;

  /// HSN or SAC code.
  final String hsnCode;

  /// Exact decimal quantity string.
  final String qtyDecimal;

  /// Unit of measurement code (e.g., `'NOS'`).
  final String unit;

  /// Unit rate in integer paise.
  final int ratePaise;

  /// Line taxable amount in integer paise.
  final int amountPaise;

  /// Optional per-line GST rate in basis points.
  final int? gstBps;
}

/// Inserts serialized [items] for [invoiceId] using parameterized SQL bindings.
Future<List<InvoiceItemRecord>> insertInvoiceItems({
  required AppDatabase db,
  required String invoiceId,
  required String originDeviceId,
  required int timestamp,
  required List<InvoiceItemDraftInput> items,
}) async {
  final List<InvoiceItemRecord> saved = <InvoiceItemRecord>[];
  for (int i = 0; i < items.length; i++) {
    final InvoiceItemDraftInput item = items[i];
    final InvoiceItemRecord record = InvoiceItemRecord(
      id: UuidV7.generate(),
      updatedAtUtc: timestamp,
      syncVersion: 1,
      originDeviceId: originDeviceId,
      invoiceId: invoiceId,
      slNo: i + 1,
      productId: item.productId,
      orderNoDate: item.orderNoDate,
      description: item.description,
      hsnCode: item.hsnCode,
      qtyDecimal: item.qtyDecimal,
      unit: item.unit,
      ratePaise: item.ratePaise,
      amountPaise: item.amountPaise,
      gstBps: item.gstBps,
    );
    await db.customInsert(
      'INSERT INTO invoice_items ('
      'id, updated_at_utc, sync_version, origin_device_id, deleted_at_utc, '
      'invoice_id, sl_no, product_id, order_no_date, description, hsn_code, '
      'qty_decimal, unit, rate_paise, amount_paise, gst_bps'
      ') VALUES (?, ?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      variables: <Variable<Object>>[
        Variable.withString(record.id),
        Variable.withInt(record.updatedAtUtc),
        Variable.withInt(record.syncVersion),
        Variable.withString(record.originDeviceId),
        Variable.withString(record.invoiceId),
        Variable.withInt(record.slNo),
        Variable<String>(record.productId),
        Variable.withString(record.orderNoDate),
        Variable.withString(record.description),
        Variable.withString(record.hsnCode),
        Variable.withString(record.qtyDecimal),
        Variable.withString(record.unit),
        Variable.withInt(record.ratePaise),
        Variable.withInt(record.amountPaise),
        Variable<int>(record.gstBps),
      ],
    );
    saved.add(record);
  }
  return saved;
}
