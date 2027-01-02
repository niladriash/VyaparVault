import 'dart:ui';

import 'package:decimal/decimal.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../../core/constants/indian_states.dart';
import '../../../core/utils/indian_currency.dart';
import '../../../core/utils/indian_words.dart';
import '../../../data/models/invoice_record.dart';
import 'invoice_pdf_theme.dart';

/// Draws Bands 4–7 (line items table, bank & totals, words, declaration & sig box).
abstract final class InvoicePdfItemsTotals {
  static const double _pad = InvoicePdfLayout.pad;

  /// Draws Band 4: line items table (hiding empty PO columns) and Total Qty row.
  static void drawItemsTable({
    required PdfGraphics g,
    required List<InvoiceItemRecord> items,
    required double band4Y,
    required double band5Y,
    required double width,
    required double headerH,
    required double totalRowH,
    required InvoicePdfFonts fonts,
    required InvoicePdfPalette palette,
  }) {
    final List<(String, String)> parsedPos = items
        .map(
          (InvoiceItemRecord it) =>
              InvoicePdfHelpers.splitOrderNoAndDate(it.orderNoDate),
        )
        .toList(growable: false);
    final bool showPoNo = parsedPos.any(
      ((String, String) p) => p.$1.trim().isNotEmpty,
    );
    final bool showPoDate = parsedPos.any(
      ((String, String) p) => p.$2.trim().isNotEmpty,
    );
    // Give hidden PO column width to DESCRIPTION so columns always sum to 100%.
    final double descFrac =
        0.240 + (showPoNo ? 0.0 : 0.140) + (showPoDate ? 0.0 : 0.090);

    final List<({String id, String label, double w, PdfTextAlignment align})>
    cols = <({String id, String label, double w, PdfTextAlignment align})>[
      (id: 'sl', label: 'SL', w: width * 0.045, align: PdfTextAlignment.center),
      if (showPoNo) (id: 'poNo', label: 'PO NO.', w: width * 0.140, align: PdfTextAlignment.left),
      if (showPoDate) (id: 'poDate', label: 'PO DATE', w: width * 0.090, align: PdfTextAlignment.center),
      (id: 'desc', label: 'DESCRIPTION', w: width * descFrac, align: PdfTextAlignment.left),
      (id: 'hsn', label: 'HSN', w: width * 0.065, align: PdfTextAlignment.center),
      (id: 'qty', label: 'QUANTITY', w: width * 0.125, align: PdfTextAlignment.center),
      (id: 'unit', label: 'UNIT', w: width * 0.065, align: PdfTextAlignment.center),
      (id: 'rate', label: 'RATE', w: width * 0.120, align: PdfTextAlignment.right),
      (id: 'amt', label: 'AMOUNT', w: width * 0.110, align: PdfTextAlignment.right),
    ];

    double cx = 0;
    for (int i = 0; i < cols.length; i++) {
      g.drawString(
        cols[i].label,
        fonts.section,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(cx + 5, band4Y + 2, cols[i].w - 10, headerH - 2),
        format: PdfStringFormat(
          alignment: cols[i].align,
          lineAlignment: PdfVerticalAlignment.middle,
        ),
      );
      cx += cols[i].w;
      if (i < cols.length - 1) {
        g.drawLine(palette.hairPen, Offset(cx, band4Y), Offset(cx, band5Y));
      }
    }
    g.drawLine(
      palette.rulePen,
      Offset(0, band4Y + headerH),
      Offset(width, band4Y + headerH),
    );

    final String? uniformUnit = _uniformUnit(items);
    final Decimal totalQty = uniformUnit == null
        ? Decimal.zero
        : items.fold<Decimal>(
            Decimal.zero,
            (Decimal sum, InvoiceItemRecord it) =>
                sum + (Decimal.tryParse(it.qtyDecimal) ?? Decimal.zero),
          );
    final double itemsBottomY = uniformUnit == null ? band5Y : band5Y - totalRowH;

    double rowY = band4Y + headerH + 7;
    for (int idx = 0; idx < items.length; idx++) {
      final InvoiceItemRecord item = items[idx];
      if (rowY > itemsBottomY - 24) {
        break;
      }
      final Decimal qtyDec = Decimal.tryParse(item.qtyDecimal) ?? Decimal.zero;
      final (String poNo, String poDate) = parsedPos[idx];
      final List<String> cells = <String>[
        item.slNo.toString().padLeft(2, '0'),
        if (showPoNo) InvoicePdfHelpers.orDash(poNo),
        if (showPoDate) InvoicePdfHelpers.orDash(poDate),
        InvoicePdfHelpers.formatDescription(item.description),
        item.hsnCode,
        '${item.qtyDecimal} ${item.unit}\n${IndianWords.formatQuantityWords(qtyDec, item.unit)}',
        '01 ${item.unit}',
        'RS.${IndianCurrency.formatPaise(item.ratePaise)}\n${IndianWords.formatRateWords(item.ratePaise)}',
        IndianCurrency.formatPaise(item.amountPaise),
      ];

      double maxRowHeight = 26;
      for (int c = 0; c < cols.length; c++) {
        final String id = cols[c].id;
        final PdfFont f = id == 'desc' || id == 'qty' || id == 'rate'
            ? fonts.small
            : fonts.body;
        final double measured = InvoicePdfHelpers.measureHeight(
          cells[c],
          f,
          cols[c].w - 8,
        );
        if (measured > maxRowHeight) {
          maxRowHeight = measured;
        }
      }

      double cellX = 0;
      for (int c = 0; c < cols.length; c++) {
        final String id = cols[c].id;
        final PdfFont f = id == 'amt'
            ? fonts.bodyBold
            : (id == 'desc' || id == 'qty' || id == 'rate'
                  ? fonts.small
                  : fonts.body);
        g.drawString(
          cells[c],
          f,
          brush: id == 'poNo' || id == 'poDate' || id == 'desc'
              ? palette.blackBrush
              : palette.darkBrush,
          bounds: Rect.fromLTWH(cellX + 4, rowY, cols[c].w - 8, band5Y - rowY - 4),
          format: PdfStringFormat(alignment: cols[c].align),
        );
        cellX += cols[c].w;
      }
      rowY += maxRowHeight + 9;
      if (idx < items.length - 1 && rowY < itemsBottomY - 6) {
        g.drawLine(
          palette.gridPen,
          Offset(0, rowY - 4),
          Offset(width, rowY - 4),
        );
      }
    }

    if (uniformUnit != null) {
      g.drawRectangle(
        brush: palette.tintBrush,
        bounds: Rect.fromLTWH(0.5, itemsBottomY + 0.5, width - 1, totalRowH - 0.5),
      );
      g.drawLine(
        palette.gridPen,
        Offset(0, itemsBottomY),
        Offset(width, itemsBottomY),
      );
      double xAcc = 0;
      double descLeft = 0;
      double descW = 0;
      double qtyLeft = 0;
      double qtyW = 0;
      for (final ({String id, String label, double w, PdfTextAlignment align})
          col in cols) {
        if (col.id == 'desc') {
          descLeft = xAcc;
          descW = col.w;
        } else if (col.id == 'qty') {
          qtyLeft = xAcc;
          qtyW = col.w;
        }
        xAcc += col.w;
      }
      g.drawString(
        'Total Qty',
        fonts.section,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(descLeft + 4, itemsBottomY, descW - 8, totalRowH),
        format: PdfStringFormat(
          alignment: PdfTextAlignment.right,
          lineAlignment: PdfVerticalAlignment.middle,
        ),
      );
      g.drawString(
        '$totalQty $uniformUnit',
        fonts.bodyBold,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(qtyLeft + 4, itemsBottomY, qtyW - 8, totalRowH),
        format: PdfStringFormat(
          alignment: PdfTextAlignment.center,
          lineAlignment: PdfVerticalAlignment.middle,
        ),
      );
    }

    g.drawLine(palette.rulePen, Offset(0, band5Y), Offset(width, band5Y));
  }

  /// Draws Band 5 (bank details + tax totals) and returns the final net paise.
  static int drawBankAndTotals({
    required PdfGraphics g,
    required InvoiceRecord invoice,
    required List<InvoiceItemRecord> items,
    required Map<String, Object?> seller,
    required String sellerName,
    required String sellerPan,
    required double band5Y,
    required double band6Y,
    required double width,
    required bool roundOffToRupee,
    required InvoicePdfFonts fonts,
    required InvoicePdfPalette palette,
  }) {
    final double halfW = width / 2;
    final double partyInnerW = halfW - (_pad * 2);
    g.drawLine(palette.gridPen, Offset(halfW, band5Y), Offset(halfW, band6Y));
    g.drawString(
      'BANK DETAILS',
      fonts.section,
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(_pad, band5Y + 7, partyInnerW, 11),
    );
    g.drawLine(
      palette.hairPen,
      Offset(_pad, band5Y + 18),
      Offset(halfW - _pad, band5Y + 18),
    );

    final String holderName = InvoicePdfHelpers.str(
      seller,
      'account_holder_name',
    ).trim();
    final List<(String, String)> bankRows = <(String, String)>[
      ('A/c Holder', holderName.isNotEmpty ? holderName : sellerName),
      ('Bank Name', InvoicePdfHelpers.str(seller, 'bank_name')),
      ('Branch', InvoicePdfHelpers.str(seller, 'branch_name')),
      ('Account No.', InvoicePdfHelpers.str(seller, 'account_no')),
      ('IFSC Code', InvoicePdfHelpers.str(seller, 'ifsc')),
      ('MICR Code', InvoicePdfHelpers.str(seller, 'micr')),
      ('PAN No.', sellerPan),
    ];
    for (int i = 0; i < bankRows.length; i++) {
      final double ry = band5Y + 23 + (i * 14.5);
      g.drawString(
        bankRows[i].$1,
        fonts.smallBold,
        brush: palette.mutedBrush,
        bounds: Rect.fromLTWH(_pad, ry, 54, 12.5),
      );
      g.drawString(
        ': ${InvoicePdfHelpers.orDash(bankRows[i].$2)}',
        fonts.bodyBold,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(_pad + 54, ry, partyInnerW - 54, 12.5),
      );
    }

    final bool isIgst = invoice.taxType == 'IGST';
    final String stateTaxLabel =
        IndianStates.isUtWithoutLegislature(invoice.placeOfSupply)
        ? 'UTGST'
        : 'SGST';
    final String halfPct = IndianCurrency.formatGstBps(invoice.gstBps ~/ 2);
    final String fullPct = IndianCurrency.formatGstBps(invoice.gstBps);
    final String fwdLabel = invoice.fwdMode == 'PER_UNIT'
        ? 'FWD Charges (@ Rs. ${IndianCurrency.formatPaise(invoice.fwdRatePaise)}/unit)'
        : 'FWD Charges (Flat)';

    final int roundOffPaise = roundOffToRupee
        ? _computeRoundOffPaise(invoice.netPaise)
        : 0;
    final int finalNetPaise = invoice.netPaise + roundOffPaise;
    final String roundOffText = roundOffPaise == 0
        ? '0.00'
        : '${roundOffPaise > 0 ? '+' : '-'}${IndianCurrency.formatPaise(roundOffPaise.abs())}';

    final bool hasMixedRates = items.any(
      (InvoiceItemRecord it) => it.gstBps != null && it.gstBps != invoice.gstBps,
    );
    final List<(String, String, bool)> totalRows = <(String, String, bool)>[
      ('Gross Amount', IndianCurrency.formatPaise(invoice.grossPaise), false),
      (fwdLabel, IndianCurrency.formatPaise(invoice.fwdTotalPaise), false),
      ('Freight Charges', IndianCurrency.formatPaise(invoice.frtPaise), false),
      ('Taxable Value', IndianCurrency.formatPaise(invoice.taxablePaise), true),
      (
        hasMixedRates ? 'CGST' : 'CGST $halfPct%',
        isIgst ? '—' : IndianCurrency.formatPaise(invoice.cgstPaise),
        false,
      ),
      (
        hasMixedRates ? stateTaxLabel : '$stateTaxLabel $halfPct%',
        isIgst ? '—' : IndianCurrency.formatPaise(invoice.sgstPaise),
        false,
      ),
      (
        hasMixedRates ? 'IGST' : 'IGST $fullPct%',
        isIgst ? IndianCurrency.formatPaise(invoice.igstPaise) : '—',
        false,
      ),
      if (roundOffToRupee && roundOffPaise != 0)
        ('Round Off', roundOffText, false),
    ];

    final double totRowH = totalRows.length > 7 ? 13.0 : 14.0;
    for (int i = 0; i < totalRows.length; i++) {
      final (String label, String val, bool bold) = totalRows[i];
      final double ry = band5Y + 6 + (i * totRowH);
      if (bold) {
        g.drawRectangle(
          brush: palette.tintBrush,
          bounds: Rect.fromLTWH(halfW + 0.5, ry, halfW - 1, totRowH),
        );
        g.drawLine(palette.gridPen, Offset(halfW, ry), Offset(width, ry));
        g.drawLine(
          palette.gridPen,
          Offset(halfW, ry + totRowH),
          Offset(width, ry + totRowH),
        );
      }
      final PdfFont f = bold ? fonts.bodyBold : fonts.body;
      g.drawString(
        label,
        f,
        brush: bold ? palette.blackBrush : palette.darkBrush,
        bounds: Rect.fromLTWH(halfW + _pad, ry, (halfW * 0.62) - _pad, totRowH),
        format: PdfStringFormat(lineAlignment: PdfVerticalAlignment.middle),
      );
      g.drawString(
        val,
        f,
        brush: bold ? palette.blackBrush : palette.darkBrush,
        bounds: Rect.fromLTWH(
          halfW + (halfW * 0.62),
          ry,
          (halfW * 0.38) - _pad,
          totRowH,
        ),
        format: PdfStringFormat(
          alignment: PdfTextAlignment.right,
          lineAlignment: PdfVerticalAlignment.middle,
        ),
      );
    }

    const double netBarH = 20.0;
    final double netBarY = band6Y - netBarH;
    g.drawRectangle(
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(halfW, netBarY, halfW, netBarH),
    );
    g.drawString(
      'NET AMOUNT (Rs.)',
      fonts.badge,
      brush: palette.whiteBrush,
      bounds: Rect.fromLTWH(halfW + _pad, netBarY, halfW * 0.56 - _pad, netBarH),
      format: PdfStringFormat(lineAlignment: PdfVerticalAlignment.middle),
    );
    g.drawString(
      IndianCurrency.formatPaise(finalNetPaise),
      fonts.badge,
      brush: palette.whiteBrush,
      bounds: Rect.fromLTWH(
        halfW + (halfW * 0.56),
        netBarY,
        (halfW * 0.44) - _pad,
        netBarH,
      ),
      format: PdfStringFormat(
        alignment: PdfTextAlignment.right,
        lineAlignment: PdfVerticalAlignment.middle,
      ),
    );

    g.drawLine(palette.rulePen, Offset(0, band6Y), Offset(width, band6Y));
    return finalNetPaise;
  }

  /// Draws Band 6 (amount & tax in words).
  static void drawWordsBand({
    required PdfGraphics g,
    required InvoiceRecord invoice,
    required int finalNetPaise,
    required double band6Y,
    required double width,
    required InvoicePdfFonts fonts,
    required InvoicePdfPalette palette,
  }) {
    final String netWords = IndianWords.formatCurrencyWords(finalNetPaise);
    final int totalTaxPaise =
        invoice.igstPaise + invoice.cgstPaise + invoice.sgstPaise;
    final String taxWords = IndianWords.formatCurrencyWords(totalTaxPaise);
    g.drawString(
      'AMOUNT CHARGEABLE (IN WORDS)',
      fonts.label,
      brush: palette.mutedBrush,
      bounds: Rect.fromLTWH(_pad, band6Y + 4, width - 80, 9),
    );
    g.drawString(
      'E. & O.E.',
      fonts.label,
      brush: palette.darkBrush,
      bounds: Rect.fromLTWH(width - 68, band6Y + 4, 60, 9),
      format: PdfStringFormat(alignment: PdfTextAlignment.right),
    );
    g.drawString(
      'Rupees : $netWords',
      fonts.bodyBold,
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(_pad, band6Y + 13, width - (_pad * 2), 13.5),
    );
    g.drawString(
      'Tax Amount (in words) : $taxWords',
      fonts.smallBold,
      brush: palette.darkBrush,
      bounds: Rect.fromLTWH(_pad, band6Y + 28, width - (_pad * 2), 12),
    );
  }

  /// Draws Band 7 (declaration, enclosures, signature box) & micro footer strip.
  static Rect drawDeclarationAndFooter({
    required PdfGraphics g,
    required InvoiceRecord invoice,
    required Map<String, Object?> seller,
    required String sellerName,
    required double band7Y,
    required double band7H,
    required double docH,
    required double width,
    required int pageNumber,
    required int totalPages,
    required InvoicePdfFonts fonts,
    required InvoicePdfPalette palette,
  }) {
    g.drawLine(palette.rulePen, Offset(0, band7Y), Offset(width, band7Y));
    final double sigColW = InvoicePdfLayout.signatureBoxWidth + (_pad * 2);
    final double declColW = width - sigColW;
    final String declaration = InvoicePdfHelpers.str(seller, 'declaration').trim();
    final String signatoryTitle = InvoicePdfHelpers.str(
      seller,
      'signatory_title',
    ).trim();

    g.drawLine(
      palette.hairPen,
      Offset(declColW, band7Y),
      Offset(declColW, docH),
    );
    g.drawString(
      'DECLARATION',
      fonts.section,
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(_pad, band7Y + 8, declColW - (_pad * 2), 10),
    );
    g.drawString(
      declaration,
      fonts.small,
      brush: palette.darkBrush,
      bounds: Rect.fromLTWH(_pad, band7Y + 20, declColW - (_pad * 2), 40),
    );
    g.drawString(
      'Packing    : ${InvoicePdfHelpers.orDash(invoice.packingNote)}',
      fonts.smallBold,
      brush: palette.darkBrush,
      bounds: Rect.fromLTWH(_pad, band7Y + 58, declColW - (_pad * 2), 13),
    );
    g.drawString(
      'Enclosures : ${InvoicePdfHelpers.orDash(invoice.enclosures)}',
      fonts.smallBold,
      brush: palette.darkBrush,
      bounds: Rect.fromLTWH(_pad, band7Y + 72, declColW - (_pad * 2), 13),
    );

    final double sigLeft = width - InvoicePdfLayout.signatureBoxWidth - _pad;
    final double forHeight = InvoicePdfHelpers.measureHeight(
      'For $sellerName',
      fonts.bodyBold,
      InvoicePdfLayout.signatureBoxWidth,
    ).clamp(13.0, 26.0);
    g.drawString(
      'For $sellerName',
      fonts.bodyBold,
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(declColW + 6, band7Y + 8, sigColW - 12, forHeight),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );

    final Rect sigBounds = Rect.fromLTWH(
      sigLeft,
      band7Y + 10 + forHeight,
      InvoicePdfLayout.signatureBoxWidth,
      InvoicePdfLayout.signatureBoxHeight,
    );
    final PdfPen guidePen = PdfPen(InvoicePdfPalette.borderSubtle, width: 0.65)
      ..dashStyle = PdfDashStyle.dash;
    g.drawRectangle(pen: guidePen, bounds: sigBounds);

    g.drawString(
      signatoryTitle,
      fonts.bodyBold,
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(
        sigLeft,
        sigBounds.bottom + 5,
        InvoicePdfLayout.signatureBoxWidth,
        (band7H - (sigBounds.bottom - band7Y) - 6).clamp(12.0, 22.0),
      ),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );

    g.drawString(
      'Computer Generated GST Tax Invoice  •  All dates in DD/MM/YYYY format',
      fonts.footer,
      brush: palette.mutedBrush,
      bounds: Rect.fromLTWH(2, docH + 4, width * 0.75, 11),
    );
    g.drawString(
      'Page $pageNumber of $totalPages',
      fonts.footer,
      brush: palette.mutedBrush,
      bounds: Rect.fromLTWH(width * 0.75, docH + 4, width * 0.25 - 2, 11),
      format: PdfStringFormat(alignment: PdfTextAlignment.right),
    );

    return sigBounds;
  }

  static int _computeRoundOffPaise(int netPaise) {
    final int rem = netPaise % 100;
    if (rem == 0) {
      return 0;
    }
    return rem >= 50 ? (100 - rem) : -rem;
  }

  static String? _uniformUnit(List<InvoiceItemRecord> items) {
    if (items.isEmpty) {
      return null;
    }
    String? unit;
    for (final InvoiceItemRecord item in items) {
      final String u = item.unit.trim().toUpperCase();
      if (u.isEmpty) {
        return null;
      }
      if (unit == null) {
        unit = u;
      } else if (unit != u) {
        return null;
      }
    }
    return unit;
  }
}
