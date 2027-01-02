import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/date_format_utils.dart';
import '../../../../core/utils/indian_currency.dart';
import '../../../../data/models/product_record.dart';
import 'editable_invoice_line.dart';

/// Editor card for a single invoice line item (master or custom product).
class InvoiceLineItemCard extends StatelessWidget {
  /// Creates an [InvoiceLineItemCard].
  const InvoiceLineItemCard({
    super.key,
    required this.index,
    required this.line,
    required this.amountPaise,
    required this.products,
    required this.isReadOnly,
    required this.canRemove,
    required this.defaultGstHint,
    required this.onChanged,
    required this.onRemove,
    required this.onProductSelected,
  });

  final int index;
  final EditableInvoiceLine line;
  final int amountPaise;
  final List<ProductRecord> products;
  final bool isReadOnly;
  final bool canRemove;
  final String defaultGstHint;
  final VoidCallback onChanged;
  final VoidCallback onRemove;
  final ValueChanged<ProductRecord> onProductSelected;

  Future<void> _pickPoDate(BuildContext context) async {
    final DateTime initial =
        DateFormatUtils.tryParseDate(line.poDate) ?? DateTime.now();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && context.mounted) {
      line.poDate = DateFormatUtils.formatDdMmYyyy(picked);
      onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text('Item ${index + 1}'),
                  FilterChip(
                    label: const Text('Custom Item'),
                    selected: line.isCustom,
                    onSelected: isReadOnly
                        ? null
                        : (bool v) {
                            line.isCustom = v;
                            if (v) {
                              line.productId = null;
                            } else {
                              line.saveToMaster = false;
                            }
                            onChanged();
                          },
                  ),
                  if (line.isCustom && !isReadOnly)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Checkbox(
                          value: line.saveToMaster,
                          onChanged: (bool? v) {
                            line.saveToMaster = v ?? false;
                            onChanged();
                          },
                        ),
                        const Text('Save to Product Master'),
                      ],
                    ),
                  Text(
                    'Amount: Rs. ${IndianCurrency.formatPaise(amountPaise)}',
                  ),
                  if (!isReadOnly && canRemove)
                    IconButton(
                      tooltip: 'Remove line',
                      icon: Icon(Icons.close, color: colors.error),
                      onPressed: onRemove,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (!line.isCustom)
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: products.any((p) => p.id == line.productId)
                      ? line.productId
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Select Product from Master',
                  ),
                  items: products
                      .map(
                        (ProductRecord p) => DropdownMenuItem<String>(
                          value: p.id,
                          child: Text(
                            '${p.displayName} (HSN ${p.hsnCode})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: isReadOnly
                      ? null
                      : (String? id) {
                          if (id == null) {
                            return;
                          }
                          final ProductRecord prod = products.firstWhere(
                            (ProductRecord p) => p.id == id,
                          );
                          onProductSelected(prod);
                        },
                ),
              const SizedBox(height: 8),
              if (line.isCustom) ...<Widget>[
                TextFormField(
                  key: ValueKey<String>('cname_${index}_${line.isCustom}'),
                  initialValue: line.shortName.isNotEmpty
                      ? line.shortName
                      : line.description,
                  enabled: !isReadOnly,
                  decoration: const InputDecoration(
                    labelText: 'Product Name *',
                  ),
                  onChanged: (String v) {
                    line.shortName = v;
                    line.description = line.effectiveDescription;
                  },
                ),
                const SizedBox(height: 8),
                TextFormField(
                  key: ValueKey<String>('cspecs_${index}_${line.isCustom}'),
                  initialValue: line.specs,
                  enabled: !isReadOnly,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Specs / Drawing Alteration (optional)',
                    helperText: 'Shown on invoices as: Product Name - (Specs)',
                  ),
                  onChanged: (String v) {
                    line.specs = v;
                    line.description = line.effectiveDescription;
                  },
                ),
              ] else
                TextFormField(
                  key: ValueKey<String>('desc_${index}_${line.productId}'),
                  initialValue: line.description,
                  enabled: !isReadOnly,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Description'),
                  onChanged: (String v) => line.description = v,
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: <Widget>[
                  SizedBox(
                    width: 170,
                    child: TextFormField(
                      initialValue: line.poNo,
                      enabled: !isReadOnly,
                      decoration: const InputDecoration(
                        labelText: 'PO / Order No.',
                      ),
                      onChanged: (String v) => line.poNo = v,
                    ),
                  ),
                  SizedBox(
                    width: 175,
                    child: TextFormField(
                      key: ValueKey<String>('podate_${index}_${line.poDate}'),
                      initialValue: line.poDate,
                      enabled: !isReadOnly,
                      readOnly: true,
                      onTap: isReadOnly ? null : () => _pickPoDate(context),
                      decoration: InputDecoration(
                        labelText: 'PO Date',
                        hintText: 'DD/MM/YYYY',
                        suffixIcon: isReadOnly
                            ? null
                            : IconButton(
                                tooltip: 'Pick PO Date',
                                icon: const Icon(
                                  Icons.calendar_today_outlined,
                                  size: 16,
                                ),
                                onPressed: () => _pickPoDate(context),
                              ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 100,
                    child: TextFormField(
                      key: ValueKey<String>('hsn_${index}_${line.productId}'),
                      initialValue: line.hsnCode,
                      enabled: !isReadOnly,
                      decoration: const InputDecoration(labelText: 'HSN'),
                      onChanged: (String v) => line.hsnCode = v,
                    ),
                  ),
                  SizedBox(
                    width: 100,
                    child: TextFormField(
                      initialValue: line.qtyText,
                      enabled: !isReadOnly,
                      decoration: const InputDecoration(labelText: 'Qty'),
                      onChanged: (String v) {
                        line.qtyText = v;
                        onChanged();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: TextFormField(
                      key: ValueKey<String>('unit_${index}_${line.productId}'),
                      initialValue: line.unit,
                      enabled: !isReadOnly,
                      decoration: const InputDecoration(labelText: 'Unit'),
                      onChanged: (String v) => line.unit = v,
                    ),
                  ),
                  SizedBox(
                    width: 120,
                    child: TextFormField(
                      key: ValueKey<String>('rate_${index}_${line.productId}'),
                      initialValue: line.rateText,
                      enabled: !isReadOnly,
                      decoration: const InputDecoration(
                        labelText: 'Rate (Rs.)',
                      ),
                      onChanged: (String v) {
                        line.rateText = v;
                        onChanged();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: TextFormField(
                      key: ValueKey<String>('gst_${index}_${line.productId}'),
                      initialValue: line.gstPctText,
                      enabled: !isReadOnly,
                      decoration: InputDecoration(
                        labelText: 'GST %',
                        hintText: defaultGstHint.isEmpty ? '18' : defaultGstHint,
                      ),
                      onChanged: (String v) {
                        line.gstPctText = v;
                        onChanged();
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
