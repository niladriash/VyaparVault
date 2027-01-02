import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../../core/utils/indian_currency.dart';
import '../../../data/models/invoice_record.dart';
import 'invoice_pdf_theme.dart';

/// Aggregated tax summary row grouped by `(HSN/SAC, effective GST bps)`.
final class HsnTaxRow {
  /// Creates an [HsnTaxRow].
  const HsnTaxRow({
    required this.hsn,
    required this.gstBps,
    required this.taxablePaise,
    required this.cgstPaise,
    required this.sgstPaise,
    required this.igstPaise,
  });

  final String hsn;
  final int gstBps;
  final int taxablePaise;
  final int cgstPaise;
  final int sgstPaise;
  final int igstPaise;
}

/// Exact `BigInt` integer-paise HSN/SAC tax summary builder and table drawer.
abstract final class InvoicePdfHsnSummary {
  /// Groups line items by `(HSN/SAC, gstBps)` and allocates charges & tax using
  /// exact integer paise so column totals match the invoice header exactly.
  static List<HsnTaxRow> build({
    required List<InvoiceItemRecord> items,
    required InvoiceRecord invoice,
  }) {
    if (items.isEmpty) {
      return const <HsnTaxRow>[];
    }
    final Map<(String, int), int> baseByKey = <(String, int), int>{};
    for (final InvoiceItemRecord item in items) {
      final String hsn = item.hsnCode.trim().isEmpty ? '—' : item.hsnCode.trim();
      final int rateBps = item.gstBps ?? invoice.gstBps;
      final (String, int) key = (hsn, rateBps);
      baseByKey[key] = (baseByKey[key] ?? 0) + item.amountPaise;
    }

    List<MapEntry<(String, int), int>> entries = baseByKey.entries.toList();
    if (entries.length > 4) {
      entries.sort(
        (MapEntry<(String, int), int> a, MapEntry<(String, int), int> b) =>
            b.value.compareTo(a.value),
      );
      final int othersBase = entries
          .skip(3)
          .fold<int>(0, (int s, MapEntry<(String, int), int> e) => s + e.value);
      entries = <MapEntry<(String, int), int>>[
        ...entries.take(3),
        MapEntry<(String, int), int>(('Others', invoice.gstBps), othersBase),
      ];
    }

    List<int> allocate(int totalTarget, List<int> weights) {
      final int n = weights.length;
      final int totalWeight = weights.fold<int>(0, (int s, int v) => s + v);
      if (n == 1 || totalWeight == 0) {
        return List<int>.generate(n, (int i) => i == n - 1 ? totalTarget : 0);
      }
      final BigInt targetBig = BigInt.from(totalTarget);
      final BigInt weightBig = BigInt.from(totalWeight);
      int allocated = 0;
      return List<int>.generate(n, (int i) {
        if (i == n - 1) {
          return totalTarget - allocated;
        }
        final int share =
            ((targetBig * BigInt.from(weights[i])) ~/ weightBig).toInt();
        allocated += share;
        return share;
      });
    }

    final List<int> baseWeights = entries
        .map((MapEntry<(String, int), int> e) => e.value)
        .toList(growable: false);
    final List<int> taxableShares = allocate(invoice.taxablePaise, baseWeights);

    final List<int> taxWeights = List<int>.generate(
      entries.length,
      (int i) => taxableShares[i] * entries[i].key.$2,
    );
    final List<int> cgstShares = allocate(invoice.cgstPaise, taxWeights);
    final List<int> sgstShares = allocate(invoice.sgstPaise, taxWeights);
    final List<int> igstShares = allocate(invoice.igstPaise, taxWeights);

    return List<HsnTaxRow>.generate(entries.length, (int i) {
      return HsnTaxRow(
        hsn: entries[i].key.$1,
        gstBps: entries[i].key.$2,
        taxablePaise: taxableShares[i],
        cgstPaise: cgstShares[i],
        sgstPaise: sgstShares[i],
        igstPaise: igstShares[i],
      );
    });
  }

  /// Draws the compact monochrome HSN/SAC summary table at [y].
  static void draw({
    required PdfGraphics g,
    required double y,
    required double width,
    required double headerH,
    required double rowH,
    required double totalH,
    required List<HsnTaxRow> rows,
    required InvoiceRecord invoice,
    required bool isIgst,
    required String stateTaxLabel,
    required InvoicePdfFonts fonts,
    required InvoicePdfPalette palette,
  }) {
    final double tableBottom = y + headerH + (rows.length * rowH) + totalH;
    g.drawRectangle(
      brush: palette.tintBrush,
      bounds: Rect.fromLTWH(0.5, y + 0.5, width - 1, headerH - 0.5),
    );
    g.drawRectangle(
      brush: palette.tintBrush,
      bounds: Rect.fromLTWH(
        0.5,
        tableBottom - totalH + 0.5,
        width - 1,
        totalH - 0.5,
      ),
    );

    final List<double> cols = isIgst
        ? <double>[
            width * 0.24,
            width * 0.22,
            width * 0.12,
            width * 0.20,
            width * 0.22,
          ]
        : <double>[
            width * 0.18,
            width * 0.18,
            width * 0.08,
            width * 0.13,
            width * 0.08,
            width * 0.13,
            width * 0.22,
          ];

    final List<String> headers = isIgst
        ? <String>[
            'HSN/SAC',
            'Taxable Value',
            'IGST %',
            'IGST Amount',
            'Total Tax Amount',
          ]
        : <String>[
            'HSN/SAC',
            'Taxable Value',
            'CGST\nRate',
            'CGST\nAmount',
            '$stateTaxLabel\nRate',
            '$stateTaxLabel\nAmount',
            'Total Tax\nAmount',
          ];

    double cx = 0;
    for (int c = 0; c < cols.length; c++) {
      g.drawString(
        headers[c],
        fonts.label,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(cx + 3, y + 1, cols[c] - 6, headerH - 2),
        format: PdfStringFormat(
          alignment: c == 0 ? PdfTextAlignment.left : PdfTextAlignment.right,
          lineAlignment: PdfVerticalAlignment.middle,
        ),
      );
      cx += cols[c];
      if (c < cols.length - 1) {
        g.drawLine(palette.hairPen, Offset(cx, y), Offset(cx, tableBottom));
      }
    }
    g.drawLine(palette.gridPen, Offset(0, y + headerH), Offset(width, y + headerH));

    for (int r = 0; r < rows.length; r++) {
      final HsnTaxRow row = rows[r];
      final double ry = y + headerH + (r * rowH);
      final int rowTotalTax = row.cgstPaise + row.sgstPaise + row.igstPaise;
      final String rowHalfPct = IndianCurrency.formatGstBps(row.gstBps ~/ 2);
      final String rowFullPct = IndianCurrency.formatGstBps(row.gstBps);
      final List<String> vals = isIgst
          ? <String>[
              row.hsn,
              IndianCurrency.formatPaise(row.taxablePaise),
              '$rowFullPct%',
              IndianCurrency.formatPaise(row.igstPaise),
              IndianCurrency.formatPaise(rowTotalTax),
            ]
          : <String>[
              row.hsn,
              IndianCurrency.formatPaise(row.taxablePaise),
              '$rowHalfPct%',
              IndianCurrency.formatPaise(row.cgstPaise),
              '$rowHalfPct%',
              IndianCurrency.formatPaise(row.sgstPaise),
              IndianCurrency.formatPaise(rowTotalTax),
            ];
      double rx = 0;
      for (int c = 0; c < cols.length; c++) {
        g.drawString(
          vals[c],
          fonts.small,
          brush: c == 0 ? palette.blackBrush : palette.darkBrush,
          bounds: Rect.fromLTWH(rx + 3, ry, cols[c] - 6, rowH),
          format: PdfStringFormat(
            alignment: c == 0 ? PdfTextAlignment.left : PdfTextAlignment.right,
            lineAlignment: PdfVerticalAlignment.middle,
          ),
        );
        rx += cols[c];
      }
      if (r < rows.length - 1) {
        g.drawLine(
          palette.hairPen,
          Offset(0, ry + rowH),
          Offset(width, ry + rowH),
        );
      }
    }

    final double ty = tableBottom - totalH;
    g.drawLine(palette.gridPen, Offset(0, ty), Offset(width, ty));
    final int sumTax =
        invoice.cgstPaise + invoice.sgstPaise + invoice.igstPaise;
    final List<String> totalVals = isIgst
        ? <String>[
            'Total',
            IndianCurrency.formatPaise(invoice.taxablePaise),
            '',
            IndianCurrency.formatPaise(invoice.igstPaise),
            IndianCurrency.formatPaise(sumTax),
          ]
        : <String>[
            'Total',
            IndianCurrency.formatPaise(invoice.taxablePaise),
            '',
            IndianCurrency.formatPaise(invoice.cgstPaise),
            '',
            IndianCurrency.formatPaise(invoice.sgstPaise),
            IndianCurrency.formatPaise(sumTax),
          ];
    double tx = 0;
    for (int c = 0; c < cols.length; c++) {
      g.drawString(
        totalVals[c],
        fonts.smallBold,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(tx + 3, ty, cols[c] - 6, totalH),
        format: PdfStringFormat(
          alignment: c == 0 ? PdfTextAlignment.left : PdfTextAlignment.right,
          lineAlignment: PdfVerticalAlignment.middle,
        ),
      );
      tx += cols[c];
    }
  }
}
