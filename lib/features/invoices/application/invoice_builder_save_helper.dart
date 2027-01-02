import 'dart:convert';

import 'package:decimal/decimal.dart';

import '../../../core/utils/gst_calculator.dart';
import '../../../core/utils/indian_currency.dart';
import '../../../data/models/company_record.dart';
import '../../../data/models/invoice_record.dart';
import '../../../data/models/party_record.dart';
import '../../../data/models/product_record.dart';
import '../../../data/repositories/invoice_repo.dart';
import '../../../data/repositories/product_repo.dart';
import '../presentation/widgets/editable_invoice_line.dart';

/// Pure helpers and draft persistence orchestration for [InvoiceBuilderScreen].
abstract final class InvoiceBuilderSaveHelper {
  /// Parses a rupees string safely to exact integer paise (0 on blank/invalid).
  static int safePaise(String text) {
    try {
      return text.trim().isEmpty ? 0 : IndianCurrency.parseRupeesToPaise(text);
    } catch (_) {
      return 0;
    }
  }

  /// Computes live exact-paise GST totals for the current builder state.
  static GstCalculationResult calculateLive({
    required List<EditableInvoiceLine> lines,
    required String sellerStateCode,
    required String placeOfSupply,
    required String gstPctText,
    required FwdMode fwdMode,
    required String fwdRateText,
    required String frtText,
    required TaxType? taxTypeOverride,
  }) {
    final int gstBps = safePaise(gstPctText).clamp(0, 10000);
    return GstCalculator.calculate(
      GstCalculationInput(
        lines: lines
            .map(
              (EditableInvoiceLine l) => GstLineInput(
                quantity: l.qtyDecimal < Decimal.zero
                    ? Decimal.zero
                    : l.qtyDecimal,
                ratePaise: l.ratePaise < 0 ? 0 : l.ratePaise,
                gstBps: l.lineGstBps,
              ),
            )
            .toList(growable: false),
        sellerStateCode: sellerStateCode,
        placeOfSupplyStateCode: placeOfSupply,
        gstBps: gstBps,
        fwdMode: fwdMode,
        fwdRatePaise: safePaise(fwdRateText),
        frtPaise: safePaise(frtText),
        taxTypeOverride: taxTypeOverride,
      ),
    );
  }

  /// Resolves a party display snapshot (frozen JSON for `SIGNED` invoices).
  static Map<String, Object?>? resolvePartySnapshot({
    required bool isReadOnly,
    required String? partyId,
    required String? frozenJson,
    required List<PartyRecord> parties,
  }) {
    if (isReadOnly && frozenJson != null && frozenJson.trim().isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(frozenJson);
        if (decoded is Map<String, Object?>) {
          return decoded;
        }
      } catch (_) {
        // Fall through to master lookup if snapshot JSON is malformed.
      }
    }
    if (partyId == null) {
      return null;
    }
    for (final PartyRecord p in parties) {
      if (p.id == partyId) {
        return p.toInvoiceSnapshot();
      }
    }
    return null;
  }

  /// Persists any opted-in custom lines to Product Master, then saves/updates
  /// the draft invoice record atomically.
  static Future<InvoiceRecord> persistDraft({
    required CompanyRecord company,
    required InvoiceRepo invoiceRepo,
    required ProductRepo? productRepo,
    required InvoiceRecord? existing,
    required String receiverId,
    required String consigneeId,
    required String invDate,
    required String challanNo,
    required String challanDate,
    required String vehicleNo,
    required String supplyDt,
    required String placeOfSupply,
    required FwdMode fwdMode,
    required int fwdRatePaise,
    required GstCalculationResult calc,
    required String packingNote,
    required String enclosures,
    required String paymentTerms,
    required String referenceNoDate,
    required String dispatchedThrough,
    required String destination,
    required String deliveryTerms,
    required String irn,
    required String ackNo,
    required String ackDate,
    required String signedQrCode,
    required List<EditableInvoiceLine> lines,
  }) async {
    final List<InvoiceItemDraftInput> itemInputs = <InvoiceItemDraftInput>[];
    for (int i = 0; i < lines.length; i++) {
      final EditableInvoiceLine line = lines[i];
      String? prodId = line.isCustom ? null : line.productId;
      final String combinedDesc = line.effectiveDescription;
      if (line.isCustom && line.saveToMaster && productRepo != null) {
        final String shortName = line.shortName.trim().isNotEmpty
            ? line.shortName.trim()
            : combinedDesc.split('\n').first;
        final ProductRecord created = await productRepo.create(
          companyId: company.id,
          shortName: shortName,
          specs: line.specs.trim(),
          fullDescription: combinedDesc,
          hsnCode: line.hsnCode.trim(),
          defaultUnit: line.unit.trim().toUpperCase(),
          defaultRatePaise: line.ratePaise,
          defaultGstBps: calc.gstBps,
          defaultFwdPaise: fwdMode == FwdMode.perUnit ? fwdRatePaise : 0,
        );
        prodId = created.id;
        line.productId = prodId;
        line.saveToMaster = false;
      }
      itemInputs.add(
        InvoiceItemDraftInput(
          productId: prodId,
          orderNoDate: line.combinedOrderNoDate,
          description: combinedDesc,
          hsnCode: line.hsnCode.trim(),
          qtyDecimal: line.qtyDecimal.toString(),
          unit: line.unit.trim().toUpperCase(),
          ratePaise: line.ratePaise,
          amountPaise: calc.lineAmountsPaise[i],
          gstBps: line.lineGstBps,
        ),
      );
    }

    final String fwdModeDb = fwdMode == FwdMode.perUnit ? 'PER_UNIT' : 'FLAT';
    final String taxTypeDb = calc.effectiveTaxType == TaxType.igst
        ? 'IGST'
        : 'CGST_SGST';

    if (existing == null) {
      return invoiceRepo.createDraft(
        companyId: company.id,
        invDate: invDate,
        challanNo: challanNo,
        challanDate: challanDate,
        vehicleNo: vehicleNo,
        supplyDt: supplyDt,
        placeOfSupply: placeOfSupply,
        receiverId: receiverId,
        consigneeId: consigneeId,
        grossPaise: calc.grossPaise,
        fwdMode: fwdModeDb,
        fwdRatePaise: fwdRatePaise,
        fwdTotalPaise: calc.fwdTotalPaise,
        frtPaise: calc.frtPaise,
        taxablePaise: calc.taxablePaise,
        taxType: taxTypeDb,
        gstBps: calc.gstBps,
        cgstPaise: calc.cgstPaise,
        sgstPaise: calc.sgstPaise,
        igstPaise: calc.igstPaise,
        netPaise: calc.netPaise,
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
        items: itemInputs,
      );
    }

    return invoiceRepo.updateDraft(
      draft: InvoiceRecord(
        id: existing.id,
        updatedAtUtc: existing.updatedAtUtc,
        syncVersion: existing.syncVersion,
        originDeviceId: existing.originDeviceId,
        companyId: existing.companyId,
        invNo: existing.invNo,
        invDate: invDate,
        challanNo: challanNo,
        challanDate: challanDate,
        vehicleNo: vehicleNo,
        supplyDt: supplyDt,
        placeOfSupply: placeOfSupply,
        receiverId: existing.receiverId,
        receiverSnapshotJson: existing.receiverSnapshotJson,
        consigneeId: existing.consigneeId,
        consigneeSnapshotJson: existing.consigneeSnapshotJson,
        sellerSnapshotJson: existing.sellerSnapshotJson,
        grossPaise: calc.grossPaise,
        fwdMode: fwdModeDb,
        fwdRatePaise: fwdRatePaise,
        fwdTotalPaise: calc.fwdTotalPaise,
        frtPaise: calc.frtPaise,
        taxablePaise: calc.taxablePaise,
        taxType: taxTypeDb,
        gstBps: calc.gstBps,
        cgstPaise: calc.cgstPaise,
        sgstPaise: calc.sgstPaise,
        igstPaise: calc.igstPaise,
        netPaise: calc.netPaise,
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
        status: existing.status,
      ),
      items: itemInputs,
    );
  }

  /// Counts non-custom lines whose description differs from master [products].
  static int countMismatchedMasterLines(
    List<EditableInvoiceLine> lines,
    List<ProductRecord> products,
  ) {
    int count = 0;
    for (final EditableInvoiceLine line in lines) {
      if (line.isCustom || line.productId == null) continue;
      for (final ProductRecord p in products) {
        if (p.id == line.productId) {
          if (line.description.trim() != p.displayName.trim()) count++;
          break;
        }
      }
    }
    return count;
  }

  /// Resets mismatched non-custom [lines] to their master `Product Name - (Specs)`.
  ///
  /// Returns whether any line was modified.
  static bool resetLinesToMaster(
    List<EditableInvoiceLine> lines,
    List<ProductRecord> products,
  ) {
    bool changed = false;
    for (final EditableInvoiceLine line in lines) {
      if (line.isCustom || line.productId == null) continue;
      for (final ProductRecord p in products) {
        if (p.id == line.productId) {
          if (line.description.trim() != p.displayName.trim()) {
            line
              ..selectionNonce += 1
              ..shortName = p.shortName
              ..specs = p.specs
              ..description = p.displayName;
            changed = true;
          }
          break;
        }
      }
    }
    return changed;
  }
}
