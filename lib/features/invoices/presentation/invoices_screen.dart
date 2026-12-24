import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/utils/indian_currency.dart';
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
import '../../../services/pdf/pdf_export_service.dart';
import '../../../services/pdf/pdf_invoice_builder.dart';
import '../../../services/pdf/pdf_signer_service.dart';
import '../../workspace/application/workspace_providers.dart';
import 'invoice_builder_screen.dart';
import 'invoice_preview_screen.dart';

/// Lists invoices for the active company with Preview, Edit/View, Sign, and
/// Delete Draft actions.
class InvoicesScreen extends ConsumerWidget {
  /// Creates an [InvoicesScreen].
  const InvoicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final CompanyRecord? company = ref.watch(activeCompanyProvider);
    final AsyncValue<List<InvoiceRecord>> invoicesAsync = ref.watch(
      activeInvoicesProvider,
    );
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    if (company == null) {
      return const Center(
        child: Text('Add a company first to create GST invoices.'),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text('Invoices', style: theme.textTheme.headlineSmall),
              const Spacer(),
              FilledButton.icon(
                onPressed: () => _openBuilder(context, ref, company),
                icon: const Icon(Icons.add),
                label: const Text('New Invoice'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: invoicesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object err, _) =>
                  Center(child: Text('Failed to load invoices: $err')),
              data: (List<InvoiceRecord> invoices) {
                if (invoices.isEmpty) {
                  return const Center(child: Text('No invoices yet.'));
                }
                return ListView.separated(
                  itemCount: invoices.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (BuildContext context, int index) {
                    final InvoiceRecord inv = invoices[index];
                    final bool isSigned = inv.status == InvoiceStatus.signed;
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          isSigned
                              ? Icons.verified_outlined
                              : Icons.edit_document,
                          color: isSigned ? colors.primary : colors.outline,
                        ),
                        title: Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text(inv.invNo),
                            Chip(
                              label: Text(inv.status.dbValue),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        subtitle: Text(
                          '${inv.invDate} • ${inv.taxType} • '
                          'Net: Rs. ${IndianCurrency.formatPaise(inv.netPaise)}',
                        ),
                        trailing: Wrap(
                          spacing: 4,
                          children: <Widget>[
                            IconButton(
                              tooltip: isSigned
                                  ? 'Download PDF'
                                  : 'Download PDF (Unsigned)',
                              icon: const Icon(Icons.download_outlined),
                              onPressed: () => _downloadPdf(context, ref, inv),
                            ),
                            IconButton(
                              tooltip: 'Email Invoice',
                              icon: const Icon(Icons.email_outlined),
                              onPressed: () => _emailInvoice(
                                context,
                                ref,
                                company,
                                inv,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Share on WhatsApp',
                              icon: const Icon(Icons.chat_outlined),
                              onPressed: () => _shareWhatsApp(
                                context,
                                ref,
                                company,
                                inv,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Preview PDF',
                              icon: const Icon(Icons.picture_as_pdf_outlined),
                              onPressed: () => _preview(context, ref, inv),
                            ),
                            if (!isSigned)
                              IconButton(
                                tooltip: 'Sign with eMudhra DSC (Optional)',
                                icon: const Icon(Icons.draw_outlined),
                                onPressed: () => _signInvoice(context, ref, inv),
                              ),
                            IconButton(
                              tooltip: isSigned ? 'View invoice' : 'Edit draft',
                              icon: Icon(
                                isSigned
                                    ? Icons.visibility_outlined
                                    : Icons.edit_outlined,
                              ),
                              onPressed: () => _openBuilder(
                                context,
                                ref,
                                company,
                                existing: inv,
                              ),
                            ),
                            if (!isSigned)
                              IconButton(
                                tooltip: 'Delete draft',
                                icon: Icon(
                                  Icons.delete_outline,
                                  color: colors.error,
                                ),
                                onPressed: () => _deleteDraft(ref, inv.id),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openBuilder(
    BuildContext context,
    WidgetRef ref,
    CompanyRecord company, {
    InvoiceRecord? existing,
  }) async {
    final List<PartyRecord> parties =
        await ref.read(activePartiesProvider.future);
    final List<ProductRecord> products =
        await ref.read(activeProductsProvider.future);
    final InvoiceRepo? invoiceRepo = ref.read(invoiceRepoProvider);
    final List<InvoiceItemRecord> items = (existing == null || invoiceRepo == null)
        ? const <InvoiceItemRecord>[]
        : await invoiceRepo.getItems(existing.id);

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
          existingItems: items,
        ),
      ),
    );
  }

  Future<File> _materializeInvoicePdf(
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
    );
    final Directory tmpDir = await getTemporaryDirectory();
    final String safeStem = Validators.sanitizeInvoiceFilename(invoice.invNo);
    final File outFile = File(p.join(tmpDir.path, '$safeStem.pdf'));
    await outFile.writeAsBytes(built.bytes, flush: true);
    return outFile;
  }

  Future<void> _emailInvoice(
    BuildContext context,
    WidgetRef ref,
    CompanyRecord company,
    InvoiceRecord invoice,
  ) async {
    final List<PartyRecord> parties =
        await ref.read(activePartiesProvider.future);
    final String defaultEmail = parties
        .where((PartyRecord p) => p.id == invoice.receiverId)
        .map((PartyRecord p) => p.email)
        .firstOrNull ?? '';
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

  Future<void> _shareWhatsApp(
    BuildContext context,
    WidgetRef ref,
    CompanyRecord company,
    InvoiceRecord invoice,
  ) async {
    if (!Platform.isWindows) {
      _snack(context, 'WhatsApp desktop sharing is currently Windows-only.');
      return;
    }
    final List<PartyRecord> parties =
        await ref.read(activePartiesProvider.future);
    final String defaultPhone = parties
        .where((PartyRecord p) => p.id == invoice.receiverId)
        .map((PartyRecord p) => p.phone)
        .firstOrNull ?? '';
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

  Future<void> _downloadPdf(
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
        .downloadInvoicePdf(invoice: invoice, items: items);
    if (exported != null && context.mounted) {
      _snack(
        context,
        exported.isDigitallySigned
            ? 'Signed PDF saved: ${exported.fileName}'
            : 'Unsigned PDF saved: ${exported.fileName}',
      );
    }
  }

  Future<void> _preview(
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

  Future<void> _signInvoice(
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
    final Directory signedDir = Directory(p.join(supportDir.path, 'signed_pdfs'));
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
    );
    ref.read(dataRevisionProvider.notifier).bump();
    if (context.mounted) {
      _snack(context, 'Invoice ${invoice.invNo} signed and locked.');
    }
  }

  Future<void> _deleteDraft(WidgetRef ref, String invoiceId) async {
    final InvoiceRepo? repo = ref.read(invoiceRepoProvider);
    if (repo != null) {
      await repo.softDeleteDraft(invoiceId);
      ref.read(dataRevisionProvider.notifier).bump();
    }
  }

  static void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}
