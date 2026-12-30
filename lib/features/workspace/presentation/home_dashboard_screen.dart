import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_brand.dart';
import '../../../core/utils/date_format_utils.dart';
import '../../../core/utils/indian_currency.dart';
import '../../../data/models/company_record.dart';
import '../../../data/models/invoice_record.dart';
import '../../../data/models/party_record.dart';
import '../../../data/models/product_record.dart';
import '../../../data/repositories/invoice_repo.dart';
import '../../../services/pdf/pdf_export_service.dart';
import '../../invoices/presentation/invoice_builder_screen.dart';
import '../../settings/presentation/user_guide_screen.dart';
import '../application/workspace_providers.dart';

/// Executive Home dashboard showing active company summary, KPI totals,
/// quick actions, onboarding checklist, and recent invoices.
class HomeDashboardScreen extends ConsumerWidget {
  /// Creates a [HomeDashboardScreen].
  const HomeDashboardScreen({required this.onNavigate, super.key});

  /// Switches the shell's active NavigationRail tab.
  final ValueChanged<int> onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final CompanyRecord? company = ref.watch(activeCompanyProvider);
    final List<InvoiceRecord> invoices =
        ref.watch(activeInvoicesProvider).value ?? const <InvoiceRecord>[];
    final List<PartyRecord> parties =
        ref.watch(activePartiesProvider).value ?? const <PartyRecord>[];
    final List<ProductRecord> products =
        ref.watch(activeProductsProvider).value ?? const <ProductRecord>[];

    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    if (company == null) {
      return _buildEmptyState(context, theme, colors);
    }

    int totalNetPaise = 0;
    int totalTaxPaise = 0;
    int fyInvoiceCount = 0;
    int draftCount = 0;
    int signedCount = 0;

    for (final InvoiceRecord inv in invoices) {
      if (inv.status == InvoiceStatus.signed) {
        signedCount++;
      } else {
        draftCount++;
      }
      final String? fy = DateFormatUtils.financialYearFromString(inv.invDate);
      if (fy == company.currentFy) {
        fyInvoiceCount++;
        totalNetPaise += inv.netPaise;
        totalTaxPaise += inv.igstPaise + inv.cgstPaise + inv.sgstPaise;
      }
    }

    final List<InvoiceRecord> recent = invoices.take(5).toList(growable: false);

    return ListView(
      padding: const EdgeInsets.all(24),
      children: <Widget>[
        _buildHeaderBanner(context, ref, theme, colors, company),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final int columns = constraints.maxWidth >= 900
                ? 4
                : constraints.maxWidth >= 560
                ? 2
                : 1;
            final double cardW =
                (constraints.maxWidth - ((columns - 1) * 14)) / columns;
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: <Widget>[
                _KpiCard(
                  width: cardW,
                  icon: Icons.receipt_long_outlined,
                  label: 'Total Invoices',
                  value: '${invoices.length}',
                  subtitle: '$signedCount signed • $draftCount draft',
                ),
                _KpiCard(
                  width: cardW,
                  icon: Icons.currency_rupee_outlined,
                  label: 'Total Billed',
                  value: '₹ ${IndianCurrency.formatPaise(totalNetPaise)}',
                  subtitle: 'FY ${company.currentFy}',
                ),
                _KpiCard(
                  width: cardW,
                  icon: Icons.account_balance_outlined,
                  label: 'Total GST',
                  value: '₹ ${IndianCurrency.formatPaise(totalTaxPaise)}',
                  subtitle: fyInvoiceCount == invoices.length
                      ? 'FY ${company.currentFy} • IGST + CGST + SGST'
                      : 'FY ${company.currentFy} ($fyInvoiceCount inv)',
                ),
                _KpiCard(
                  width: cardW,
                  icon: Icons.folder_copy_outlined,
                  label: 'Masters',
                  value: '${parties.length} / ${products.length}',
                  subtitle: 'Parties • Products',
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        _buildQuickActionsCard(context, theme, colors),
        const SizedBox(height: 20),
        if (parties.isEmpty || products.isEmpty || invoices.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: _buildChecklistCard(
              theme,
              colors,
              hasCompany: true,
              hasParties: parties.isNotEmpty,
              hasProducts: products.isNotEmpty,
              hasInvoices: invoices.isNotEmpty,
            ),
          ),
        _buildRecentInvoicesCard(context, ref, theme, colors, company, recent),
      ],
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    ThemeData theme,
    ColorScheme colors,
  ) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: <Widget>[
        Card(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Image.asset(
                      'assets/icon/app_icon.png',
                      width: 52,
                      height: 52,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Welcome to ${AppBrand.name}',
                            style: theme.textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            AppBrand.tagline,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  'Get started by creating your first seller company profile.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => onNavigate(2),
                  icon: const Icon(Icons.business_outlined),
                  label: const Text('Add First Company'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        _buildChecklistCard(
          theme,
          colors,
          hasCompany: false,
          hasParties: false,
          hasProducts: false,
          hasInvoices: false,
        ),
      ],
    );
  }

  Widget _buildHeaderBanner(
    BuildContext context,
    WidgetRef ref,
    ThemeData theme,
    ColorScheme colors,
    CompanyRecord company,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 12,
          children: <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.business_outlined,
                    size: 28,
                    color: colors.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 14),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        company.name,
                        style: theme.textTheme.titleLarge,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'GSTIN: ${company.gstin}  •  FY ${company.currentFy}  •  '
                        '${company.stateCode} ${company.stateName}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            FilledButton.icon(
              onPressed: () => _openNewInvoice(context, ref, company),
              icon: const Icon(Icons.add),
              label: const Text('New Invoice'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActionsCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme colors,
  ) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: <Widget>[
        ActionChip(
          avatar: Icon(Icons.receipt_long_outlined, color: colors.primary),
          label: const Text('Invoices'),
          onPressed: () => onNavigate(1),
        ),
        ActionChip(
          avatar: Icon(Icons.people_outline, color: colors.primary),
          label: const Text('Parties'),
          onPressed: () => onNavigate(3),
        ),
        ActionChip(
          avatar: Icon(Icons.inventory_2_outlined, color: colors.primary),
          label: const Text('Products'),
          onPressed: () => onNavigate(4),
        ),
        ActionChip(
          avatar: Icon(Icons.mail_outline, color: colors.primary),
          label: const Text('Letters'),
          onPressed: () => onNavigate(5),
        ),
        ActionChip(
          avatar: Icon(Icons.table_view_outlined, color: colors.primary),
          label: const Text('Backup & GSTR-1'),
          onPressed: () => onNavigate(6),
        ),
        ActionChip(
          avatar: Icon(Icons.cloud_sync_outlined, color: colors.primary),
          label: const Text('Cloud Sync'),
          onPressed: () => onNavigate(7),
        ),
        ActionChip(
          avatar: Icon(Icons.menu_book_outlined, color: colors.primary),
          label: const Text('How to Use'),
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const UserGuideScreen()),
            );
          },
        ),
      ],
    );
  }

  Widget _buildChecklistCard(
    ThemeData theme,
    ColorScheme colors, {
    required bool hasCompany,
    required bool hasParties,
    required bool hasProducts,
    required bool hasInvoices,
  }) {
    Widget step(String title, bool done, VoidCallback onTap) => ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        done ? Icons.check_circle : Icons.radio_button_unchecked,
        color: done ? colors.primary : colors.outline,
      ),
      title: Text(title),
      trailing: done ? null : const Icon(Icons.arrow_forward_ios, size: 14),
      onTap: done ? null : onTap,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Quick Setup Checklist', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            step(
              '1. Add seller company profile & GSTIN',
              hasCompany,
              () => onNavigate(2),
            ),
            step(
              '2. Add Receiver & Consignee parties',
              hasParties,
              () => onNavigate(3),
            ),
            step(
              '3. Add Product catalog items (optional)',
              hasProducts,
              () => onNavigate(4),
            ),
            step(
              '4. Create your first GST Tax Invoice',
              hasInvoices,
              () => onNavigate(1),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentInvoicesCard(
    BuildContext context,
    WidgetRef ref,
    ThemeData theme,
    ColorScheme colors,
    CompanyRecord company,
    List<InvoiceRecord> recent,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text('Recent Invoices', style: theme.textTheme.titleMedium),
                const Spacer(),
                TextButton(
                  onPressed: () => onNavigate(1),
                  child: const Text('View all'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (recent.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'No invoices created yet for ${company.name}.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (final InvoiceRecord inv in recent)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    inv.status == InvoiceStatus.signed
                        ? Icons.verified_outlined
                        : Icons.edit_document,
                    color: inv.status == InvoiceStatus.signed
                        ? colors.primary
                        : colors.outline,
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
                    '${DateFormatUtils.displayDdMmYyyy(inv.invDate)} • ${inv.taxType}',
                  ),
                  trailing: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        '₹ ${IndianCurrency.formatPaise(inv.netPaise)}',
                        style: theme.textTheme.titleSmall,
                      ),
                      IconButton(
                        tooltip: 'Download PDF',
                        icon: const Icon(Icons.download_outlined),
                        onPressed: () => _downloadPdf(context, ref, inv),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Future<void> _openNewInvoice(
    BuildContext context,
    WidgetRef ref,
    CompanyRecord company,
  ) async {
    final List<PartyRecord> parties =
        await ref.read(activePartiesProvider.future);
    final List<ProductRecord> products =
        await ref.read(activeProductsProvider.future);
    if (!context.mounted) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<InvoiceRecord>(
        builder: (_) => InvoiceBuilderScreen(
          company: company,
          parties: parties,
          products: products,
        ),
      ),
    );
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('PDF saved: ${exported.fileName}')),
      );
    }
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.width,
    required this.icon,
    required this.label,
    required this.value,
    required this.subtitle,
  });

  final double width;
  final IconData icon;
  final String label;
  final String value;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return SizedBox(
      width: width,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(icon, size: 18, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                value,
                style: theme.textTheme.titleLarge,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
