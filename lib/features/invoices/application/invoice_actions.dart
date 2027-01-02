import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/utils/validators.dart';
import '../../../data/models/company_record.dart';
import '../../../data/models/invoice_record.dart';
import '../../../data/models/party_record.dart';
import '../../../data/models/product_record.dart';
import '../../../data/repositories/invoice_repo.dart';
import '../../../services/dispatch/email_service.dart';
import '../../../services/dispatch/share_provider.dart';
import '../../../services/dispatch/whatsapp_service.dart';
import '../../../services/dispatch/windows_share_provider.dart';
import '../../../services/dsc/dsc_provider.dart';
import '../../../services/export/einvoice_json_export_service.dart';
import '../../../services/export/eway_bill_json_export_service.dart';
import '../../../services/export/nic_export_validator.dart';
import '../../../services/export/nic_json_helpers.dart';
import '../../../services/export/nic_response_importer.dart';
import '../../../services/pdf/pdf_export_service.dart';
import '../../../services/pdf/pdf_invoice_builder.dart';
import '../../../services/pdf/pdf_signer_service.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/invoice_copies_provider.dart';
import '../application/invoice_round_off_provider.dart';
import '../application/invoice_watermark_provider.dart';
import '../presentation/invoice_builder_screen.dart';
import '../presentation/invoice_preview_screen.dart';
import '../presentation/nic_validation_dialog.dart';

/// Stateless user-action handlers invoked from the Invoices list screen.
abstract final class InvoiceActions {
  /// Opens [InvoiceBuilderScreen] for creating, editing, viewing, or duplicating.
  static Future<void> openBuilder(
    BuildContext context,
    WidgetRef ref,
    CompanyRecord company, {
    InvoiceRecord? existing,
    InvoiceRecord? duplicateFrom,
  }) async {
    final List<PartyRecord> parties = await ref.read(
      activePartiesProvider.future,
    );
    final List<ProductRecord> products = await ref.read(
      activeProductsProvider.future,
    );
    final InvoiceRepo? invoiceRepo = ref.read(invoiceRepoProvider);
    final InvoiceRecord? source = existing ?? duplicateFrom;
    final List<InvoiceItemRecord> items =
        (source == null || invoiceRepo == null)
        ? const <InvoiceItemRecord>[]
        : await invoiceRepo.getItems(source.id);

    if (!context.mounted) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<InvoiceRecord>(
        builder: (_) => InvoiceBuilderScreen(
          company: company,
          parties: parties,
          products: products,
          existing: existing,
          existingItems: existing == null
              ? const <InvoiceItemRecord>[]
              : items,
          duplicateFrom: duplicateFrom,
          duplicateFromItems: duplicateFrom == null
              ? const <InvoiceItemRecord>[]
              : items,
        ),
      ),
    );
  }

  static Future<File> _materializeInvoicePdf(
    WidgetRef ref,
    InvoiceRecord invoice,
  ) async {
    if (invoice.status == InvoiceStatus.signed &&
        invoice.signedPdfPath != null &&
        invoice.signedPdfPath!.isNotEmpty) {
      final File existing = File(invoice.signedPdfPath!);
      if (existing.existsSync()) {
        return existing;
      }
    }
    final InvoiceRepo repo = ref.read(invoiceRepoProvider)!;
    final List<InvoiceItemRecord> items = await repo.getItems(invoice.id);
    final BuiltInvoicePdf built = await PdfInvoiceBuilder.build(
      invoice: invoice,
      items: items,
      includeWatermark: ref.read(invoiceWatermarkProvider),
      copyLabels: ref.read(invoiceCopyModeProvider).labels,
      roundOffToRupee: ref.read(invoiceRoundOffProvider),
    );
    final Directory tmpDir = await getTemporaryDirectory();
    final String safeStem = Validators.sanitizeInvoiceFilename(invoice.invNo);
    final File outFile = File(p.join(tmpDir.path, '$safeStem.pdf'));
    await outFile.writeAsBytes(built.bytes, flush: true);
    return outFile;
  }

  /// Sends [invoice] PDF over configured TLS SMTP.
  static Future<void> emailInvoice(
    BuildContext context,
    WidgetRef ref,
    CompanyRecord company,
    InvoiceRecord invoice,
  ) async {
    final List<PartyRecord> parties = await ref.read(
      activePartiesProvider.future,
    );
    final String defaultEmail =
        parties
            .where((PartyRecord p) => p.id == invoice.receiverId)
            .map((PartyRecord p) => p.email)
            .firstOrNull ??
        '';
    if (!context.mounted) {
      return;
    }
    final String? recipient = await _promptInput(
      context,
      title: 'Email Invoice ${invoice.invNo}',
      label: 'Recipient Email',
      initialValue: defaultEmail,
    );
    if (recipient == null || recipient.trim().isEmpty) {
      return;
    }
    try {
      final File pdfFile = await _materializeInvoicePdf(ref, invoice);
      final EmailService service = EmailService(
        secretStore: ref.read(smtpSecretStoreProvider),
      );
      await service.sendInvoiceEmail(
        company: company,
        invoice: invoice,
        recipientEmail: recipient,
        pdfFile: pdfFile,
      );
      if (context.mounted) {
        _snack(context, 'Invoice sent to $recipient.');
      }
    } catch (e) {
      if (context.mounted) {
        _snack(context, 'Email dispatch failed: $e');
      }
    }
  }

  /// Stages [invoice] PDF on the Windows clipboard (`CF_HDROP`) and opens `wa.me`.
  static Future<void> shareWhatsApp(
    BuildContext context,
    WidgetRef ref,
    CompanyRecord company,
    InvoiceRecord invoice,
  ) async {
    if (!Platform.isWindows) {
      _snack(context, 'WhatsApp desktop sharing is currently Windows-only.');
      return;
    }
    final List<PartyRecord> parties = await ref.read(
      activePartiesProvider.future,
    );
    final String defaultPhone =
        parties
            .where((PartyRecord p) => p.id == invoice.receiverId)
            .map((PartyRecord p) => p.phone)
            .firstOrNull ??
        '';
    if (!context.mounted) {
      return;
    }
    final String? phone = await _promptInput(
      context,
      title: 'Share ${invoice.invNo} on WhatsApp',
      label: 'Recipient Mobile (10-digit Indian number)',
      initialValue: defaultPhone,
    );
    if (phone == null || phone.trim().isEmpty) {
      return;
    }
    final File pdfFile = await _materializeInvoicePdf(ref, invoice);
    final WhatsAppService wa = WhatsAppService(
      shareProvider: WindowsShareProvider(),
    );
    final ShareResult result = await wa.shareInvoice(
      company: company,
      invoice: invoice,
      pdfPath: pdfFile.path,
      recipientPhone: phone,
    );
    if (context.mounted && result.message != null) {
      _snack(context, result.message!);
    }
  }

  /// Downloads signed or unsigned PDF for [invoice].
  static Future<void> downloadPdf(
    BuildContext context,
    WidgetRef ref,
    InvoiceRecord invoice,
  ) async {
    final InvoiceRepo? repo = ref.read(invoiceRepoProvider);
    if (repo == null) {
      return;
    }
    final List<InvoiceItemRecord> items = await repo.getItems(invoice.id);
    final PdfExportResult? exported = await PdfExportService()
        .downloadInvoicePdf(
          invoice: invoice,
          items: items,
          includeWatermark: ref.read(invoiceWatermarkProvider),
          copyLabels: ref.read(invoiceCopyModeProvider).labels,
          roundOffToRupee: ref.read(invoiceRoundOffProvider),
        );
    if (exported != null && context.mounted) {
      _snack(
        context,
        exported.isDigitallySigned
            ? 'Signed PDF saved: ${exported.fileName}'
            : 'Unsigned PDF saved: ${exported.fileName}',
      );
    }
  }

  /// Opens an in-app PDF preview for [invoice].
  static Future<void> preview(
    BuildContext context,
    WidgetRef ref,
    InvoiceRecord invoice,
  ) async {
    final InvoiceRepo? repo = ref.read(invoiceRepoProvider);
    if (repo == null) {
      return;
    }
    final List<InvoiceItemRecord> items = await repo.getItems(invoice.id);
    final BuiltInvoicePdf built = await PdfInvoiceBuilder.build(
      invoice: invoice,
      items: items,
      includeWatermark: ref.read(invoiceWatermarkProvider),
      copyLabels: ref.read(invoiceCopyModeProvider).labels,
      roundOffToRupee: ref.read(invoiceRoundOffProvider),
    );
    if (!context.mounted) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InvoicePreviewScreen(
          title: 'Preview ${invoice.invNo}',
          pdfBytes: built.bytes,
          fileName: '${Validators.sanitizeInvoiceFilename(invoice.invNo)}.pdf',
        ),
      ),
    );
  }

  /// Signs a draft [invoice] using an attached eMudhra USB DSC token.
  static Future<void> signInvoice(
    BuildContext context,
    WidgetRef ref,
    InvoiceRecord invoice,
  ) async {
    final DscProvider dsc = ref.read(dscProviderProvider);
    final InvoiceRepo? repo = ref.read(invoiceRepoProvider);
    if (repo == null) {
      return;
    }
    if (!dsc.isSupported) {
      _snack(context, 'Hardware DSC signing is not available on this platform.');
      return;
    }
    final List<DscCertificate> certs = await dsc.listCertificates();
    if (!context.mounted) {
      return;
    }
    if (certs.isEmpty) {
      _snack(context, 'No valid signing certificate found. Insert USB token.');
      return;
    }
    final DscCertificate? selected = await showDialog<DscCertificate>(
      context: context,
      builder: (BuildContext ctx) => SimpleDialog(
        title: const Text('Select eMudhra Certificate'),
        children: certs
            .map(
              (DscCertificate c) => SimpleDialogOption(
                onPressed: () => Navigator.of(ctx).pop(c),
                child: Text(c.subjectCommonName),
              ),
            )
            .toList(growable: false),
      ),
    );
    if (selected == null) {
      return;
    }
    final List<InvoiceItemRecord> items = await repo.getItems(invoice.id);
    final Directory supportDir = await getApplicationSupportDirectory();
    final Directory signedDir = Directory(
      p.join(supportDir.path, 'signed_pdfs'),
    );
    final PdfSignerService signer = PdfSignerService(
      dscProvider: dsc,
      invoiceRepo: repo,
    );
    await signer.signAndCommit(
      invoice: invoice,
      items: items,
      certificate: selected,
      outputDir: signedDir,
      authMode: 'PASSWORD',
      includeWatermark: ref.read(invoiceWatermarkProvider),
      copyLabels: ref.read(invoiceCopyModeProvider).labels,
      roundOffToRupee: ref.read(invoiceRoundOffProvider),
    );
    ref.read(dataRevisionProvider.notifier).bump();
    if (context.mounted) {
      _snack(context, 'Invoice ${invoice.invNo} signed and locked.');
    }
  }

  /// Prompts and soft-deletes a `DRAFT` [invoice].
  static Future<void> confirmAndDeleteDraft(
    BuildContext context,
    WidgetRef ref,
    InvoiceRecord invoice,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Delete Draft Invoice?'),
        content: Text(
          'Draft ${invoice.invNo} will be removed. Signed invoices are never affected.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    final InvoiceRepo? repo = ref.read(invoiceRepoProvider);
    if (repo != null) {
      await repo.softDeleteDraft(invoice.id);
      ref.read(dataRevisionProvider.notifier).bump();
      if (context.mounted) {
        _snack(context, 'Draft ${invoice.invNo} deleted.');
      }
    }
  }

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
        await importNicResponse(
          context,
          ref,
          company,
          targetInvoice: invoice,
        );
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

  static Future<String?> _promptInput(
    BuildContext context, {
    required String title,
    required String label,
    required String initialValue,
  }) async {
    final TextEditingController ctrl = TextEditingController(
      text: initialValue,
    );
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          decoration: InputDecoration(labelText: label),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return result;
  }

  static void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
