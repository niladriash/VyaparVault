import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/indian_currency.dart';
import '../../../data/models/company_record.dart';
import '../../../data/models/product_record.dart';
import '../../../data/repositories/product_repo.dart';
import '../../workspace/application/workspace_providers.dart';
import 'product_form_dialog.dart';

/// Product catalog master management screen.
class ProductsScreen extends ConsumerStatefulWidget {
  /// Creates a [ProductsScreen].
  const ProductsScreen({super.key});

  @override
  ConsumerState<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends ConsumerState<ProductsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final CompanyRecord? activeCompany = ref.watch(activeCompanyProvider);
    final AsyncValue<List<ProductRecord>> productsAsync = ref.watch(
      activeProductsProvider,
    );
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    if (activeCompany == null) {
      return const Center(
        child: Text('Add a company first to manage Products.'),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: <Widget>[
              Text('Products', style: theme.textTheme.headlineSmall),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  SizedBox(
                    width: 240,
                    child: TextField(
                      controller: _searchCtrl,
                      decoration: InputDecoration(
                        hintText: 'Search name or HSN...',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _search.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                icon: const Icon(Icons.close, size: 16),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() => _search = '');
                                },
                              ),
                      ),
                      onChanged: (String v) => setState(() => _search = v),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => showDialog<bool>(
                      context: context,
                      builder: (_) =>
                          ProductFormDialog(activeCompany: activeCompany),
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('Add Product'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: productsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object err, _) =>
                  Center(child: Text('Failed to load products: $err')),
              data: (List<ProductRecord> products) {
                final String q = _search.trim().toLowerCase();
                final List<ProductRecord> filtered = products
                    .where((ProductRecord p) {
                      return q.isEmpty ||
                          p.shortName.toLowerCase().contains(q) ||
                          p.specs.toLowerCase().contains(q) ||
                          p.displayName.toLowerCase().contains(q) ||
                          p.hsnCode.toLowerCase().contains(q) ||
                          p.fullDescription.toLowerCase().contains(q);
                    })
                    .toList(growable: false);

                if (filtered.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Text('No matching products.'),
                        if (_search.trim().isNotEmpty) ...<Widget>[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _search = '');
                            },
                            icon: const Icon(
                              Icons.filter_alt_off_outlined,
                              size: 16,
                            ),
                            label: const Text('Clear Search'),
                          ),
                        ],
                      ],
                    ),
                  );
                }

                return ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (BuildContext context, int index) {
                    final ProductRecord product = filtered[index];
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          Icons.inventory_2_outlined,
                          color: colors.primary,
                        ),
                        title: Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text(product.displayName),
                            ActionChip(
                              avatar: const Icon(
                                Icons.content_copy_outlined,
                                size: 14,
                              ),
                              label: Text('HSN ${product.hsnCode}'),
                              tooltip: 'Copy HSN code',
                              visualDensity: VisualDensity.compact,
                              onPressed: () async {
                                final String hsn = product.hsnCode.trim();
                                await Clipboard.setData(
                                  ClipboardData(text: hsn),
                                );
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Copied HSN $hsn'),
                                      duration: const Duration(seconds: 2),
                                    ),
                                  );
                                }
                              },
                            ),
                            if (product.companyId == null)
                              const Chip(
                                label: Text('Shared'),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                        subtitle: Text(
                          <String>[
                            if (product.fullDescription.trim() !=
                                product.displayName.trim())
                              product.fullDescription.trim(),
                            'Rate: Rs. ${IndianCurrency.formatPaise(product.defaultRatePaise)} / ${product.defaultUnit} • '
                                'GST ${IndianCurrency.formatGstBps(product.defaultGstBps)}% • '
                                'FWD: Rs. ${IndianCurrency.formatPaise(product.defaultFwdPaise)}',
                          ].join('\n'),
                        ),
                        isThreeLine:
                            product.fullDescription.trim() !=
                            product.displayName.trim(),
                        trailing: Wrap(
                          spacing: 4,
                          children: <Widget>[
                            IconButton(
                              tooltip: 'Duplicate product',
                              icon: const Icon(Icons.copy_outlined),
                              onPressed: () => showDialog<bool>(
                                context: context,
                                builder: (_) => ProductFormDialog(
                                  activeCompany: activeCompany,
                                  initialCopy: product,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Edit product',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => showDialog<bool>(
                                context: context,
                                builder: (_) => ProductFormDialog(
                                  activeCompany: activeCompany,
                                  existing: product,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Delete product',
                              icon: Icon(
                                Icons.delete_outline,
                                color: colors.error,
                              ),
                              onPressed: () =>
                                  _confirmAndDelete(context, ref, product),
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

  Future<void> _confirmAndDelete(
    BuildContext context,
    WidgetRef ref,
    ProductRecord product,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Delete Product?'),
        content: Text(
          'Remove "${product.displayName}" from the catalog? '
          'Existing invoices are unaffected.',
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
    final ProductRepo? repo = ref.read(productRepoProvider);
    if (repo != null) {
      // Soft-delete preserves references from historical invoices.
      await repo.softDelete(product.id);
      ref.read(dataRevisionProvider.notifier).bump();
    }
  }
}
