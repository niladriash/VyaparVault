import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/indian_currency.dart';
import '../../../../data/models/invoice_record.dart';
import '../../application/einvoice_mode_provider.dart';
import '../../application/invoice_copies_provider.dart';
import '../../application/invoice_filter_logic.dart';
import '../../application/invoice_round_off_provider.dart';
import '../../application/invoice_watermark_provider.dart';

/// Filter controls, option toggles, and live totals bar for the Invoices screen.
class InvoicesFilterBar extends ConsumerWidget {
  /// Creates an [InvoicesFilterBar].
  const InvoicesFilterBar({
    super.key,
    required this.searchCtrl,
    required this.searchQuery,
    required this.fys,
    required this.effectiveFy,
    required this.divisions,
    required this.effectiveDivision,
    required this.sort,
    required this.statusFilter,
    required this.einvoiceFilter,
    required this.einvoiceEnabled,
    required this.filteredInvoices,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onFyChanged,
    required this.onDivisionChanged,
    required this.onSortChanged,
    required this.onStatusChanged,
    required this.onEinvoiceFilterChanged,
    required this.onEinvoiceModeChanged,
    required this.onClearAllFilters,
  });

  /// Controller for the invoice search text field.
  final TextEditingController searchCtrl;

  /// Current raw search query string.
  final String searchQuery;

  /// Distinct financial years available in the loaded invoice list.
  final List<String> fys;

  /// Active financial year filter, or `null` for all years.
  final String? effectiveFy;

  /// Distinct railway division codes available for filtering.
  final List<String> divisions;

  /// Active railway division filter, or `null` for all divisions.
  final String? effectiveDivision;

  /// Current sort order applied to the list.
  final InvoiceSort sort;

  /// Active invoice status filter (`DRAFT` / `SIGNED`), or `null` for all.
  final InvoiceStatus? statusFilter;

  /// Active e-Invoice IRN status filter.
  final EinvoiceFilter einvoiceFilter;

  /// Whether optional e-Invoice (`>₹5 Cr`) controls are visible.
  final bool einvoiceEnabled;

  /// Invoices matching the active filters, used for summary totals.
  final List<InvoiceRecord> filteredInvoices;

  /// Callback invoked when the search query changes.
  final ValueChanged<String> onSearchChanged;

  /// Callback invoked when the search input is cleared.
  final VoidCallback onClearSearch;

  /// Callback invoked when the financial year dropdown changes.
  final ValueChanged<String?> onFyChanged;

  /// Callback invoked when the railway division dropdown changes.
  final ValueChanged<String?> onDivisionChanged;

  /// Callback invoked when the sort dropdown changes.
  final ValueChanged<InvoiceSort> onSortChanged;

  /// Callback invoked when a status filter chip is selected.
  final ValueChanged<InvoiceStatus?> onStatusChanged;

  /// Callback invoked when an e-Invoice filter chip changes.
  final ValueChanged<EinvoiceFilter> onEinvoiceFilterChanged;

  /// Callback invoked after the e-Invoice mode toggle changes.
  final ValueChanged<bool> onEinvoiceModeChanged;

  /// Callback invoked to reset all active search and filter criteria.
  final VoidCallback onClearAllFilters;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool hasFilter =
        searchQuery.trim().isNotEmpty ||
        effectiveFy != null ||
        effectiveDivision != null ||
        statusFilter != null ||
        einvoiceFilter != EinvoiceFilter.all;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            SizedBox(
              width: 280,
              child: TextField(
                key: const Key('invoice_search_field'),
                controller: searchCtrl,
                onChanged: onSearchChanged,
                decoration: InputDecoration(
                  hintText: 'Search invoice no., party, GSTIN...',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: searchQuery.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close, size: 16),
                          onPressed: onClearSearch,
                        ),
                  isDense: true,
                ),
              ),
            ),
            SizedBox(
              width: 140,
              child: DropdownButtonFormField<String?>(
                key: const Key('invoice_fy_filter'),
                isExpanded: true,
                initialValue: effectiveFy,
                decoration: const InputDecoration(
                  labelText: 'Financial Year',
                  isDense: true,
                ),
                items: <DropdownMenuItem<String?>>[
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('All FY'),
                  ),
                  ...fys.map(
                    (String fy) => DropdownMenuItem<String?>(
                      value: fy,
                      child: Text('FY $fy'),
                    ),
                  ),
                ],
                onChanged: onFyChanged,
              ),
            ),
            SizedBox(
              width: 170,
              child: DropdownButtonFormField<String?>(
                key: const Key('invoice_division_filter'),
                isExpanded: true,
                initialValue: effectiveDivision,
                decoration: const InputDecoration(
                  labelText: 'Railway Division',
                  isDense: true,
                ),
                items: <DropdownMenuItem<String?>>[
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('All Divisions'),
                  ),
                  ...divisions.map(
                    (String div) => DropdownMenuItem<String?>(
                      value: div,
                      child: Text(
                        div == 'NONE' ? 'Non-Railway' : div,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: onDivisionChanged,
              ),
            ),
            SizedBox(
              width: 195,
              child: DropdownButtonFormField<InvoiceSort>(
                key: const Key('invoice_sort_dropdown'),
                isExpanded: true,
                initialValue: sort,
                decoration: const InputDecoration(
                  labelText: 'Sort By',
                  isDense: true,
                ),
                items: InvoiceSort.values
                    .map(
                      (InvoiceSort s) => DropdownMenuItem<InvoiceSort>(
                        value: s,
                        child: Text(s.label, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(growable: false),
                onChanged: (InvoiceSort? value) {
                  if (value != null) {
                    onSortChanged(value);
                  }
                },
              ),
            ),
            ChoiceChip(
              label: const Text('All'),
              selected: statusFilter == null,
              onSelected: (_) => onStatusChanged(null),
            ),
            ChoiceChip(
              label: const Text('Draft'),
              selected: statusFilter == InvoiceStatus.draft,
              onSelected: (_) => onStatusChanged(InvoiceStatus.draft),
            ),
            ChoiceChip(
              label: const Text('Signed'),
              selected: statusFilter == InvoiceStatus.signed,
              onSelected: (_) => onStatusChanged(InvoiceStatus.signed),
            ),
            if (einvoiceEnabled) ...<Widget>[
              ChoiceChip(
                key: const Key('einvoice_pending_chip'),
                label: const Text('IRN Pending'),
                selected: einvoiceFilter == EinvoiceFilter.pending,
                onSelected: (_) => onEinvoiceFilterChanged(
                  einvoiceFilter == EinvoiceFilter.pending
                      ? EinvoiceFilter.all
                      : EinvoiceFilter.pending,
                ),
              ),
              ChoiceChip(
                key: const Key('einvoice_generated_chip'),
                label: const Text('IRN Generated'),
                selected: einvoiceFilter == EinvoiceFilter.generated,
                onSelected: (_) => onEinvoiceFilterChanged(
                  einvoiceFilter == EinvoiceFilter.generated
                      ? EinvoiceFilter.all
                      : EinvoiceFilter.generated,
                ),
              ),
            ],
            SizedBox(
              width: 220,
              child: SwitchListTile(
                key: const Key('invoice_watermark_toggle'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: ref.watch(invoiceWatermarkProvider),
                onChanged: (bool v) => ref
                    .read(invoiceWatermarkProvider.notifier)
                    .setEnabled(v),
                title: const Text('Company Watermark'),
              ),
            ),
            SizedBox(
              width: 220,
              child: SwitchListTile(
                key: const Key('invoice_copies_toggle'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                value:
                    ref.watch(invoiceCopyModeProvider) ==
                    InvoiceCopyMode.triplicate,
                onChanged: (bool v) => ref
                    .read(invoiceCopyModeProvider.notifier)
                    .setTriplicate(v),
                title: const Text('All 3 Copies'),
              ),
            ),
            SizedBox(
              width: 220,
              child: SwitchListTile(
                key: const Key('invoice_round_off_toggle'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: ref.watch(invoiceRoundOffProvider),
                onChanged: (bool v) => ref
                    .read(invoiceRoundOffProvider.notifier)
                    .setEnabled(v),
                title: const Text('Round-Off to ₹1'),
              ),
            ),
            SizedBox(
              width: 220,
              child: SwitchListTile(
                key: const Key('einvoice_mode_toggle'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: einvoiceEnabled,
                onChanged: (bool v) {
                  ref.read(einvoiceModeProvider.notifier).setEnabled(v);
                  onEinvoiceModeChanged(v);
                },
                title: const Text('e-Invoice (>₹5 Cr)'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (filteredInvoices.isNotEmpty)
          Builder(
            builder: (BuildContext context) {
              int sumNet = 0;
              int sumTax = 0;
              for (final InvoiceRecord inv in filteredInvoices) {
                sumNet += inv.netPaise;
                sumTax += inv.igstPaise + inv.cgstPaise + inv.sgstPaise;
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${filteredInvoices.length} invoice${filteredInvoices.length == 1 ? '' : 's'}  •  '
                        'Net: ₹ ${IndianCurrency.formatPaise(sumNet)}  •  '
                        'GST: ₹ ${IndianCurrency.formatPaise(sumTax)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (hasFilter)
                      TextButton.icon(
                        onPressed: onClearAllFilters,
                        icon: const Icon(
                          Icons.filter_alt_off_outlined,
                          size: 16,
                        ),
                        label: const Text('Clear Filters'),
                      ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}
