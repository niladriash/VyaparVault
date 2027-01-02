import 'package:material_ui/material_ui.dart';

import '../../../../data/models/product_record.dart';
import 'editable_invoice_line.dart';
import 'invoice_line_item_card.dart';

/// Card section rendering all editable line items in the Invoice Builder.
class InvoiceBuilderLinesCard extends StatelessWidget {
  /// Creates an [InvoiceBuilderLinesCard].
  const InvoiceBuilderLinesCard({
    required this.lines,
    required this.lineAmountsPaise,
    required this.products,
    required this.isReadOnly,
    required this.mismatchedCount,
    required this.defaultGstHint,
    required this.onResetAllToMaster,
    required this.onAddLine,
    required this.onChanged,
    required this.onRemoveLine,
    required this.onProductSelected,
    super.key,
  });

  /// Mutable invoice line item models.
  final List<EditableInvoiceLine> lines;

  /// Precomputed taxable amount in integer paise for each line.
  final List<int> lineAmountsPaise;

  /// Available master products for dropdown selection.
  final List<ProductRecord> products;

  /// Whether the invoice is finalized (`SIGNED`) and non-editable.
  final bool isReadOnly;

  /// Count of non-custom lines whose description differs from master data.
  final int mismatchedCount;

  /// Header GST rate percentage hint inherited by blank per-line GST fields.
  final String defaultGstHint;

  /// Resets all mismatched non-custom lines to master `Product Name - (Specs)`.
  final VoidCallback onResetAllToMaster;

  /// Appends a new blank line item.
  final VoidCallback onAddLine;

  /// Marks the builder dirty and refreshes live tax totals.
  final VoidCallback onChanged;

  /// Removes the line at the provided index.
  final ValueChanged<int> onRemoveLine;

  /// Applies a selected master [ProductRecord] to the line at index.
  final void Function(int index, ProductRecord product) onProductSelected;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text('Line Items', style: theme.textTheme.titleMedium),
                const Spacer(),
                if (mismatchedCount > 0)
                  TextButton.icon(
                    onPressed: onResetAllToMaster,
                    icon: const Icon(Icons.sync, size: 18),
                    label: Text('Reset $mismatchedCount to Master'),
                  ),
                if (!isReadOnly)
                  TextButton.icon(
                    onPressed: onAddLine,
                    icon: const Icon(Icons.add),
                    label: const Text('Add Line'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            for (int i = 0; i < lines.length; i++)
              InvoiceLineItemCard(
                index: i,
                line: lines[i],
                amountPaise: lineAmountsPaise[i],
                products: products,
                isReadOnly: isReadOnly,
                canRemove: lines.length > 1,
                defaultGstHint: defaultGstHint,
                onChanged: onChanged,
                onRemove: () => onRemoveLine(i),
                onProductSelected: (ProductRecord prod) =>
                    onProductSelected(i, prod),
              ),
          ],
        ),
      ),
    );
  }
}
