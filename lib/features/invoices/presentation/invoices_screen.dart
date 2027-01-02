import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/models/company_record.dart';
import '../../../data/models/invoice_record.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/einvoice_mode_provider.dart';
import '../application/invoice_actions.dart';
import '../application/invoice_filter_logic.dart';
import 'widgets/invoice_list_tile.dart';
import 'widgets/invoices_filter_bar.dart';

/// Lists invoices for the active company with search, Financial Year filter,
/// status chips, sorting, Preview, Edit/View, optional DSC Sign, and Delete
/// Draft actions.
class InvoicesScreen extends ConsumerStatefulWidget {
  /// Creates an [InvoicesScreen].
  const InvoicesScreen({super.key});

  @override
  ConsumerState<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends ConsumerState<InvoicesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String? _selectedFy;
  String? _selectedDivision;
  InvoiceStatus? _statusFilter;
  EinvoiceFilter _einvoiceFilter = EinvoiceFilter.all;
  InvoiceSort _sort = InvoiceSort.dateDesc;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _clearAllFilters() {
    _searchCtrl.clear();
    setState(() {
      _searchQuery = '';
      _selectedFy = null;
      _selectedDivision = null;
      _statusFilter = null;
      _einvoiceFilter = EinvoiceFilter.all;
    });
  }

  @override
  Widget build(BuildContext context) {
    final CompanyRecord? company = ref.watch(activeCompanyProvider);
    final bool einvoiceEnabled = ref.watch(einvoiceModeProvider);
    final AsyncValue<List<InvoiceRecord>> invoicesAsync = ref.watch(
      activeInvoicesProvider,
    );
    final ThemeData theme = Theme.of(context);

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
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text('Invoices', style: theme.textTheme.headlineSmall),
              const SizedBox(width: 12),
              if (einvoiceEnabled)
                OutlinedButton.icon(
                  key: const Key('import_nic_json_btn'),
                  onPressed: () =>
                      InvoiceActions.importNicResponse(context, ref, company),
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: const Text('Import Signed JSON'),
                ),
              FilledButton.icon(
                onPressed: () =>
                    InvoiceActions.openBuilder(context, ref, company),
                icon: const Icon(Icons.add),
                label: const Text('New Invoice'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: invoicesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object err, _) =>
                  Center(child: Text('Failed to load invoices: $err')),
              data: (List<InvoiceRecord> allInvoices) {
                if (allInvoices.isEmpty) {
                  return const Center(child: Text('No invoices yet.'));
                }
                final List<String> fys = InvoiceFilterLogic.availableFys(
                  allInvoices,
                );
                final String? effectiveFy =
                    (_selectedFy != null && fys.contains(_selectedFy))
                    ? _selectedFy
                    : null;
                final List<String> divisions =
                    InvoiceFilterLogic.availableDivisions(allInvoices);
                final String? effectiveDivision =
                    (_selectedDivision != null &&
                        divisions.contains(_selectedDivision))
                    ? _selectedDivision
                    : null;
                final List<InvoiceRecord> invoices =
                    InvoiceFilterLogic.filterAndSort(
                      invoices: allInvoices,
                      searchQuery: _searchQuery,
                      selectedFy: effectiveFy,
                      selectedDivision: effectiveDivision,
                      statusFilter: _statusFilter,
                      einvoiceFilter: _einvoiceFilter,
                      sort: _sort,
                    );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    InvoicesFilterBar(
                      searchCtrl: _searchCtrl,
                      searchQuery: _searchQuery,
                      fys: fys,
                      effectiveFy: effectiveFy,
                      divisions: divisions,
                      effectiveDivision: effectiveDivision,
                      sort: _sort,
                      statusFilter: _statusFilter,
                      einvoiceFilter: _einvoiceFilter,
                      einvoiceEnabled: einvoiceEnabled,
                      filteredInvoices: invoices,
                      onSearchChanged: (String v) =>
                          setState(() => _searchQuery = v),
                      onClearSearch: () {
                        _searchCtrl.clear();
                        setState(() => _searchQuery = '');
                      },
                      onFyChanged: (String? value) =>
                          setState(() => _selectedFy = value),
                      onDivisionChanged: (String? value) =>
                          setState(() => _selectedDivision = value),
                      onSortChanged: (InvoiceSort value) =>
                          setState(() => _sort = value),
                      onStatusChanged: (InvoiceStatus? value) =>
                          setState(() => _statusFilter = value),
                      onEinvoiceFilterChanged: (EinvoiceFilter value) =>
                          setState(() => _einvoiceFilter = value),
                      onEinvoiceModeChanged: (bool enabled) {
                        if (!enabled &&
                            _einvoiceFilter != EinvoiceFilter.all) {
                          setState(() => _einvoiceFilter = EinvoiceFilter.all);
                        }
                      },
                      onClearAllFilters: _clearAllFilters,
                    ),
                    Expanded(
                      child: invoices.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const Text('No invoices match your filters.'),
                                  const SizedBox(height: 8),
                                  OutlinedButton.icon(
                                    onPressed: _clearAllFilters,
                                    icon: const Icon(
                                      Icons.filter_alt_off_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Clear Filters'),
                                  ),
                                ],
                              ),
                            )
                          : ListView.separated(
                              itemCount: invoices.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (BuildContext context, int index) =>
                                  InvoiceListTile(
                                    company: company,
                                    invoice: invoices[index],
                                    einvoiceEnabled: einvoiceEnabled,
                                  ),
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
