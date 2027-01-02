import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/date_format_utils.dart';
import '../../../../core/utils/indian_currency.dart';
import '../../../../core/utils/validators.dart';
import '../../../../data/models/invoice_record.dart';
import '../../../../services/pdf/pdf_export_service.dart';
import '../../../../services/pdf/pdf_invoice_builder.dart';
import '../../application/invoice_copies_provider.dart';
import '../../application/invoice_round_off_provider.dart';
import '../../application/invoice_watermark_provider.dart';
import '../invoice_preview_screen.dart';
import 'editable_invoice_line.dart';

/// Builds initial editable line item models from persisted invoice items.
List<EditableInvoiceLine> seedEditableInvoiceLines({
  required List<InvoiceItemRecord> seedItems,
  required bool hasMasterProducts,
}) {
  if (seedItems.isEmpty) {
    return <EditableInvoiceLine>[
      EditableInvoiceLine(isCustom: !hasMasterProducts),
    ];
  }
  return seedItems.map((InvoiceItemRecord item) {
    final (String poNo, String poDate) = EditableInvoiceLine.splitOrderNoDate(
      item.orderNoDate,
    );
    return EditableInvoiceLine(
      productId: item.productId,
      isCustom: item.productId == null,
      poNo: poNo,
      poDate: poDate.isEmpty ? '' : DateFormatUtils.displayDdMmYyyy(poDate),
      description: item.description,
      hsnCode: item.hsnCode,
      qtyText: item.qtyDecimal,
      unit: item.unit,
      rateText: IndianCurrency.paiseToDecimal(item.ratePaise).toString(),
      gstPctText: item.gstBps == null
          ? ''
          : IndianCurrency.formatGstBps(item.gstBps!),
    );
  }).toList();
}

/// Opens the in-app PDF preview for an existing persisted [invoice].
Future<void> previewExistingInvoice(
  BuildContext context,
  WidgetRef ref, {
  required InvoiceRecord invoice,
  required List<InvoiceItemRecord> items,
}) async {
  final BuiltInvoicePdf built = await PdfInvoiceBuilder.build(
    invoice: invoice,
    items: items,
    includeWatermark: ref.read(invoiceWatermarkProvider),
    copyLabels: ref.read(invoiceCopyModeProvider).labels,
    roundOffToRupee: ref.read(invoiceRoundOffProvider),
  );
  if (!context.mounted) return;
  final String safeName = Validators.sanitizeInvoiceFilename(invoice.invNo);
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => InvoicePreviewScreen(
        title: 'Preview ${invoice.invNo}',
        pdfBytes: built.bytes,
        fileName: '$safeName.pdf',
      ),
    ),
  );
}

/// Exports the PDF for an existing persisted [invoice] via the OS save dialog.
Future<void> downloadExistingInvoice(
  BuildContext context,
  WidgetRef ref, {
  required InvoiceRecord invoice,
  required List<InvoiceItemRecord> items,
}) async {
  final PdfExportResult? exported = await PdfExportService().downloadInvoicePdf(
    invoice: invoice,
    items: items,
    includeWatermark: ref.read(invoiceWatermarkProvider),
    copyLabels: ref.read(invoiceCopyModeProvider).labels,
    roundOffToRupee: ref.read(invoiceRoundOffProvider),
  );
  if (exported != null && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          exported.isDigitallySigned
              ? 'Signed PDF saved: ${exported.fileName}'
              : 'Unsigned PDF saved: ${exported.fileName}',
        ),
      ),
    );
  }
}
