import 'package:decimal/decimal.dart';

import '../../../../core/utils/indian_currency.dart';

/// Mutable form state representing one line item inside the Invoice Builder.
final class EditableInvoiceLine {
  /// Creates an [EditableInvoiceLine].
  EditableInvoiceLine({
    this.productId,
    this.isCustom = false,
    this.poNo = '',
    this.poDate = '',
    this.description = '',
    this.hsnCode = '',
    this.qtyText = '1',
    this.unit = 'NOS',
    this.rateText = '0.00',
    this.gstPctText = '',
  });

  /// Linked product master ID, or `null` for custom line items.
  String? productId;

  /// Whether this line is entered manually instead of selected from master.
  bool isCustom;

  /// Whether to save this custom line into the product master on draft save.
  bool saveToMaster = false;

  /// Counter incremented on product re-selection to force field key refresh.
  int selectionNonce = 0;

  /// Short product name used when formatting custom descriptions.
  String shortName = '';

  /// Optional specs or drawing alteration text for custom descriptions.
  String specs = '';

  /// Purchase order number for this line item.
  String poNo;

  /// Purchase order date (`DD/MM/YYYY`) for this line item.
  String poDate;

  /// Printed line description text.
  String description;

  /// HSN/SAC classification code.
  String hsnCode;

  /// Raw quantity input text parsed as an exact [Decimal].
  String qtyText;

  /// Unit of measurement code (e.g., `NOS`, `KG`).
  String unit;

  /// Raw unit rate input text in rupees.
  String rateText;

  /// Optional per-line GST percentage override text.
  String gstPctText;

  /// Combined display description (`Product Name - (Specs)` for custom lines).
  String get effectiveDescription {
    if (isCustom) {
      final String n = shortName.trim();
      final String s = specs.trim();
      if (n.isNotEmpty) {
        return s.isEmpty ? n : '$n - ($s)';
      }
    }
    return description.trim();
  }

  /// Parsed per-line GST rate in basis points, or `null` to inherit invoice rate.
  int? get lineGstBps {
    final String trimmed = gstPctText.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    try {
      return IndianCurrency.parseRupeesToPaise(trimmed).clamp(0, 10000);
    } catch (_) {
      return null;
    }
  }

  /// Formats separate PO No. and Purchase Order Date into the DB column value.
  String get combinedOrderNoDate {
    final String no = poNo.trim();
    final String dt = poDate.trim();
    if (no.isNotEmpty && dt.isNotEmpty) {
      return '$no DT. $dt';
    }
    if (dt.isNotEmpty) {
      return 'DT. $dt';
    }
    return no;
  }

  /// Splits stored `PO NO. DT. DD/MM/YYYY` into separate fields.
  static (String poNo, String poDate) splitOrderNoDate(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return ('', '');
    }
    final RegExpMatch? match = RegExp(
      r'^(.*?)\s*DT\.?\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (match != null) {
      return (match.group(1)!.trim(), match.group(2)!.trim());
    }
    return (trimmed, '');
  }

  /// Parsed quantity as exact [Decimal].
  Decimal get qtyDecimal => Decimal.tryParse(qtyText.trim()) ?? Decimal.zero;

  /// Parsed unit rate in exact integer paise.
  int get ratePaise {
    try {
      return IndianCurrency.parseRupeesToPaise(rateText);
    } catch (_) {
      return 0;
    }
  }
}
