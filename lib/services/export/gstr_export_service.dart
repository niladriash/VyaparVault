import 'dart:convert';
import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:excel/excel.dart';

import '../../core/utils/indian_currency.dart';
import '../../data/models/invoice_record.dart';

/// Input pair combining an invoice header with its line items for GSTR-1 export.
final class GstrInvoiceBundle {
  /// Creates a [GstrInvoiceBundle].
  const GstrInvoiceBundle({required this.invoice, required this.items});

  /// Invoice header record to export.
  final InvoiceRecord invoice;

  /// Line items belonging to [invoice].
  final List<InvoiceItemRecord> items;
}

final class _HsnAggregate {
  _HsnAggregate({
    required this.hsnCode,
    required this.description,
    required this.unit,
    required this.gstBps,
  });

  final String hsnCode;
  final String description;
  final String unit;
  final int gstBps;
  Decimal totalQty = Decimal.zero;
  int totalValuePaise = 0;
  int taxablePaise = 0;
  int igstPaise = 0;
  int cgstPaise = 0;
  int sgstPaise = 0;
}

/// Generates monthly GSTR-1 B2B & HSN Summary `.xlsx` workbooks via `excel`.
///
/// All aggregations use exact `int` paise and [Decimal]; conversion to
/// `DoubleCellValue` happens exclusively at final XLSX cell serialization.
abstract final class GstrExportService {
  /// Builds `.xlsx` bytes containing `B2B` and `HSN` sheets for [bundles].
  static Uint8List buildMonthlyWorkbook(List<GstrInvoiceBundle> bundles) {
    final Excel excel = Excel.createExcel();
    final String defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';

    final Sheet b2b = excel['B2B'];
    final Sheet hsnSheet = excel['HSN'];
    if (defaultSheet != 'B2B' && defaultSheet != 'HSN') {
      excel.delete(defaultSheet);
    }

    b2b.appendRow(<CellValue>[
      TextCellValue('GSTIN/UIN of Recipient'),
      TextCellValue('Receiver Name'),
      TextCellValue('Invoice Number'),
      TextCellValue('Invoice Date'),
      TextCellValue('Invoice Value'),
      TextCellValue('Place Of Supply'),
      TextCellValue('Tax Type'),
      TextCellValue('Rate (%)'),
      TextCellValue('Taxable Value'),
      TextCellValue('IGST Amount'),
      TextCellValue('CGST Amount'),
      TextCellValue('SGST Amount'),
    ]);

    final Map<String, _HsnAggregate> hsnAgg = <String, _HsnAggregate>{};

    for (final GstrInvoiceBundle bundle in bundles) {
      final InvoiceRecord inv = bundle.invoice;
      final Map<String, Object?> receiver = _decodeJson(
        inv.receiverSnapshotJson,
      );
      final String receiverGstin = (receiver['gstin'] as String?) ?? '';
      final String receiverName = (receiver['name'] as String?) ?? '';

      b2b.appendRow(<CellValue>[
        TextCellValue(receiverGstin),
        TextCellValue(receiverName),
        TextCellValue(inv.invNo),
        TextCellValue(inv.invDate),
        DoubleCellValue(_paiseToNumeric(inv.netPaise)),
        TextCellValue(inv.placeOfSupply),
        TextCellValue(inv.taxType),
        DoubleCellValue(_paiseToNumeric(inv.gstBps)),
        DoubleCellValue(_paiseToNumeric(inv.taxablePaise)),
        DoubleCellValue(_paiseToNumeric(inv.igstPaise)),
        DoubleCellValue(_paiseToNumeric(inv.cgstPaise)),
        DoubleCellValue(_paiseToNumeric(inv.sgstPaise)),
      ]);

      final int totalItemPaise = bundle.items.fold<int>(
        0,
        (int sum, InvoiceItemRecord item) => sum + item.amountPaise,
      );

      for (final InvoiceItemRecord item in bundle.items) {
        final String key =
            '${item.hsnCode.trim()}|${item.unit.trim().toUpperCase()}|${inv.gstBps}';
        final _HsnAggregate agg = hsnAgg.putIfAbsent(
          key,
          () => _HsnAggregate(
            hsnCode: item.hsnCode.trim(),
            description: item.description.trim().split('\n').first,
            unit: item.unit.trim().toUpperCase(),
            gstBps: inv.gstBps,
          ),
        );
        agg.totalQty += Decimal.tryParse(item.qtyDecimal) ?? Decimal.zero;

        // Allocate invoice taxable/tax proportionally using exact BigInt math.
        final BigInt denom = totalItemPaise > 0
            ? BigInt.from(totalItemPaise)
            : BigInt.from(bundle.items.isEmpty ? 1 : bundle.items.length);
        final BigInt weight = totalItemPaise > 0
            ? BigInt.from(item.amountPaise)
            : BigInt.one;

        agg
          ..taxablePaise += IndianCurrency.roundRatioHalfUp(
            BigInt.from(inv.taxablePaise) * weight,
            denom,
          )
          ..totalValuePaise += IndianCurrency.roundRatioHalfUp(
            BigInt.from(inv.netPaise) * weight,
            denom,
          )
          ..igstPaise += IndianCurrency.roundRatioHalfUp(
            BigInt.from(inv.igstPaise) * weight,
            denom,
          )
          ..cgstPaise += IndianCurrency.roundRatioHalfUp(
            BigInt.from(inv.cgstPaise) * weight,
            denom,
          )
          ..sgstPaise += IndianCurrency.roundRatioHalfUp(
            BigInt.from(inv.sgstPaise) * weight,
            denom,
          );
      }
    }

    hsnSheet.appendRow(<CellValue>[
      TextCellValue('HSN'),
      TextCellValue('Description'),
      TextCellValue('UQC'),
      TextCellValue('Total Quantity'),
      TextCellValue('Total Value'),
      TextCellValue('Taxable Value'),
      TextCellValue('Rate (%)'),
      TextCellValue('IGST Amount'),
      TextCellValue('CGST Amount'),
      TextCellValue('SGST Amount'),
    ]);

    final List<String> sortedKeys = hsnAgg.keys.toList()..sort();
    for (final String key in sortedKeys) {
      final _HsnAggregate agg = hsnAgg[key]!;
      hsnSheet.appendRow(<CellValue>[
        TextCellValue(agg.hsnCode),
        TextCellValue(agg.description),
        TextCellValue(agg.unit),
        TextCellValue(agg.totalQty.toString()),
        DoubleCellValue(_paiseToNumeric(agg.totalValuePaise)),
        DoubleCellValue(_paiseToNumeric(agg.taxablePaise)),
        DoubleCellValue(_paiseToNumeric(agg.gstBps)),
        DoubleCellValue(_paiseToNumeric(agg.igstPaise)),
        DoubleCellValue(_paiseToNumeric(agg.cgstPaise)),
        DoubleCellValue(_paiseToNumeric(agg.sgstPaise)),
      ]);
    }

    final List<int>? encoded = excel.encode();
    if (encoded == null) {
      throw StateError('Failed to encode GSTR-1 XLSX workbook.');
    }
    return Uint8List.fromList(encoded);
  }

  static double _paiseToNumeric(int paise) =>
      double.parse(IndianCurrency.paiseToDecimal(paise).toString());

  static Map<String, Object?> _decodeJson(String raw) {
    final Object? decoded = jsonDecode(raw);
    if (decoded is Map<String, Object?>) {
      return decoded;
    }
    return const <String, Object?>{};
  }
}
