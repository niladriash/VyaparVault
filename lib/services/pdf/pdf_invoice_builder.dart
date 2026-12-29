import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:decimal/decimal.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../core/constants/indian_states.dart';
import '../../core/utils/date_format_utils.dart';
import '../../core/utils/indian_currency.dart';
import '../../core/utils/indian_words.dart';
import '../../data/models/invoice_record.dart';

/// Output produced by [PdfInvoiceBuilder.build].
final class BuiltInvoicePdf {
  /// Creates a [BuiltInvoicePdf].
  const BuiltInvoicePdf({
    required this.bytes,
    required this.signatureBounds,
    required this.signaturePageIndex,
  });

  /// Raw PDF document bytes (A4, white background, crisp print-ready contrast).
  final Uint8List bytes;

  /// Exact bounding rectangle reserved for the optional eMudhra signature stamp.
  final Rect signatureBounds;

  /// Zero-based page index containing [signatureBounds].
  final int signaturePageIndex;
}

final class _InvoiceFonts {
  const _InvoiceFonts({
    required this.title,
    required this.heading,
    required this.bodyBold,
    required this.body,
    required this.small,
    required this.smallBold,
  });

  final PdfFont title;
  final PdfFont heading;
  final PdfFont bodyBold;
  final PdfFont body;
  final PdfFont small;
  final PdfFont smallBold;

  /// Loads Windows system **Calibri (Body)** when present, falling back to
  /// Helvetica cleanly on non-Windows environments (never bundles proprietary
  /// font files in the repository).
  static _InvoiceFonts load() {
    final File regularFile = File(r'C:\Windows\Fonts\calibri.ttf');
    final File boldFile = File(r'C:\Windows\Fonts\calibrib.ttf');
    if (regularFile.existsSync() && boldFile.existsSync()) {
      try {
        final List<int> regularBytes = regularFile.readAsBytesSync();
        final List<int> boldBytes = boldFile.readAsBytesSync();
        return _InvoiceFonts(
          title: PdfTrueTypeFont(boldBytes, 17, style: PdfFontStyle.bold),
          heading: PdfTrueTypeFont(boldBytes, 10, style: PdfFontStyle.bold),
          bodyBold: PdfTrueTypeFont(boldBytes, 8.6, style: PdfFontStyle.bold),
          body: PdfTrueTypeFont(regularBytes, 8.4),
          small: PdfTrueTypeFont(regularBytes, 7.6),
          smallBold: PdfTrueTypeFont(boldBytes, 7.6, style: PdfFontStyle.bold),
        );
      } catch (_) {
        // Fall through to standard font safely.
      }
    }
    return _InvoiceFonts(
      title: PdfStandardFont(
        PdfFontFamily.helvetica,
        15,
        style: PdfFontStyle.bold,
      ),
      heading: PdfStandardFont(
        PdfFontFamily.helvetica,
        9.5,
        style: PdfFontStyle.bold,
      ),
      bodyBold: PdfStandardFont(
        PdfFontFamily.helvetica,
        8.0,
        style: PdfFontStyle.bold,
      ),
      body: PdfStandardFont(PdfFontFamily.helvetica, 7.6),
      small: PdfStandardFont(PdfFontFamily.helvetica, 6.8),
      smallBold: PdfStandardFont(
        PdfFontFamily.helvetica,
        6.8,
        style: PdfFontStyle.bold,
      ),
    );
  }
}

/// Builds modern, print-ready A4 GST Tax Invoice PDFs using **Calibri (Body)**
/// (with Helvetica fallback) matching all 7 invoice bands.
///
/// Dynamically expands Receiver/Consignee cards and line-item rows so long
/// names and multi-line addresses are always displayed in full.
abstract final class PdfInvoiceBuilder {
  // A4 dimensions in PDF points (~210mm x 297mm) with ~10mm margins.
  static const Size _a4Size = Size(595.28, 841.89);
  static const double _margin = 28.0;
  static const double _signatureBoxWidth = 170.0;
  static const double _signatureBoxHeight = 55.0;

  // Modern corporate print palette (white paper background, dark slate ink).
  static final PdfColor _inkDark = PdfColor(15, 23, 42); // Slate 900
  static final PdfColor _inkMuted = PdfColor(71, 85, 105); // Slate 600
  static final PdfColor _accent = PdfColor(30, 58, 138); // Deep Corporate Blue
  static final PdfColor _surfaceTint = PdfColor(241, 245, 249); // Slate 100
  static final PdfColor _netHighlight = PdfColor(239, 246, 255); // Blue 50
  static final PdfColor _borderStrong = PdfColor(30, 41, 59); // Slate 800
  static final PdfColor _borderSubtle = PdfColor(203, 213, 225); // Slate 300

  /// Renders [invoice] and [items] into a modern A4 GST Tax Invoice PDF.
  static Future<BuiltInvoicePdf> build({
    required InvoiceRecord invoice,
    required List<InvoiceItemRecord> items,
  }) async {
    final Map<String, Object?> seller = _decodeSnapshot(
      invoice.sellerSnapshotJson,
    );
    final Map<String, Object?> receiver = _decodeSnapshot(
      invoice.receiverSnapshotJson,
    );
    final Map<String, Object?> consignee = _decodeSnapshot(
      invoice.consigneeSnapshotJson,
    );

    final PdfDocument document = PdfDocument();
    document.pageSettings
      ..size = _a4Size
      ..margins.all = _margin;

    final PdfPage page = document.pages.add();
    final PdfGraphics g = page.graphics;
    final Size clientSize = page.getClientSize();
    final double w = clientSize.width;
    final double h = clientSize.height;

    final _InvoiceFonts fonts = _InvoiceFonts.load();
    final PdfBrush darkBrush = PdfSolidBrush(_inkDark);
    final PdfBrush mutedBrush = PdfSolidBrush(_inkMuted);
    final PdfBrush accentBrush = PdfSolidBrush(_accent);
    final PdfBrush tintBrush = PdfSolidBrush(_surfaceTint);
    final PdfBrush netBrush = PdfSolidBrush(_netHighlight);
    final PdfBrush whiteBrush = PdfSolidBrush(PdfColor(255, 255, 255));
    final PdfPen outerPen = PdfPen(_borderStrong, width: 1.0);
    final PdfPen gridPen = PdfPen(_borderSubtle, width: 0.6);
    final PdfPen accentPen = PdfPen(_accent, width: 1.2);

    // Outer crisp frame around the printable A4 area.
    g.drawRectangle(
      pen: outerPen,
      bounds: Rect.fromLTWH(0, 0, w, h),
    );

    // Top accent bar.
    g.drawRectangle(
      brush: accentBrush,
      bounds: Rect.fromLTWH(0, 0, w, 4),
    );

    double y = 4;

    // --- BAND 1: Modern Seller Header ---
    final String sellerName = _str(seller, 'name').toUpperCase();
    final String sellerAddress = _str(seller, 'address');
    final String sellerEmail = _str(seller, 'email');
    final String sellerPhone = _str(seller, 'phone');
    final String sellerGstin = _str(seller, 'gstin');

    final double titleBlockW = w - 24;
    final double addrH = _measureHeight(
      sellerAddress,
      fonts.body,
      titleBlockW,
    ).clamp(12.0, 48.0);
    final double band1Top = y + 8;
    _drawCentered(g, sellerName, fonts.title, accentBrush, w, band1Top, 22);
    final double addrY = band1Top + 21;
    _drawCentered(g, sellerAddress, fonts.body, mutedBrush, w, addrY, addrH + 2);
    final double contactY = addrY + addrH + 2;
    _drawCentered(
      g,
      'Email ID: $sellerEmail   |   Mob No: $sellerPhone',
      fonts.small,
      mutedBrush,
      w,
      contactY,
      12,
    );

    final double badgeRowY = contactY + 14;
    // GST TAX INVOICE pill badge (centered).
    const double badgeW = 136;
    const double badgeH = 17;
    g.drawRectangle(
      brush: accentBrush,
      bounds: Rect.fromLTWH((w - badgeW) / 2, badgeRowY, badgeW, badgeH),
    );
    g.drawString(
      'GST TAX INVOICE',
      fonts.heading,
      brush: whiteBrush,
      bounds: Rect.fromLTWH((w - badgeW) / 2, badgeRowY + 2, badgeW, badgeH - 2),
      format: PdfStringFormat(
        alignment: PdfTextAlignment.center,
        lineAlignment: PdfVerticalAlignment.middle,
      ),
    );
    // Right-aligned GSTIN tag.
    g.drawString(
      'GSTIN : $sellerGstin',
      fonts.bodyBold,
      brush: darkBrush,
      bounds: Rect.fromLTWH(8, badgeRowY + 2, w - 16, badgeH - 2),
      format: PdfStringFormat(
        alignment: PdfTextAlignment.right,
        lineAlignment: PdfVerticalAlignment.middle,
      ),
    );

    y = badgeRowY + badgeH + 8;
    g.drawLine(accentPen, Offset(0, y), Offset(w, y));

    // --- BAND 2: Dispatch & Supply Metadata ---
    final double leftColW = w * 0.46;
    final double rightColW = w - leftColW;
    const double band2H = 48;
    g.drawRectangle(
      brush: tintBrush,
      bounds: Rect.fromLTWH(0.5, y + 0.5, w - 1, band2H - 1),
    );
    g.drawLine(gridPen, Offset(leftColW, y), Offset(leftColW, y + band2H));

    final String posStateName =
        IndianStates.byCode(invoice.placeOfSupply)?.name ??
        invoice.placeOfSupply;

    _drawLabelValue(
      g,
      'Invoice No :',
      '${invoice.invNo}   Date : ${DateFormatUtils.displayDdMmYyyy(invoice.invDate)}',
      Rect.fromLTWH(8, y + 7, leftColW - 16, 15),
      fonts,
      darkBrush,
      mutedBrush,
    );
    _drawLabelValue(
      g,
      'Challan No :',
      '${invoice.challanNo}   Date : ${DateFormatUtils.displayDdMmYyyy(invoice.challanDate)}',
      Rect.fromLTWH(8, y + 25, leftColW - 16, 15),
      fonts,
      darkBrush,
      mutedBrush,
    );

    _drawLabelValue(
      g,
      'Vehicle No :',
      invoice.vehicleNo,
      Rect.fromLTWH(leftColW + 8, y + 4, rightColW - 16, 13),
      fonts,
      darkBrush,
      mutedBrush,
    );
    _drawLabelValue(
      g,
      'Date & Time of Supply :',
      DateFormatUtils.displayDdMmYyyy(invoice.supplyDt),
      Rect.fromLTWH(leftColW + 8, y + 17, rightColW - 16, 13),
      fonts,
      darkBrush,
      mutedBrush,
    );
    _drawLabelValue(
      g,
      'Place of Supply :',
      '${invoice.placeOfSupply} - $posStateName',
      Rect.fromLTWH(leftColW + 8, y + 30, rightColW - 16, 13),
      fonts,
      darkBrush,
      mutedBrush,
    );
    y += band2H;
    g.drawLine(outerPen, Offset(0, y), Offset(w, y));

    // --- BAND 3: Dynamic Receiver & Consignee Cards (Full Long Names!) ---
    final double partyLeftInnerW = leftColW - 16;
    final double partyRightInnerW = rightColW - 16;
    final double receiverH = _measurePartyBlockHeight(
      receiver,
      partyLeftInnerW,
      fonts,
    );
    final double consigneeH = _measurePartyBlockHeight(
      consignee,
      partyRightInnerW,
      fonts,
    );
    final double band3H = (receiverH > consigneeH ? receiverH : consigneeH)
        .clamp(84.0, 175.0);

    g.drawLine(gridPen, Offset(leftColW, y), Offset(leftColW, y + band3H));
    _drawPartyBlock(
      g,
      title: 'Details of Receiver (Billed to):-',
      party: receiver,
      bounds: Rect.fromLTWH(8, y + 6, partyLeftInnerW, band3H - 10),
      fonts: fonts,
      darkBrush: darkBrush,
      mutedBrush: mutedBrush,
      accentBrush: accentBrush,
    );
    _drawPartyBlock(
      g,
      title: 'Details of Consignee (Shipped to):-',
      party: consignee,
      bounds: Rect.fromLTWH(
        leftColW + 8,
        y + 6,
        partyRightInnerW,
        band3H - 10,
      ),
      fonts: fonts,
      darkBrush: darkBrush,
      mutedBrush: mutedBrush,
      accentBrush: accentBrush,
    );
    y += band3H;
    g.drawLine(outerPen, Offset(0, y), Offset(w, y));

    // --- BAND 4: Line Items Table (8 Columns) ---
    const double footerReserved = 252.0; // Bands 5 + 6 + 7
    final double tableH = (h - y - footerReserved).clamp(160.0, 420.0);
    final List<double> colWidths = <double>[
      w * 0.06, // SL No.
      w * 0.14, // Order No.
      w * 0.27, // Product Name
      w * 0.08, // HSNC
      w * 0.14, // Quantity
      w * 0.08, // Unit
      w * 0.12, // Rate
      w * 0.11, // Amount
    ];
    final List<String> headers = <String>[
      'SL No.',
      'Order No.',
      'Product Name',
      'HSNC',
      'Quantity',
      'Unit',
      'Rate',
      'Amount',
    ];

    const double headerH = 22;
    g.drawRectangle(
      brush: tintBrush,
      bounds: Rect.fromLTWH(0.5, y + 0.5, w - 1, headerH - 0.5),
    );
    double cx = 0;
    for (int i = 0; i < headers.length; i++) {
      g.drawString(
        headers[i],
        fonts.bodyBold,
        brush: darkBrush,
        bounds: Rect.fromLTWH(cx + 2, y + 2, colWidths[i] - 4, headerH - 2),
        format: PdfStringFormat(
          alignment: PdfTextAlignment.center,
          lineAlignment: PdfVerticalAlignment.middle,
        ),
      );
      cx += colWidths[i];
      if (i < headers.length - 1) {
        g.drawLine(gridPen, Offset(cx, y), Offset(cx, y + tableH));
      }
    }
    g.drawLine(outerPen, Offset(0, y + headerH), Offset(w, y + headerH));

    double rowY = y + headerH + 6;
    for (final InvoiceItemRecord item in items) {
      if (rowY > y + tableH - 24) {
        break;
      }
      final Decimal qtyDec = Decimal.tryParse(item.qtyDecimal) ?? Decimal.zero;
      final String qtyWords = IndianWords.formatQuantityWords(qtyDec, item.unit);
      final String rateWords = IndianWords.formatRateWords(item.ratePaise);
      final String qtyCell = '${item.qtyDecimal} ${item.unit}\n$qtyWords';
      final String rateCell =
          'RS.${IndianCurrency.formatPaise(item.ratePaise)}\n$rateWords';
      final String amountCell = IndianCurrency.formatPaise(item.amountPaise);
      final String slText = item.slNo.toString().padLeft(2, '0');

      final List<String> cells = <String>[
        slText,
        _normalizeOrderDateText(item.orderNoDate),
        item.description,
        item.hsnCode,
        qtyCell,
        '01 ${item.unit}',
        rateCell,
        amountCell,
      ];
      final List<PdfTextAlignment> aligns = <PdfTextAlignment>[
        PdfTextAlignment.center,
        PdfTextAlignment.left,
        PdfTextAlignment.left,
        PdfTextAlignment.center,
        PdfTextAlignment.center,
        PdfTextAlignment.center,
        PdfTextAlignment.right,
        PdfTextAlignment.right,
      ];

      double maxRowHeight = 28;
      for (int c = 0; c < cells.length; c++) {
        final PdfFont f = c == 2 || c == 4 || c == 6 ? fonts.small : fonts.body;
        final double measured = _measureHeight(
          cells[c],
          f,
          colWidths[c] - 8,
        );
        if (measured > maxRowHeight) {
          maxRowHeight = measured;
        }
      }

      double cellX = 0;
      for (int c = 0; c < cells.length; c++) {
        final PdfFont f = c == 7
            ? fonts.bodyBold
            : (c == 2 || c == 4 || c == 6 ? fonts.small : fonts.body);
        g.drawString(
          cells[c],
          f,
          brush: darkBrush,
          bounds: Rect.fromLTWH(
            cellX + 4,
            rowY,
            colWidths[c] - 8,
            (y + tableH) - rowY - 4,
          ),
          format: PdfStringFormat(alignment: aligns[c]),
        );
        cellX += colWidths[c];
      }
      rowY += maxRowHeight + 8;
      if (rowY < y + tableH - 4) {
        g.drawLine(gridPen, Offset(0, rowY - 3), Offset(w, rowY - 3));
      }
    }

    y += tableH;
    g.drawLine(outerPen, Offset(0, y), Offset(w, y));

    // --- BAND 5: Bank Details & Tax Totals ---
    const double band5H = 118;
    g.drawLine(gridPen, Offset(leftColW, y), Offset(leftColW, y + band5H));
    g.drawString(
      'Bank Details :-',
      fonts.bodyBold,
      brush: accentBrush,
      bounds: Rect.fromLTWH(8, y + 6, leftColW - 16, 13),
    );
    final List<(String, String)> bankRows = <(String, String)>[
      ('Bank Name :', _str(seller, 'bank_name')),
      ('Branch Name :', _str(seller, 'branch_name')),
      ('Account No :', _str(seller, 'account_no')),
      ('IFSC Code :', _str(seller, 'ifsc')),
      ('MICR Code :', _str(seller, 'micr')),
      ('PAN NO :', _str(seller, 'pan')),
    ];
    for (int i = 0; i < bankRows.length; i++) {
      _drawLabelValue(
        g,
        bankRows[i].$1,
        bankRows[i].$2,
        Rect.fromLTWH(8, y + 22 + (i * 15), leftColW - 16, 14),
        fonts,
        darkBrush,
        mutedBrush,
      );
    }

    final bool isIgst = invoice.taxType == 'IGST';
    final String halfPct = IndianCurrency.formatGstBps(invoice.gstBps ~/ 2);
    final String fullPct = IndianCurrency.formatGstBps(invoice.gstBps);
    final String fwdLabel = invoice.fwdMode == 'PER_UNIT'
        ? 'FWD Charges : Rs. ${IndianCurrency.formatPaise(invoice.fwdRatePaise)}'
        : 'FWD Charges (Flat)';

    final List<(String, String, bool)> totalRows = <(String, String, bool)>[
      ('Gross Amount :', IndianCurrency.formatPaise(invoice.grossPaise), false),
      (fwdLabel, IndianCurrency.formatPaise(invoice.fwdTotalPaise), false),
      ('FRT Charges : Rs.', IndianCurrency.formatPaise(invoice.frtPaise), false),
      ('TOTAL : Rs.', IndianCurrency.formatPaise(invoice.taxablePaise), true),
      (
        'CGST $halfPct% :',
        isIgst ? '' : IndianCurrency.formatPaise(invoice.cgstPaise),
        false,
      ),
      (
        'SGST $halfPct% :',
        isIgst ? '' : IndianCurrency.formatPaise(invoice.sgstPaise),
        false,
      ),
      (
        'IGST $fullPct% :',
        isIgst ? IndianCurrency.formatPaise(invoice.igstPaise) : '',
        false,
      ),
      ('Net Amount :', IndianCurrency.formatPaise(invoice.netPaise), true),
    ];

    for (int i = 0; i < totalRows.length; i++) {
      final (String label, String val, bool bold) = totalRows[i];
      final double ry = y + 3 + (i * 14);
      final bool isNet = i == totalRows.length - 1;
      if (isNet) {
        g.drawRectangle(
          brush: netBrush,
          bounds: Rect.fromLTWH(leftColW + 0.5, ry, rightColW - 1, 17),
        );
        g.drawLine(accentPen, Offset(leftColW, ry), Offset(w, ry));
      }
      final PdfFont rowFont = bold ? fonts.bodyBold : fonts.body;
      final PdfBrush rowBrush = isNet ? accentBrush : darkBrush;
      g.drawString(
        label,
        rowFont,
        brush: rowBrush,
        bounds: Rect.fromLTWH(leftColW + 8, ry + 1, rightColW * 0.60, 14),
        format: PdfStringFormat(lineAlignment: PdfVerticalAlignment.middle),
      );
      g.drawString(
        val,
        rowFont,
        brush: rowBrush,
        bounds: Rect.fromLTWH(
          leftColW + (rightColW * 0.60),
          ry + 1,
          (rightColW * 0.40) - 10,
          14,
        ),
        format: PdfStringFormat(
          alignment: PdfTextAlignment.right,
          lineAlignment: PdfVerticalAlignment.middle,
        ),
      );
    }

    y += band5H;
    g.drawLine(outerPen, Offset(0, y), Offset(w, y));

    // --- BAND 6: Amount in Words ---
    const double band6H = 26;
    final String netWords = IndianWords.formatCurrencyWords(invoice.netPaise);
    g.drawRectangle(
      brush: tintBrush,
      bounds: Rect.fromLTWH(0.5, y + 0.5, w - 1, band6H - 1),
    );
    g.drawString(
      'Rupees : $netWords',
      fonts.bodyBold,
      brush: darkBrush,
      bounds: Rect.fromLTWH(8, y + 3, w - 16, band6H - 6),
      format: PdfStringFormat(lineAlignment: PdfVerticalAlignment.middle),
    );
    y += band6H;
    g.drawLine(outerPen, Offset(0, y), Offset(w, y));

    // --- BAND 7: Declaration, Enclosures & Dedicated Signature Box ---
    final double band7H = h - y;
    final double sigColW = _signatureBoxWidth + 24;
    final double declColW = w - sigColW;
    final String declaration = _str(seller, 'declaration');
    final String signatoryTitle = _str(seller, 'signatory_title');

    g.drawString(
      'Declaration:- $declaration',
      fonts.small,
      brush: mutedBrush,
      bounds: Rect.fromLTWH(8, y + 8, declColW - 16, 44),
    );
    _drawLabelValue(
      g,
      'Packing :-',
      invoice.packingNote,
      Rect.fromLTWH(8, y + 54, declColW - 16, 15),
      fonts,
      darkBrush,
      mutedBrush,
    );
    _drawLabelValue(
      g,
      'Enclose :-',
      invoice.enclosures,
      Rect.fromLTWH(8, y + 72, declColW - 16, 15),
      fonts,
      darkBrush,
      mutedBrush,
    );

    final double sigLeft = w - _signatureBoxWidth - 12;
    final double forHeight = _measureHeight(
      'For $sellerName',
      fonts.bodyBold,
      _signatureBoxWidth,
    ).clamp(13.0, 26.0);
    g.drawString(
      'For $sellerName',
      fonts.bodyBold,
      brush: darkBrush,
      bounds: Rect.fromLTWH(sigLeft, y + 6, _signatureBoxWidth, forHeight),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );

    final Rect sigBounds = Rect.fromLTWH(
      sigLeft,
      y + 8 + forHeight,
      _signatureBoxWidth,
      _signatureBoxHeight,
    );
    final PdfPen guidePen = PdfPen(_borderSubtle, width: 0.6)
      ..dashStyle = PdfDashStyle.dash;
    g.drawRectangle(pen: guidePen, bounds: sigBounds);

    g.drawString(
      signatoryTitle,
      fonts.bodyBold,
      brush: darkBrush,
      bounds: Rect.fromLTWH(
        sigLeft,
        sigBounds.bottom + 4,
        _signatureBoxWidth,
        (band7H - (sigBounds.bottom - y) - 6).clamp(12.0, 24.0),
      ),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );

    final List<int> rawBytes = await document.save();
    document.dispose();

    return BuiltInvoicePdf(
      bytes: Uint8List.fromList(rawBytes),
      signatureBounds: sigBounds,
      signaturePageIndex: 0,
    );
  }

  static double _measureHeight(String text, PdfFont font, double width) {
    if (text.trim().isEmpty || width <= 0) {
      return font.height;
    }
    return font.measureString(text, layoutArea: Size(width, 1000)).height + 2;
  }

  static double _measurePartyBlockHeight(
    Map<String, Object?> party,
    double width,
    _InvoiceFonts fonts,
  ) {
    double total = 12 + 16; // top/bottom padding + section header
    final String name = 'Name       : ${_str(party, 'name')}';
    final String addr = 'Address    : ${_str(party, 'address')}';
    final String state = 'State      : ${_str(party, 'state_name')}';
    final String stateCode = 'State Code : ${_str(party, 'state_code')}';
    final String gstin = 'GSTIN      : ${_str(party, 'gstin')}';

    total += _measureHeight(name, fonts.bodyBold, width);
    total += _measureHeight(addr, fonts.body, width);
    total += _measureHeight(state, fonts.body, width);
    total += _measureHeight(stateCode, fonts.body, width);
    total += _measureHeight(gstin, fonts.bodyBold, width);
    return total + 6;
  }

  static void _drawPartyBlock(
    PdfGraphics g, {
    required String title,
    required Map<String, Object?> party,
    required Rect bounds,
    required _InvoiceFonts fonts,
    required PdfBrush darkBrush,
    required PdfBrush mutedBrush,
    required PdfBrush accentBrush,
  }) {
    double py = bounds.top;
    g.drawString(
      title,
      fonts.bodyBold,
      brush: accentBrush,
      bounds: Rect.fromLTWH(bounds.left, py, bounds.width, 14),
    );
    py += 15;

    final List<(String, PdfFont, PdfBrush)> lines =
        <(String, PdfFont, PdfBrush)>[
          ('Name       : ${_str(party, 'name')}', fonts.bodyBold, darkBrush),
          ('Address    : ${_str(party, 'address')}', fonts.body, mutedBrush),
          ('State      : ${_str(party, 'state_name')}', fonts.body, darkBrush),
          (
            'State Code : ${_str(party, 'state_code')}',
            fonts.body,
            darkBrush,
          ),
          ('GSTIN      : ${_str(party, 'gstin')}', fonts.bodyBold, darkBrush),
        ];

    for (final (String text, PdfFont font, PdfBrush brush) in lines) {
      final double h = _measureHeight(text, font, bounds.width);
      g.drawString(
        text,
        font,
        brush: brush,
        bounds: Rect.fromLTWH(bounds.left, py, bounds.width, h + 1),
      );
      py += h + 1;
    }
  }

  static void _drawCentered(
    PdfGraphics g,
    String text,
    PdfFont font,
    PdfBrush brush,
    double width,
    double y,
    double height,
  ) {
    g.drawString(
      text,
      font,
      brush: brush,
      bounds: Rect.fromLTWH(12, y, width - 24, height),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );
  }

  static String _normalizeOrderDateText(String raw) {
    final RegExpMatch? match = RegExp(
      r'^(.*?DT\.?\s*)(\d{1,2}[-./]\d{1,2}[-./]\d{4})(.*)$',
      caseSensitive: false,
    ).firstMatch(raw);
    if (match == null) {
      return raw;
    }
    return '${match.group(1)!}${DateFormatUtils.displayDdMmYyyy(match.group(2)!)}${match.group(3)!}';
  }

  static void _drawLabelValue(
    PdfGraphics g,
    String label,
    String value,
    Rect bounds,
    _InvoiceFonts fonts,
    PdfBrush darkBrush,
    PdfBrush mutedBrush,
  ) {
    final String text = '$label $value';
    g.drawString(
      text,
      fonts.body,
      brush: value.trim().isEmpty ? mutedBrush : darkBrush,
      bounds: bounds,
    );
  }

  static Map<String, Object?> _decodeSnapshot(String jsonStr) {
    final Object? decoded = jsonDecode(jsonStr);
    if (decoded is Map<String, Object?>) {
      return decoded;
    }
    return const <String, Object?>{};
  }

  static String _str(Map<String, Object?> map, String key) =>
      (map[key] as String?) ?? '';
}
