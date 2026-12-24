import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:decimal/decimal.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../core/constants/indian_states.dart';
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

  /// Raw PDF document bytes (A4, white background, crisp black ink).
  final Uint8List bytes;

  /// Exact bounding rectangle reserved for the visible eMudhra signature stamp.
  final Rect signatureBounds;

  /// Zero-based page index containing [signatureBounds].
  final int signaturePageIndex;
}

/// Builds exact A4 GST Tax Invoice PDFs matching `docs/SAMPLE_INVOICE_SPEC.md`.
///
/// Always renders crisp black ink on white paper regardless of the active UI
/// Light/Dark theme mode.
abstract final class PdfInvoiceBuilder {
  // A4 dimensions in PDF points (~210mm x 297mm) with ~10mm margins.
  static const Size _a4Size = Size(595.28, 841.89);
  static const double _margin = 28.0;
  static const double _signatureBoxWidth = 170.0;
  static const double _signatureBoxHeight = 55.0;

  /// Renders [invoice] and [items] into an A4 GST Tax Invoice PDF.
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

    final PdfBrush blackBrush = PdfSolidBrush(PdfColor(0, 0, 0));
    final PdfPen borderPen = PdfPen(PdfColor(0, 0, 0), width: 1.0);
    final PdfPen thinPen = PdfPen(PdfColor(0, 0, 0), width: 0.6);

    final PdfFont titleFont = PdfStandardFont(
      PdfFontFamily.helvetica,
      15,
      style: PdfFontStyle.bold,
    );
    final PdfFont headingFont = PdfStandardFont(
      PdfFontFamily.helvetica,
      9.5,
      style: PdfFontStyle.bold,
    );
    final PdfFont bodyBold = PdfStandardFont(
      PdfFontFamily.helvetica,
      8.0,
      style: PdfFontStyle.bold,
    );
    final PdfFont bodyFont = PdfStandardFont(PdfFontFamily.helvetica, 7.6);
    final PdfFont smallFont = PdfStandardFont(PdfFontFamily.helvetica, 6.8);

    // Outer crisp black border framing the printable A4 area.
    g.drawRectangle(
      pen: borderPen,
      bounds: Rect.fromLTWH(0, 0, w, h),
    );

    double y = 0;

    // --- BAND 1: Seller Header ---
    final String sellerName = _str(seller, 'name').toUpperCase();
    final String sellerAddress = _str(seller, 'address');
    final String sellerEmail = _str(seller, 'email');
    final String sellerPhone = _str(seller, 'phone');
    final String sellerGstin = _str(seller, 'gstin');

    y += 8;
    _drawCenteredText(g, sellerName, titleFont, blackBrush, w, y, 20);
    y += 20;
    _drawCenteredText(g, sellerAddress, bodyFont, blackBrush, w, y, 22);
    y += 18;
    _drawCenteredText(
      g,
      'Email ID: $sellerEmail',
      bodyFont,
      blackBrush,
      w,
      y,
      12,
    );
    y += 11;
    _drawCenteredText(
      g,
      'Mob No: $sellerPhone',
      bodyFont,
      blackBrush,
      w,
      y,
      12,
    );
    y += 12;
    g.drawString(
      'GSTIN : $sellerGstin',
      bodyBold,
      brush: blackBrush,
      bounds: Rect.fromLTWH(8, y, w - 16, 13),
      format: PdfStringFormat(alignment: PdfTextAlignment.right),
    );
    y += 14;
    g.drawLine(thinPen, Offset(0, y), Offset(w, y));
    y += 3;
    _drawCenteredText(g, 'GST TAX INVOICE', headingFont, blackBrush, w, y, 14);
    y += 15;
    g.drawLine(borderPen, Offset(0, y), Offset(w, y));

    // --- BAND 2: Dispatch & Supply Metadata ---
    final double leftColW = w * 0.45;
    final double rightColW = w - leftColW;
    const double band2H = 44;
    g.drawLine(thinPen, Offset(leftColW, y), Offset(leftColW, y + band2H));

    final String posStateName =
        IndianStates.byCode(invoice.placeOfSupply)?.name ??
        invoice.placeOfSupply;

    g.drawString(
      'Invoice No  : ${invoice.invNo}   Date : ${invoice.invDate}',
      bodyFont,
      brush: blackBrush,
      bounds: Rect.fromLTWH(6, y + 6, leftColW - 12, 14),
    );
    g.drawString(
      'Challan No  : ${invoice.challanNo}   Date : ${invoice.challanDate}',
      bodyFont,
      brush: blackBrush,
      bounds: Rect.fromLTWH(6, y + 22, leftColW - 12, 14),
    );

    g.drawString(
      'Vehicle No             : ${invoice.vehicleNo}',
      bodyFont,
      brush: blackBrush,
      bounds: Rect.fromLTWH(leftColW + 6, y + 5, rightColW - 12, 12),
    );
    g.drawString(
      'Date & Time of Supply  : ${invoice.supplyDt}',
      bodyFont,
      brush: blackBrush,
      bounds: Rect.fromLTWH(leftColW + 6, y + 17, rightColW - 12, 12),
    );
    g.drawString(
      'Place of Supply        : ${invoice.placeOfSupply} - $posStateName',
      bodyFont,
      brush: blackBrush,
      bounds: Rect.fromLTWH(leftColW + 6, y + 29, rightColW - 12, 12),
    );
    y += band2H;
    g.drawLine(borderPen, Offset(0, y), Offset(w, y));

    // --- BAND 3: Receiver & Consignee Details ---
    const double band3H = 82;
    g.drawLine(thinPen, Offset(leftColW, y), Offset(leftColW, y + band3H));
    _drawPartyBlock(
      g,
      title: 'Details of Receiver (Billed to):-',
      party: receiver,
      bounds: Rect.fromLTWH(6, y + 4, leftColW - 12, band3H - 8),
      bodyBold: bodyBold,
      bodyFont: bodyFont,
      brush: blackBrush,
    );
    _drawPartyBlock(
      g,
      title: 'Details of Consignee (Shipped to):-',
      party: consignee,
      bounds: Rect.fromLTWH(leftColW + 6, y + 4, rightColW - 12, band3H - 8),
      bodyBold: bodyBold,
      bodyFont: bodyFont,
      brush: blackBrush,
    );
    y += band3H;
    g.drawLine(borderPen, Offset(0, y), Offset(w, y));

    // --- BAND 4: Line Items Table (8 Columns) ---
    const double footerReserved = 248.0; // Bands 5 + 6 + 7
    final double tableH = (h - y - footerReserved).clamp(180.0, 420.0);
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

    const double headerH = 20;
    double cx = 0;
    for (int i = 0; i < headers.length; i++) {
      g.drawString(
        headers[i],
        bodyBold,
        brush: blackBrush,
        bounds: Rect.fromLTWH(cx + 2, y + 4, colWidths[i] - 4, headerH - 4),
        format: PdfStringFormat(alignment: PdfTextAlignment.center),
      );
      cx += colWidths[i];
      if (i < headers.length - 1) {
        g.drawLine(thinPen, Offset(cx, y), Offset(cx, y + tableH));
      }
    }
    g.drawLine(thinPen, Offset(0, y + headerH), Offset(w, y + headerH));

    double rowY = y + headerH + 4;
    for (final InvoiceItemRecord item in items) {
      if (rowY > y + tableH - 28) {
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
        item.orderNoDate,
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

      double cellX = 0;
      double maxRowHeight = 32;
      for (int c = 0; c < cells.length; c++) {
        final double estH = (cells[c].split('\n').length * 11.0) +
            (c == 2 ? (cells[c].length / 26).ceil() * 9.0 : 0);
        if (estH > maxRowHeight) {
          maxRowHeight = estH;
        }
        g.drawString(
          cells[c],
          c == 2 || c == 4 || c == 6 ? smallFont : bodyFont,
          brush: blackBrush,
          bounds: Rect.fromLTWH(
            cellX + 3,
            rowY,
            colWidths[c] - 6,
            (y + tableH) - rowY - 2,
          ),
          format: PdfStringFormat(alignment: aligns[c]),
        );
        cellX += colWidths[c];
      }
      rowY += maxRowHeight + 6;
    }

    y += tableH;
    g.drawLine(borderPen, Offset(0, y), Offset(w, y));

    // --- BAND 5: Bank Details & Tax Totals ---
    const double band5H = 112;
    g.drawLine(thinPen, Offset(leftColW, y), Offset(leftColW, y + band5H));
    g.drawString(
      'Bank Details :-',
      bodyBold,
      brush: blackBrush,
      bounds: Rect.fromLTWH(6, y + 4, leftColW - 12, 12),
    );
    final List<String> bankLines = <String>[
      'Bank Name   : ${_str(seller, 'bank_name')}',
      'Branch Name : ${_str(seller, 'branch_name')}',
      'Account No  : ${_str(seller, 'account_no')}',
      'IFSC Code   : ${_str(seller, 'ifsc')}',
      'MICR Code   : ${_str(seller, 'micr')}',
      'PAN NO      : ${_str(seller, 'pan')}',
    ];
    for (int i = 0; i < bankLines.length; i++) {
      g.drawString(
        bankLines[i],
        bodyFont,
        brush: blackBrush,
        bounds: Rect.fromLTWH(6, y + 19 + (i * 14), leftColW - 12, 12),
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
      final double ry = y + 4 + (i * 13);
      final PdfFont rowFont = bold ? bodyBold : bodyFont;
      g.drawString(
        label,
        rowFont,
        brush: blackBrush,
        bounds: Rect.fromLTWH(leftColW + 6, ry, rightColW * 0.60, 12),
      );
      g.drawString(
        val,
        rowFont,
        brush: blackBrush,
        bounds: Rect.fromLTWH(
          leftColW + (rightColW * 0.60),
          ry,
          (rightColW * 0.40) - 8,
          12,
        ),
        format: PdfStringFormat(alignment: PdfTextAlignment.right),
      );
    }

    y += band5H;
    g.drawLine(borderPen, Offset(0, y), Offset(w, y));

    // --- BAND 6: Amount in Words ---
    const double band6H = 26;
    final String netWords = IndianWords.formatCurrencyWords(invoice.netPaise);
    g.drawString(
      'Rupees : $netWords',
      bodyBold,
      brush: blackBrush,
      bounds: Rect.fromLTWH(6, y + 6, w - 12, band6H - 8),
    );
    y += band6H;
    g.drawLine(borderPen, Offset(0, y), Offset(w, y));

    // --- BAND 7: Declaration, Enclosures & Dedicated Signature Box ---
    final double band7H = h - y;
    final double sigColW = _signatureBoxWidth + 24;
    final double declColW = w - sigColW;
    final String declaration = _str(seller, 'declaration');
    final String signatoryTitle = _str(seller, 'signatory_title');

    g.drawString(
      'Declaration:- $declaration',
      smallFont,
      brush: blackBrush,
      bounds: Rect.fromLTWH(6, y + 6, declColW - 12, 42),
    );
    g.drawString(
      'Packing :- ${invoice.packingNote}',
      bodyFont,
      brush: blackBrush,
      bounds: Rect.fromLTWH(6, y + 54, declColW - 12, 16),
    );
    g.drawString(
      'Enclose :- ${invoice.enclosures}',
      bodyFont,
      brush: blackBrush,
      bounds: Rect.fromLTWH(6, y + 72, declColW - 12, 16),
    );

    final double sigLeft = w - _signatureBoxWidth - 12;
    g.drawString(
      'For $sellerName',
      bodyBold,
      brush: blackBrush,
      bounds: Rect.fromLTWH(sigLeft, y + 6, _signatureBoxWidth, 14),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );

    final Rect sigBounds = Rect.fromLTWH(
      sigLeft,
      y + 22,
      _signatureBoxWidth,
      _signatureBoxHeight,
    );
    // Light dashed guide for the empty box when unsigned.
    final PdfPen guidePen = PdfPen(PdfColor(160, 160, 160), width: 0.4)
      ..dashStyle = PdfDashStyle.dash;
    g.drawRectangle(pen: guidePen, bounds: sigBounds);

    g.drawString(
      signatoryTitle,
      bodyBold,
      brush: blackBrush,
      bounds: Rect.fromLTWH(
        sigLeft,
        sigBounds.bottom + 4,
        _signatureBoxWidth,
        (band7H - 84).clamp(12.0, 24.0),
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

  static void _drawCenteredText(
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
      bounds: Rect.fromLTWH(8, y, width - 16, height),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );
  }

  static void _drawPartyBlock(
    PdfGraphics g, {
    required String title,
    required Map<String, Object?> party,
    required Rect bounds,
    required PdfFont bodyBold,
    required PdfFont bodyFont,
    required PdfBrush brush,
  }) {
    double py = bounds.top;
    g.drawString(
      title,
      bodyBold,
      brush: brush,
      bounds: Rect.fromLTWH(bounds.left, py, bounds.width, 12),
    );
    py += 12;
    final List<String> lines = <String>[
      'Name       : ${_str(party, 'name')}',
      'Address    : ${_str(party, 'address')}',
      'State      : ${_str(party, 'state_name')}',
      'State Code : ${_str(party, 'state_code')}',
      'GSTIN      : ${_str(party, 'gstin')}',
    ];
    for (int i = 0; i < lines.length; i++) {
      final double h = i == 1 ? 18 : 11;
      g.drawString(
        lines[i],
        i == 4 ? bodyBold : bodyFont,
        brush: brush,
        bounds: Rect.fromLTWH(bounds.left, py, bounds.width, h),
      );
      py += h;
    }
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
