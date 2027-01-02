import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/date_format_utils.dart';
import '../../../core/utils/validators.dart';
import '../../../data/models/party_record.dart';
import '../../../services/dsc/dsc_provider.dart';
import '../../../services/pdf/pdf_letter_builder.dart';
import '../../invoices/presentation/invoice_preview_screen.dart';
import '../../workspace/application/workspace_providers.dart';

/// Party-picker, preview, export, and optional DSC-signing actions for Letters.
abstract final class LetterActions {
  /// Builds a sanitized PDF filename stem from [refNo] or today's date.
  static String fileStem(String refNo) {
    final String ref = refNo.trim();
    if (ref.isNotEmpty) {
      return Validators.sanitizeInvoiceFilename('Letter_$ref');
    }
    return Validators.sanitizeInvoiceFilename(
      'Letter_${DateFormatUtils.todayDdMmYyyy().replaceAll('/', '-')}',
    );
  }

  /// Opens a party picker dialog and returns a formatted recipient address block.
  static Future<String?> pickRecipientBlock(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final List<PartyRecord> parties = await ref.read(
      activePartiesProvider.future,
    );
    if (!context.mounted) return null;
    if (parties.isEmpty) {
      _snack(
        context,
        'No parties found yet. Add a party first or type manually.',
      );
      return null;
    }
    final PartyRecord? chosen = await showDialog<PartyRecord>(
      context: context,
      builder: (BuildContext ctx) => SimpleDialog(
        title: const Text('Select Recipient Party'),
        children: parties
            .map(
              (PartyRecord p) => SimpleDialogOption(
                onPressed: () => Navigator.of(ctx).pop(p),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(p.name, style: Theme.of(ctx).textTheme.bodyMedium),
                    Text(
                      '${p.stateName} (${p.stateCode})'
                      '${p.railwayDivision.isNotEmpty ? ' • ${p.railwayDivision}' : ''}',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            )
            .toList(growable: false),
      ),
    );
    if (chosen == null) return null;
    return <String>[
      chosen.name,
      if (chosen.address.trim().isNotEmpty) chosen.address.trim(),
      '${chosen.stateName} (${chosen.stateCode})',
      if (chosen.railwayDivision.trim().isNotEmpty)
        'Railway Division: ${chosen.railwayDivision.trim()}',
    ].join('\n');
  }

  /// Builds [input] and opens the in-app PDF preview screen.
  static Future<void> preview(
    BuildContext context, {
    required LetterDocumentInput input,
    required String refNo,
  }) async {
    final BuiltLetterPdf built = await PdfLetterBuilder.build(input);
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InvoicePreviewScreen(
          title: 'Letterhead Preview (${input.template.label})',
          pdfBytes: built.bytes,
          fileName: '${fileStem(refNo)}.pdf',
        ),
      ),
    );
  }

  /// Exports an unsigned letterhead PDF via the OS save dialog.
  static Future<void> downloadUnsigned(
    BuildContext context, {
    required LetterDocumentInput input,
    required String refNo,
  }) async {
    try {
      final BuiltLetterPdf built = await PdfLetterBuilder.build(input);
      final String fileName = '${fileStem(refNo)}.pdf';
      final Uri? saved = await FilePicker.saveFile(
        fileName: fileName,
        bytes: built.bytes,
        mimeType: 'application/pdf',
        dialogTitle: 'Download Letter PDF (Print, Sign & Stamp)',
      );
      if (saved != null && context.mounted) {
        _snack(context, 'Letter saved: $fileName');
      }
    } catch (e) {
      if (context.mounted) _snack(context, 'PDF export failed: $e');
    }
  }

  /// Signs [input] with an eMudhra USB DSC token (Windows) and saves the PDF.
  static Future<void> signAndDownloadDsc(
    BuildContext context,
    WidgetRef ref, {
    required LetterDocumentInput input,
    required String refNo,
  }) async {
    final DscProvider dsc = ref.read(dscProviderProvider);
    if (!dsc.isSupported) {
      _snack(
        context,
        'Hardware eMudhra DSC signing is only available on Windows. '
        'Use Download PDF to print, sign & stamp manually.',
      );
      return;
    }
    try {
      final List<DscCertificate> certs = await dsc.listCertificates();
      if (!context.mounted) return;
      if (certs.isEmpty) {
        _snack(
          context,
          'No valid signing certificate found. Insert eMudhra USB token.',
        );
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
      if (selected == null) return;

      final BuiltLetterPdf built = await PdfLetterBuilder.build(input);
      final Uint8List signedBytes = await PdfLetterBuilder.signWithDsc(
        built: built,
        dscProvider: dsc,
        certificate: selected,
        subject: input.subject,
      );
      final String fileName = '${fileStem(refNo)}_signed.pdf';
      final Uri? saved = await FilePicker.saveFile(
        fileName: fileName,
        bytes: signedBytes,
        mimeType: 'application/pdf',
        dialogTitle: 'Save Digitally Signed Letter PDF',
      );
      if (saved != null && context.mounted) {
        _snack(context, 'Signed letter saved: $fileName');
      }
    } catch (e) {
      if (context.mounted) _snack(context, 'DSC signing failed: $e');
    }
  }

  static void _snack(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}
