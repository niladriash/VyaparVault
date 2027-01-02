import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/validators.dart';
import '../../../data/models/company_record.dart';
import '../../../data/models/invoice_record.dart';
import '../../../data/repositories/invoice_repo.dart';
import '../../../services/export/einvoice_json_export_service.dart';
import '../../../services/export/eway_bill_json_export_service.dart';
import '../../../services/export/nic_export_validator.dart';
import '../../../services/export/nic_json_helpers.dart';
import '../../../services/export/nic_response_importer.dart';
import '../../workspace/application/workspace_providers.dart';
import '../presentation/nic_validation_dialog.dart';

/// NIC e-Invoice (`v1.1`) and e-Way Bill JSON export/import action handlers.
abstract final class InvoiceNicActions {
  /// Validates and exports NIC e-Invoice (`v1.1`) or e-Way Bill JSON for [invoice].
  static Future<void> exportNicJson(
    BuildContext context,
    WidgetRef ref,
    InvoiceRecord invoice,
    String choice,
  ) async {
    if (choice == 'import_nic') {
      final CompanyRecord? company = ref.read(activeCompanyProvider);
      if (company != null) {
        await importNicResponse(context, ref, company, targetInvoice: invoice);
      }
      return;
    }
    final InvoiceRepo? repo = ref.read(invoiceRepoProvider);
    if (repo == null) {
      return;
    }
    try {
      final List<InvoiceItemRecord> items = await repo.getItems(invoice.id);
      final List<InvoiceExportBundle> bundles = <InvoiceExportBundle>[
        InvoiceExportBundle(invoice: invoice, items: items),
      ];
      final bool isEinv = choice == 'einvoice';
      final String jsonText = isEinv
          ? EinvoiceJsonExportService.buildJson(bundles)
          : EwayBillJsonExportService.buildJson(bundles);
      final NicValidationResult validation = NicExportValidator.validate(
        bundles: bundles,
        exportedJson: jsonText,
        forEwayBill: !isEinv,
      );
      if (!context.mounted) {
        return;
      }
      final bool proceed = await showNicValidationDialog(
        context,
        result: validation,
      );
      if (!proceed || !context.mounted) {
        return;
      }
      final String stem = Validators.sanitizeInvoiceFilename(invoice.invNo);
      final String fileName = isEinv
          ? '${stem}_einvoice.json'
          : '${stem}_ewaybill.json';
      final Uri? saved = await FilePicker.saveFile(
        fileName: fileName,
        bytes: utf8.encode(jsonText),
        mimeType: 'application/json',
        dialogTitle: isEinv
            ? 'Export NIC e-Invoice JSON (v1.1)'
            : 'Export NIC e-Way Bill JSON',
      );
      if (saved != null && context.mounted) {
        _snack(
          context,
          isEinv
              ? 'Saved $fileName (upload at einvoice1.gst.gov.in).'
              : 'Saved $fileName (upload at ewaybillgst.gov.in).',
        );
      }
    } catch (e) {
      if (context.mounted) {
        _snack(context, 'JSON export failed: $e');
      }
    }
  }

  /// Imports NIC-IRP signed response JSON into the immutable metadata overlay.
  static Future<void> importNicResponse(
    BuildContext context,
    WidgetRef ref,
    CompanyRecord company, {
    InvoiceRecord? targetInvoice,
  }) async {
    final InvoiceRepo? repo = ref.read(invoiceRepoProvider);
    if (repo == null) {
      return;
    }
    try {
      final PlatformFile? file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const <String>['json'],
        dialogTitle: 'Select NIC Portal Signed JSON Response',
      );
      if (file == null || file.path == null || file.path!.isEmpty) {
        return;
      }
      final String raw = await File(file.path!).readAsString();
      final List<NicSignedResponse> responses =
          NicResponseImporter.parseResponses(raw);
      if (responses.isEmpty) {
        if (context.mounted) {
          _snack(context, 'No IRN or e-Way Bill records found in JSON file.');
        }
        return;
      }
      final List<InvoiceRecord> allInvoices = await repo.listByCompany(
        company.id,
      );
      int matched = 0;
      for (final NicSignedResponse r in responses) {
        InvoiceRecord? inv = targetInvoice;
        if (inv == null && r.docNo.isNotEmpty) {
          final String normTarget = NicJsonHelpers.normalizeDocNo(r.docNo);
          for (final InvoiceRecord candidate in allInvoices) {
            if (candidate.invNo.trim().toUpperCase() == r.docNo.toUpperCase() ||
                NicJsonHelpers.normalizeDocNo(candidate.invNo) == normTarget) {
              inv = candidate;
              break;
            }
          }
        }
        if (inv != null) {
          await repo.upsertEinvoiceMeta(
            invoiceId: inv.id,
            irn: r.irn,
            ackNo: r.ackNo,
            ackDate: r.ackDate,
            signedQrCode: r.signedQrCode,
            ewbNo: r.ewbNo,
            ewbDt: r.ewbDt,
            ewbValidTill: r.ewbValidTill,
          );
          matched++;
        }
      }
      ref.read(dataRevisionProvider.notifier).bump();
      if (context.mounted) {
        _snack(
          context,
          matched > 0
              ? 'Imported NIC signed metadata for $matched invoice(s).'
              : 'Parsed ${responses.length} record(s), but no matching invoice no. found.',
        );
      }
    } catch (e) {
      if (context.mounted) {
        _snack(context, 'Import failed: $e');
      }
    }
  }

  static void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
