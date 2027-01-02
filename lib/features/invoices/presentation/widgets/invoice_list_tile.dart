import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/date_format_utils.dart';
import '../../../../core/utils/indian_currency.dart';
import '../../../../data/models/company_record.dart';
import '../../../../data/models/invoice_record.dart';
import '../../application/invoice_actions.dart';
import '../../application/invoice_filter_logic.dart';

/// Card row displaying one invoice summary with its action buttons.
class InvoiceListTile extends ConsumerWidget {
  /// Creates an [InvoiceListTile].
  const InvoiceListTile({
    super.key,
    required this.company,
    required this.invoice,
    required this.einvoiceEnabled,
  });

  /// Seller company owning [invoice].
  final CompanyRecord company;

  /// Invoice record summarized by this card.
  final InvoiceRecord invoice;

  /// Whether optional e-Invoice (`>₹5 Cr`) menu actions are shown.
  final bool einvoiceEnabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool isSigned = invoice.status == InvoiceStatus.signed;
    final String receiverName = InvoiceFilterLogic.partyField(
      invoice.receiverSnapshotJson,
      'name',
    );
    final String fy = InvoiceFilterLogic.fyOf(invoice);
    final String div = InvoiceFilterLogic.divisionOf(invoice);
    final String subtitle = <String>[
      if (receiverName.isNotEmpty) receiverName,
      if (div.isNotEmpty) div,
      DateFormatUtils.displayDdMmYyyy(invoice.invDate),
      if (fy.isNotEmpty) 'FY $fy',
      invoice.taxType,
      'Net: Rs. ${IndianCurrency.formatPaise(invoice.netPaise)}',
    ].join(' • ');

    return Card(
      child: ListTile(
        leading: Icon(
          isSigned ? Icons.verified_outlined : Icons.edit_document,
          color: isSigned ? colors.primary : colors.outline,
        ),
        title: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Tooltip(
              message: 'Click to copy invoice number',
              child: InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () => _copyInvoiceNo(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 1,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(invoice.invNo),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.content_copy_outlined,
                        size: 14,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Chip(
              label: Text(invoice.status.dbValue),
              visualDensity: VisualDensity.compact,
            ),
            if (invoice.hasIrn)
              ActionChip(
                avatar: Icon(
                  Icons.qr_code_2_outlined,
                  size: 14,
                  color: colors.primary,
                ),
                label: const Text('IRN'),
                tooltip: 'Click to copy IRN',
                visualDensity: VisualDensity.compact,
                onPressed: () async {
                  final String irn = invoice.irn.trim();
                  await Clipboard.setData(ClipboardData(text: irn));
                  if (!context.mounted) {
                    return;
                  }
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Copied IRN'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
              ),
          ],
        ),
        subtitle: Text(
          subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Wrap(
          spacing: 4,
          children: <Widget>[
            IconButton(
              tooltip: isSigned
                  ? 'Download PDF'
                  : 'Download PDF (Unsigned)',
              icon: const Icon(Icons.download_outlined),
              onPressed: () => InvoiceActions.downloadPdf(context, ref, invoice),
            ),
            IconButton(
              tooltip: 'Email Invoice',
              icon: const Icon(Icons.email_outlined),
              onPressed: () =>
                  InvoiceActions.emailInvoice(context, ref, company, invoice),
            ),
            IconButton(
              tooltip: 'Share on WhatsApp',
              icon: const Icon(Icons.chat_outlined),
              onPressed: () =>
                  InvoiceActions.shareWhatsApp(context, ref, company, invoice),
            ),
            IconButton(
              tooltip: 'Preview PDF',
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: () => InvoiceActions.preview(context, ref, invoice),
            ),
            if (!isSigned)
              IconButton(
                tooltip: 'Sign with eMudhra DSC (Optional)',
                icon: const Icon(Icons.draw_outlined),
                onPressed: () =>
                    InvoiceActions.signInvoice(context, ref, invoice),
              ),
            IconButton(
              tooltip: 'Duplicate as new draft',
              icon: const Icon(Icons.copy_outlined),
              onPressed: () => InvoiceActions.openBuilder(
                context,
                ref,
                company,
                duplicateFrom: invoice,
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Export NIC JSON (e-Invoice / e-Way Bill)',
              icon: const Icon(Icons.data_object_outlined),
              onSelected: (String choice) =>
                  InvoiceActions.exportNicJson(context, ref, invoice, choice),
              itemBuilder: (_) => <PopupMenuEntry<String>>[
                if (einvoiceEnabled)
                  const PopupMenuItem<String>(
                    value: 'einvoice',
                    child: Text('Export e-Invoice JSON (NIC v1.1)'),
                  ),
                const PopupMenuItem<String>(
                  value: 'eway',
                  child: Text('Export e-Way Bill JSON (NIC)'),
                ),
                if (einvoiceEnabled)
                  const PopupMenuItem<String>(
                    value: 'import_nic',
                    child: Text('Import NIC Signed JSON'),
                  ),
              ],
            ),
            IconButton(
              tooltip: isSigned ? 'View invoice' : 'Edit draft',
              icon: Icon(
                isSigned ? Icons.visibility_outlined : Icons.edit_outlined,
              ),
              onPressed: () => InvoiceActions.openBuilder(
                context,
                ref,
                company,
                existing: invoice,
              ),
            ),
            if (!isSigned)
              IconButton(
                tooltip: 'Delete draft',
                icon: Icon(Icons.delete_outline, color: colors.error),
                onPressed: () =>
                    InvoiceActions.confirmAndDeleteDraft(context, ref, invoice),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _copyInvoiceNo(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: invoice.invNo));
    if (!context.mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied ${invoice.invNo}'),
        duration: const Duration(seconds: 2),
      ),
    );
  }
}
