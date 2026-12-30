import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/utils/uuid_v7.dart';
import '../db/app_database.dart';
import '../db/tables.dart';
import '../models/audit_and_sync_records.dart';
import '../models/company_record.dart';
import '../models/invoice_record.dart';
import '../models/party_record.dart';
import 'audit_repo.dart';
import 'company_repo.dart';
import 'party_repo.dart';
import 'sync_outbox_repo.dart';

/// Input payload describing a single line item when saving a draft invoice.
final class InvoiceItemDraftInput {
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

  final String? productId;
  final String orderNoDate;
  final String description;
  final String hsnCode;
  final String qtyDecimal;
  final String unit;
  final int ratePaise;
  final int amountPaise;
  final int? gstBps;
}

/// Repository managing draft creation, frozen master snapshots, signing, and
/// strict immutability of `SIGNED` invoices.
class InvoiceRepo {
  /// Creates an [InvoiceRepo] wired with required peer repositories.
  InvoiceRepo({
    required this._db,
    required this._companyRepo,
    required this._partyRepo,
    required this._outboxRepo,
    required this._auditRepo,
  });

  final AppDatabase _db;
  final CompanyRepo _companyRepo;
  final PartyRepo _partyRepo;
  final SyncOutboxRepo _outboxRepo;
  final AuditRepo _auditRepo;

  /// Creates a `DRAFT` invoice with frozen seller, receiver, and consignee
  /// snapshots plus optional atomic FY invoice numbering.
  Future<InvoiceRecord> createDraft({
    String? id,
    required String companyId,
    String? explicitInvNo,
    String? financialYear,
    required String invDate,
    String challanNo = '',
    String challanDate = '',
    String vehicleNo = '',
    String supplyDt = '',
    required String placeOfSupply,
    required String receiverId,
    required String consigneeId,
    required int grossPaise,
    required String fwdMode,
    int fwdRatePaise = 0,
    int fwdTotalPaise = 0,
    int frtPaise = 0,
    required int taxablePaise,
    required String taxType,
    required int gstBps,
    int cgstPaise = 0,
    int sgstPaise = 0,
    int igstPaise = 0,
    required int netPaise,
    String packingNote = '',
    String enclosures = '',
    String paymentTerms = '',
    String referenceNoDate = '',
    String dispatchedThrough = '',
    String destination = '',
    String deliveryTerms = '',
    String irn = '',
    String ackNo = '',
    String ackDate = '',
    String signedQrCode = '',
    required List<InvoiceItemDraftInput> items,
  }) async {
    return _db.transaction(() async {
      final CompanyRecord? seller = await _companyRepo.getById(companyId);
      if (seller == null) {
        throw StateError('Seller company not found.');
      }
      final PartyRecord? receiver = await _partyRepo.getById(receiverId);
      if (receiver == null) {
        throw StateError('Receiver party not found.');
      }
      final PartyRecord? consignee = await _partyRepo.getById(consigneeId);
      if (consignee == null) {
        throw StateError('Consignee party not found.');
      }

      final String invNo;
      if (explicitInvNo != null && explicitInvNo.trim().isNotEmpty) {
        invNo = explicitInvNo.trim();
      } else {
        final String railwayDivision =
            consignee.railwayDivision.trim().isNotEmpty
            ? consignee.railwayDivision
            : receiver.railwayDivision;
        invNo = await _companyRepo.allocateNextInvoiceNumber(
          companyId: companyId,
          financialYear: financialYear ?? seller.currentFy,
          railwayDivision: railwayDivision,
        );
      }

      final String deviceId = await _db.getDeviceId();
      final int now = _db.nowUtcMs();
      final InvoiceRecord record = InvoiceRecord(
        id: id ?? UuidV7.generate(),
        updatedAtUtc: now,
        syncVersion: 1,
        originDeviceId: deviceId,
        companyId: companyId,
        invNo: invNo,
        invDate: invDate,
        challanNo: challanNo.trim().isEmpty ? invNo : challanNo.trim(),
        challanDate: challanDate,
        vehicleNo: vehicleNo,
        supplyDt: supplyDt,
        placeOfSupply: placeOfSupply,
        receiverId: receiverId,
        receiverSnapshotJson: jsonEncode(receiver.toInvoiceSnapshot()),
        consigneeId: consigneeId,
        consigneeSnapshotJson: jsonEncode(consignee.toInvoiceSnapshot()),
        sellerSnapshotJson: jsonEncode(seller.toInvoiceSnapshot()),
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
        irn: irn,
        ackNo: ackNo,
        ackDate: ackDate,
        signedQrCode: signedQrCode,
        status: InvoiceStatus.draft,
      );

      await _db.customInsert(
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

      final List<InvoiceItemRecord> savedItems = await _insertItems(
        invoiceId: record.id,
        originDeviceId: deviceId,
        timestamp: now,
        items: items,
      );

      await _outboxRepo.enqueue(
        entityType: DbTables.invoices,
        entityId: record.id,
        op: SyncOp.upsert,
        payload: <String, Object?>{
          ...record.toJson(),
          'items': savedItems
              .map((InvoiceItemRecord item) => item.toJson())
              .toList(growable: false),
        },
        createdUtc: now,
      );
      return record;
    });
  }

  /// Updates mutable fields and line items of a `DRAFT` invoice.
  ///
  /// Throws [StateError] if the invoice is missing or already `SIGNED`.
  Future<InvoiceRecord> updateDraft({
    required InvoiceRecord draft,
    required List<InvoiceItemDraftInput> items,
  }) async {
    return _db.transaction(() async {
      final InvoiceRecord? existing = await getById(draft.id);
      if (existing == null) {
        throw StateError('Invoice not found.');
      }
      if (existing.status == InvoiceStatus.signed) {
        throw StateError('Signed invoice immutable');
      }

      final int now = _db.nowUtcMs();
      final int nextVersion = existing.syncVersion + 1;
      await _db.customUpdate(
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
          Variable.withInt(now),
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

      await _db.customUpdate(
        'DELETE FROM invoice_items WHERE invoice_id = ?',
        variables: <Variable<Object>>[Variable.withString(draft.id)],
      );

      final List<InvoiceItemRecord> savedItems = await _insertItems(
        invoiceId: draft.id,
        originDeviceId: existing.originDeviceId,
        timestamp: now,
        items: items,
      );

      final InvoiceRecord updated = (await getById(draft.id))!;
      await _outboxRepo.enqueue(
        entityType: DbTables.invoices,
        entityId: updated.id,
        op: SyncOp.upsert,
        payload: <String, Object?>{
          ...updated.toJson(),
          'items': savedItems
              .map((InvoiceItemRecord item) => item.toJson())
              .toList(growable: false),
        },
        createdUtc: now,
      );
      return updated;
    });
  }

  /// Atomically marks a `DRAFT` invoice as `SIGNED`, inserts its
  /// `blob_manifest` record, appends an `audit_logs` entry, and enqueues the
  /// signed snapshot into `sync_outbox`.
  Future<InvoiceRecord> markSigned({
    required String invoiceId,
    required String signedPdfPath,
    required String signedPdfSha256,
    required String signerCn,
    required String authMode,
  }) async {
    return _db.transaction(() async {
      final InvoiceRecord? existing = await getById(invoiceId);
      if (existing == null) {
        throw StateError('Invoice not found.');
      }
      if (existing.status == InvoiceStatus.signed) {
        throw StateError('Signed invoice immutable');
      }

      final int now = _db.nowUtcMs();
      await _db.customUpdate(
        'UPDATE invoices SET '
        "status = 'SIGNED', signed_pdf_path = ?, signed_pdf_sha256 = ?, "
        'signed_at_utc = ?, signer_cn = ?, updated_at_utc = ?, sync_version = sync_version + 1 '
        "WHERE id = ? AND status = 'DRAFT'",
        variables: <Variable<Object>>[
          Variable.withString(signedPdfPath),
          Variable.withString(signedPdfSha256),
          Variable.withInt(now),
          Variable.withString(signerCn),
          Variable.withInt(now),
          Variable.withString(invoiceId),
        ],
      );

      await _db.customInsert(
        'INSERT INTO blob_manifest (id, invoice_id, file_sha256, local_path, remote_key, sync_status) '
        "VALUES (?, ?, ?, ?, NULL, 'LOCAL_ONLY')",
        variables: <Variable<Object>>[
          Variable.withString(UuidV7.generate()),
          Variable.withString(invoiceId),
          Variable.withString(signedPdfSha256),
          Variable.withString(signedPdfPath),
        ],
      );

      await _auditRepo.append(
        eventType: 'INVOICE_SIGNED',
        authMode: authMode,
        entityType: DbTables.invoices,
        entityId: invoiceId,
        meta: <String, Object?>{
          'inv_no': existing.invNo,
          'pdf_sha256': signedPdfSha256,
          'signer_cn': signerCn,
        },
        createdUtc: now,
      );

      final InvoiceRecord signed = (await getById(invoiceId))!;
      final List<InvoiceItemRecord> items = await getItems(invoiceId);
      await _outboxRepo.enqueue(
        entityType: DbTables.invoices,
        entityId: signed.id,
        op: SyncOp.upsert,
        payload: <String, Object?>{
          ...signed.toJson(),
          'items': items
              .map((InvoiceItemRecord item) => item.toJson())
              .toList(growable: false),
        },
        createdUtc: now,
      );
      return signed;
    });
  }

  /// Soft-deletes a `DRAFT` invoice. Rejects `SIGNED` invoices unconditionally.
  Future<void> softDeleteDraft(String invoiceId) async {
    await _db.transaction(() async {
      final InvoiceRecord? existing = await getById(invoiceId);
      if (existing == null) {
        throw StateError('Invoice not found.');
      }
      if (existing.status == InvoiceStatus.signed) {
        throw StateError('Signed invoice immutable');
      }
      final int now = _db.nowUtcMs();
      await _db.customUpdate(
        'UPDATE invoices SET deleted_at_utc = ?, updated_at_utc = ?, sync_version = sync_version + 1 '
        "WHERE id = ? AND status = 'DRAFT' AND deleted_at_utc IS NULL",
        variables: <Variable<Object>>[
          Variable.withInt(now),
          Variable.withInt(now),
          Variable.withString(invoiceId),
        ],
      );
      await _outboxRepo.enqueue(
        entityType: DbTables.invoices,
        entityId: invoiceId,
        op: SyncOp.delete,
        payload: <String, Object?>{'id': invoiceId, 'deleted_at_utc': now},
        createdUtc: now,
      );
    });
  }

  /// Attaches or updates NIC-IRP e-Invoice / e-Way Bill response metadata in
  /// the dedicated `invoice_einvoice_meta` overlay table so `SIGNED` invoice
  /// rows remain strictly immutable at the SQLite trigger level.
  Future<InvoiceRecord> upsertEinvoiceMeta({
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
    return _db.transaction(() async {
      final InvoiceRecord? existing = await getById(invoiceId);
      if (existing == null) {
        throw StateError('Invoice not found.');
      }
      final int now = _db.nowUtcMs();
      await _db.customInsert(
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
      await _auditRepo.append(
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
      return (await getById(invoiceId))!;
    });
  }

  /// Fetches an invoice by [id], overlaying `invoice_einvoice_meta` if present.
  Future<InvoiceRecord?> getById(
    String id, {
    bool includeDeleted = false,
  }) async {
    final String where = includeDeleted
        ? 'i.id = ?'
        : 'i.id = ? AND i.deleted_at_utc IS NULL';
    final List<QueryRow> rows = await _db.customSelect(
      'SELECT i.*, '
      'm.irn AS meta_irn, m.ack_no AS meta_ack_no, m.ack_date AS meta_ack_date, '
      'm.signed_qr_code AS meta_signed_qr_code, '
      'm.ewb_no AS meta_ewb_no, m.ewb_dt AS meta_ewb_dt, m.ewb_valid_till AS meta_ewb_valid_till '
      'FROM invoices i '
      'LEFT JOIN invoice_einvoice_meta m ON m.invoice_id = i.id '
      'WHERE $where LIMIT 1',
      variables: <Variable<Object>>[Variable.withString(id)],
    ).get();
    return rows.isEmpty ? null : _mapInvoiceRow(rows.first);
  }

  /// Lists active invoices for [companyId] sorted newest-first.
  Future<List<InvoiceRecord>> listByCompany(String companyId) async {
    final List<QueryRow> rows = await _db.customSelect(
      'SELECT i.*, '
      'm.irn AS meta_irn, m.ack_no AS meta_ack_no, m.ack_date AS meta_ack_date, '
      'm.signed_qr_code AS meta_signed_qr_code, '
      'm.ewb_no AS meta_ewb_no, m.ewb_dt AS meta_ewb_dt, m.ewb_valid_till AS meta_ewb_valid_till '
      'FROM invoices i '
      'LEFT JOIN invoice_einvoice_meta m ON m.invoice_id = i.id '
      'WHERE i.company_id = ? AND i.deleted_at_utc IS NULL '
      'ORDER BY i.updated_at_utc DESC, i.id DESC',
      variables: <Variable<Object>>[Variable.withString(companyId)],
    ).get();
    return rows.map(_mapInvoiceRow).toList(growable: false);
  }

  /// Lists line items for [invoiceId] ordered by `sl_no`.
  Future<List<InvoiceItemRecord>> getItems(String invoiceId) async {
    final List<QueryRow> rows = await _db.customSelect(
      'SELECT * FROM invoice_items WHERE invoice_id = ? AND deleted_at_utc IS NULL '
      'ORDER BY sl_no ASC',
      variables: <Variable<Object>>[Variable.withString(invoiceId)],
    ).get();
    return rows.map(_mapItemRow).toList(growable: false);
  }

  /// Fetches the `blob_manifest` record for a signed invoice, if present.
  Future<BlobManifestEntry?> getBlobManifest(String invoiceId) async {
    final List<QueryRow> rows = await _db.customSelect(
      'SELECT id, invoice_id, file_sha256, local_path, remote_key, sync_status '
      'FROM blob_manifest WHERE invoice_id = ? LIMIT 1',
      variables: <Variable<Object>>[Variable.withString(invoiceId)],
    ).get();
    if (rows.isEmpty) {
      return null;
    }
    final QueryRow row = rows.first;
    return BlobManifestEntry(
      id: row.read<String>('id'),
      invoiceId: row.read<String>('invoice_id'),
      fileSha256: row.read<String>('file_sha256'),
      localPath: row.read<String>('local_path'),
      remoteKey: row.readNullable<String>('remote_key'),
      syncStatus: row.read<String>('sync_status'),
    );
  }

  Future<List<InvoiceItemRecord>> _insertItems({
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
      await _db.customInsert(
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

  static InvoiceRecord _mapInvoiceRow(QueryRow row) => InvoiceRecord(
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

  static String _preferMeta(QueryRow row, String metaCol, String baseCol) {
    final String? meta = row.readNullable<String>(metaCol);
    if (meta != null && meta.trim().isNotEmpty) {
      return meta;
    }
    return row.read<String>(baseCol);
  }

  static InvoiceItemRecord _mapItemRow(QueryRow row) => InvoiceItemRecord(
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
}
