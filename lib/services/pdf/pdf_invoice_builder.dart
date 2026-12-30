import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'dart:ui' as ui;

import 'package:decimal/decimal.dart';
import 'package:qr/qr.dart';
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

  /// Raw PDF document bytes (A4, monochrome black & white, print-ready).
  final Uint8List bytes;

  /// Exact bounding rectangle reserved for the optional eMudhra signature stamp.
  final Rect signatureBounds;

  /// Zero-based page index containing [signatureBounds].
  final int signaturePageIndex;
}

final class _HsnTaxRow {
  const _HsnTaxRow({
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

final class _InvoiceFonts {
  const _InvoiceFonts({
    required this.title,
    required this.badge,
    required this.section,
    required this.label,
    required this.bodyBold,
    required this.body,
    required this.small,
    required this.smallBold,
    required this.footer,
  });

  final PdfFont title;
  final PdfFont badge;
  final PdfFont section;
  final PdfFont label;
  final PdfFont bodyBold;
  final PdfFont body;
  final PdfFont small;
  final PdfFont smallBold;
  final PdfFont footer;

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
          title: PdfTrueTypeFont(boldBytes, 16.5, style: PdfFontStyle.bold),
          badge: PdfTrueTypeFont(boldBytes, 9.5, style: PdfFontStyle.bold),
          section: PdfTrueTypeFont(boldBytes, 7.0, style: PdfFontStyle.bold),
          label: PdfTrueTypeFont(boldBytes, 6.2, style: PdfFontStyle.bold),
          bodyBold: PdfTrueTypeFont(boldBytes, 8.3, style: PdfFontStyle.bold),
          body: PdfTrueTypeFont(regularBytes, 8.1),
          small: PdfTrueTypeFont(regularBytes, 7.2),
          smallBold: PdfTrueTypeFont(boldBytes, 7.2, style: PdfFontStyle.bold),
          footer: PdfTrueTypeFont(regularBytes, 6.8),
        );
      } catch (_) {
        // Fall through to standard font safely.
      }
    }
    return _InvoiceFonts(
      title: PdfStandardFont(
        PdfFontFamily.helvetica,
        14.5,
        style: PdfFontStyle.bold,
      ),
      badge: PdfStandardFont(
        PdfFontFamily.helvetica,
        8.5,
        style: PdfFontStyle.bold,
      ),
      section: PdfStandardFont(
        PdfFontFamily.helvetica,
        6.5,
        style: PdfFontStyle.bold,
      ),
      label: PdfStandardFont(
        PdfFontFamily.helvetica,
        5.8,
        style: PdfFontStyle.bold,
      ),
      bodyBold: PdfStandardFont(
        PdfFontFamily.helvetica,
        7.8,
        style: PdfFontStyle.bold,
      ),
      body: PdfStandardFont(PdfFontFamily.helvetica, 7.5),
      small: PdfStandardFont(PdfFontFamily.helvetica, 6.6),
      smallBold: PdfStandardFont(
        PdfFontFamily.helvetica,
        6.6,
        style: PdfFontStyle.bold,
      ),
      footer: PdfStandardFont(PdfFontFamily.helvetica, 6.3),
    );
  }
}

/// Builds modern, monochrome (black & white), print-ready A4 GST Tax Invoice
/// PDFs with a diagonal repeating company-name watermark for tamper resistance.
///
/// Preserves **Calibri (Body)** typography (with Helvetica fallback), uniform
/// page margins and section padding, `DD/MM/YYYY` dates, and full wrapping for
/// long Receiver/Consignee names and multi-line addresses.
abstract final class PdfInvoiceBuilder {
  // A4 dimensions in PDF points (~210mm x 297mm) with uniform 10mm margins.
  static const Size _a4Size = Size(595.28, 841.89);
  static const double _margin = 28.0;
  static const double _pad = 10.0;
  static const double _footerStripH = 16.0;
  static const double _signatureBoxWidth = 170.0;
  static const double _signatureBoxHeight = 55.0;
  static const String _watermarkFontFamily = 'VvWatermarkFont';
  static bool _watermarkFontLoaded = false;

  // Strict monochrome black & white print palette.
  static final PdfColor _black = PdfColor(10, 10, 10);
  static final PdfColor _darkGray = PdfColor(64, 64, 64);
  static final PdfColor _mutedGray = PdfColor(102, 102, 102);
  static final PdfColor _borderStrong = PdfColor(17, 17, 17);
  static final PdfColor _borderSubtle = PdfColor(191, 191, 191);
  static final PdfColor _borderHairline = PdfColor(217, 217, 217);
  static final PdfColor _surfaceTint = PdfColor(244, 244, 244);
  static final PdfColor _white = PdfColor(255, 255, 255);

  /// Default statutory single copy label.
  static const List<String> defaultCopyLabels = <String>[
    'ORIGINAL FOR RECIPIENT',
  ];

  /// Standard 3-copy GST set (Recipient, Transporter, Supplier).
  static const List<String> triplicateCopyLabels = <String>[
    'ORIGINAL FOR RECIPIENT',
    'DUPLICATE FOR TRANSPORTER',
    'TRIPLICATE FOR SUPPLIER',
  ];

  /// Renders [invoice] and [items] into a modern B&W A4 GST Tax Invoice PDF.
  static Future<BuiltInvoicePdf> build({
    required InvoiceRecord invoice,
    required List<InvoiceItemRecord> items,
    bool includeWatermark = true,
    List<String> copyLabels = defaultCopyLabels,
    bool roundOffToRupee = false,
  }) async {
    final List<String> effectiveCopies = copyLabels.isEmpty
        ? defaultCopyLabels
        : copyLabels;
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

    final _InvoiceFonts fonts = _InvoiceFonts.load();
    final String sellerName = _str(seller, 'name').trim().toUpperCase();
    final Size wmArea = Size(
      _a4Size.width - (_margin * 2),
      _a4Size.height - (_margin * 2) - _footerStripH,
    );
    final Uint8List? watermarkPng = includeWatermark
        ? await _renderWatermarkPng(
            companyName: sellerName.isEmpty
                ? 'ORIGINAL TAX INVOICE'
                : sellerName,
            area: wmArea,
          )
        : null;

    Rect firstSigBounds = Rect.zero;
    for (int copyIndex = 0; copyIndex < effectiveCopies.length; copyIndex++) {
      final PdfPage page = document.pages.add();
      final Rect pageSigBounds = _renderInvoicePage(
        page: page,
        invoice: invoice,
        items: items,
        seller: seller,
        receiver: receiver,
        consignee: consignee,
        fonts: fonts,
        watermarkPng: watermarkPng,
        copyLabel: effectiveCopies[copyIndex],
        pageNumber: copyIndex + 1,
        totalPages: effectiveCopies.length,
        roundOffToRupee: roundOffToRupee,
      );
      if (copyIndex == 0) {
        firstSigBounds = pageSigBounds;
      }
    }

    final List<int> rawBytes = await document.save();
    document.dispose();

    return BuiltInvoicePdf(
      bytes: Uint8List.fromList(rawBytes),
      signatureBounds: firstSigBounds,
      signaturePageIndex: 0,
    );
  }

  static Rect _renderInvoicePage({
    required PdfPage page,
    required InvoiceRecord invoice,
    required List<InvoiceItemRecord> items,
    required Map<String, Object?> seller,
    required Map<String, Object?> receiver,
    required Map<String, Object?> consignee,
    required _InvoiceFonts fonts,
    required Uint8List? watermarkPng,
    required String copyLabel,
    required int pageNumber,
    required int totalPages,
    required bool roundOffToRupee,
  }) {
    final PdfGraphics g = page.graphics;
    final Size clientSize = page.getClientSize();
    final double w = clientSize.width;
    final double docH = clientSize.height - _footerStripH;

    final PdfBrush blackBrush = PdfSolidBrush(_black);
    final PdfBrush darkBrush = PdfSolidBrush(_darkGray);
    final PdfBrush mutedBrush = PdfSolidBrush(_mutedGray);
    final PdfBrush tintBrush = PdfSolidBrush(_surfaceTint);
    final PdfBrush whiteBrush = PdfSolidBrush(_white);
    final PdfPen outerPen = PdfPen(_borderStrong, width: 1.0);
    final PdfPen rulePen = PdfPen(_borderStrong, width: 0.85);
    final PdfPen gridPen = PdfPen(_borderSubtle, width: 0.55);
    final PdfPen hairPen = PdfPen(_borderHairline, width: 0.45);

    final String sellerName = _str(seller, 'name').trim().toUpperCase();
    final String sellerAddress = _str(seller, 'address').trim();
    final String sellerState = _str(seller, 'state_name').trim();
    final String sellerStateCode = _str(seller, 'state_code').trim();
    final String sellerEmail = _str(seller, 'email').trim();
    final String sellerPhone = _str(seller, 'phone').trim();
    final String sellerGstin = _str(seller, 'gstin').trim();
    final String sellerPan = _str(seller, 'pan').trim();

    // Pre-calculate vertical geometry so subtle surface tints sit under the
    // tamper-evident watermark while all foreground ink remains razor-sharp.
    final double rightHeaderW = 166.0;
    final double leftHeaderW = w - rightHeaderW - (_pad * 4);
    final double sellerNameH = _measureHeight(
      sellerName,
      fonts.title,
      leftHeaderW,
    ).clamp(18.0, 44.0);
    final double sellerAddrH = _measureHeight(
      sellerAddress,
      fonts.body,
      leftHeaderW,
    ).clamp(11.0, 44.0);
    final String contactLine = <String>[
      if (sellerEmail.isNotEmpty) 'Email: $sellerEmail',
      if (sellerPhone.isNotEmpty) 'Mob: $sellerPhone',
    ].join('  |  ');
    final String regLine = <String>[
      if (sellerState.isNotEmpty || sellerStateCode.isNotEmpty)
        'State: $sellerState${sellerStateCode.isNotEmpty ? ' ($sellerStateCode)' : ''}',
      if (sellerPan.isNotEmpty) 'PAN: $sellerPan',
    ].join('  |  ');
    final double band1LeftH =
        sellerNameH +
        sellerAddrH +
        (contactLine.isNotEmpty ? 12.0 : 0.0) +
        (regLine.isNotEmpty ? 12.0 : 0.0) +
        (_pad * 2) +
        2.0;
    final double band1H = band1LeftH < 78.0 ? 78.0 : band1LeftH;

    final bool hasTradeRow =
        invoice.paymentTerms.trim().isNotEmpty ||
        invoice.referenceNoDate.trim().isNotEmpty ||
        invoice.dispatchedThrough.trim().isNotEmpty ||
        invoice.destination.trim().isNotEmpty;
    final bool hasDeliveryTerms = invoice.deliveryTerms.trim().isNotEmpty;
    const double band2RowH = 29.0;
    const double band2CompactRowH = 24.0;
    final double band2H =
        (band2RowH * 2) +
        (hasTradeRow ? band2CompactRowH : 0.0) +
        (hasDeliveryTerms ? 16.0 : 0.0);

    final double halfW = w / 2;
    final double partyInnerW = halfW - (_pad * 2);
    final double receiverH = _measurePartyBlockHeight(
      receiver,
      partyInnerW,
      fonts,
    );
    final double consigneeH = _measurePartyBlockHeight(
      consignee,
      partyInnerW,
      fonts,
    );
    final double band3H = (receiverH > consigneeH ? receiverH : consigneeH)
        .clamp(88.0, 190.0);

    final List<_HsnTaxRow> hsnRows = _buildHsnSummary(
      items: items,
      invoice: invoice,
    );
    const double hsnHeaderH = 22.0;
    const double hsnRowH = 13.0;
    const double hsnTotalH = 14.0;
    final double hsnH = hsnRows.isEmpty
        ? 0.0
        : hsnHeaderH + (hsnRows.length * hsnRowH) + hsnTotalH;

    const double band5H = 138.0;
    const double band6H = 44.0;
    const double band7MinH = 98.0;
    const double headerH = 22.0;
    const double totalRowH = 18.0;

    final bool hasEInvoice =
        invoice.irn.trim().isNotEmpty ||
        invoice.ackNo.trim().isNotEmpty ||
        invoice.ackDate.trim().isNotEmpty ||
        invoice.signedQrCode.trim().isNotEmpty ||
        invoice.ewbNo.trim().isNotEmpty;
    final bool hasQr = invoice.signedQrCode.trim().isNotEmpty;
    // 94pt QR inside a 108pt header strip so ~760-char NIC SignedQRCode JWTs
    // scan cleanly on phones and handheld scanners.
    final double eInvH = hasEInvoice ? (hasQr ? 108.0 : 48.0) : 0.0;

    final double eInvY = 0;
    final double band1Y = eInvH;
    final double band2Y = band1Y + band1H;
    final double band3Y = band2Y + band2H;
    final double band4Y = band3Y + band3H;
    final double tableH =
        (docH - band4Y - band5H - band6H - hsnH - band7MinH).clamp(76.0, 400.0);
    final double band5Y = band4Y + tableH;
    final double band6Y = band5Y + band5H;
    final double hsnY = band6Y + band6H;
    final double band7Y = hsnY + hsnH;
    final double band7H = docH - band7Y;

    // 1. Subtle monochrome surface fills (below watermark).
    g.drawRectangle(
      brush: tintBrush,
      bounds: Rect.fromLTWH(0.5, band2Y + 0.5, w - 1, band2H - 1),
    );
    g.drawRectangle(
      brush: tintBrush,
      bounds: Rect.fromLTWH(0.5, band4Y + 0.5, w - 1, headerH - 0.5),
    );
    g.drawRectangle(
      brush: tintBrush,
      bounds: Rect.fromLTWH(0.5, band6Y + 0.5, w - 1, band6H - 1),
    );

    // 2. Tamper-evident diagonal repeating Company Name watermark (rasterized
    // as a transparent high-DPI PNG bitmap so it cannot be selected/copied).
    if (watermarkPng != null) {
      g.drawImage(PdfBitmap(watermarkPng), Rect.fromLTWH(1, 1, w - 2, docH - 2));
    }

    // 3. Outer frame and top accent strip (strict monochrome black).
    g.drawRectangle(
      brush: blackBrush,
      bounds: Rect.fromLTWH(0, 0, w, 3.0),
    );
    g.drawRectangle(
      pen: outerPen,
      bounds: Rect.fromLTWH(0, 0, w, docH),
    );

    // --- OPTIONAL e-INVOICE STRIP (Only rendered when >₹5 Cr IRN/QR entered) ---
    if (hasEInvoice) {
      g.drawRectangle(
        brush: tintBrush,
        bounds: Rect.fromLTWH(0.5, eInvY + 3.0, w - 1, eInvH - 3.5),
      );
      final double qrSize = hasQr ? 94.0 : 0.0;
      final double textW = hasQr ? (w - qrSize - (_pad * 3)) : (w - (_pad * 2));
      g.drawString(
        invoice.irn.trim().isNotEmpty
            ? 'e-INVOICE  •  Digitally Signed by NIC-IRP'
            : 'e-INVOICE',
        fonts.section,
        brush: blackBrush,
        bounds: Rect.fromLTWH(_pad, eInvY + 8, textW, 11),
      );
      double ey = eInvY + 23;
      if (invoice.irn.trim().isNotEmpty) {
        g.drawString(
          'IRN: ${invoice.irn.trim()}',
          fonts.smallBold,
          brush: blackBrush,
          bounds: Rect.fromLTWH(_pad, ey, textW, 24),
        );
        ey += hasQr ? 24 : 12;
      }
      final String ackLine = <String>[
        if (invoice.ackNo.trim().isNotEmpty) 'Ack No.: ${invoice.ackNo.trim()}',
        if (invoice.ackDate.trim().isNotEmpty)
          'Ack Date: ${DateFormatUtils.displayDdMmYyyy(invoice.ackDate.trim())}',
      ].join('    |    ');
      if (ackLine.isNotEmpty) {
        g.drawString(
          ackLine,
          fonts.small,
          brush: darkBrush,
          bounds: Rect.fromLTWH(_pad, ey, textW, 13),
        );
        ey += 14;
      }
      if (invoice.ewbNo.trim().isNotEmpty) {
        final String ewbLine = <String>[
          'e-Way Bill No.: ${invoice.ewbNo.trim()}',
          if (invoice.ewbDt.trim().isNotEmpty) 'Dt: ${invoice.ewbDt.trim()}',
          if (invoice.ewbValidTill.trim().isNotEmpty)
            'Valid Till: ${invoice.ewbValidTill.trim()}',
        ].join('  |  ');
        g.drawString(
          ewbLine,
          fonts.smallBold,
          brush: darkBrush,
          bounds: Rect.fromLTWH(_pad, ey, textW, 13),
        );
      }
      if (hasQr) {
        final double qrX = w - qrSize - _pad;
        final double qrY = eInvY + 7.0;
        _drawVectorQrCode(
          g: g,
          data: invoice.signedQrCode.trim(),
          bounds: Rect.fromLTWH(qrX, qrY, qrSize, qrSize),
          blackBrush: blackBrush,
          whiteBrush: whiteBrush,
        );
        g.drawRectangle(
          pen: hairPen,
          bounds: Rect.fromLTWH(qrX, qrY, qrSize, qrSize),
        );
      }
      g.drawLine(rulePen, Offset(0, band1Y), Offset(w, band1Y));
    }

    // --- BAND 1: Modern Editorial Seller Header ---
    double hy = band1Y + _pad + 1;
    g.drawString(
      sellerName,
      fonts.title,
      brush: blackBrush,
      bounds: Rect.fromLTWH(_pad, hy, leftHeaderW, sellerNameH),
    );
    hy += sellerNameH;
    g.drawString(
      sellerAddress,
      fonts.body,
      brush: darkBrush,
      bounds: Rect.fromLTWH(_pad, hy, leftHeaderW, sellerAddrH),
    );
    hy += sellerAddrH;
    if (contactLine.isNotEmpty) {
      g.drawString(
        contactLine,
        fonts.small,
        brush: mutedBrush,
        bounds: Rect.fromLTWH(_pad, hy, leftHeaderW, 11.5),
      );
      hy += 11.5;
    }
    if (regLine.isNotEmpty) {
      g.drawString(
        regLine,
        fonts.smallBold,
        brush: darkBrush,
        bounds: Rect.fromLTWH(_pad, hy, leftHeaderW, 11.5),
      );
    }

    // Right header block: GST TAX INVOICE solid black badge + GSTIN.
    final double rhX = w - rightHeaderW - _pad;
    const double badgeH = 22.0;
    final double badgeY = band1Y + _pad + 2;
    g.drawRectangle(
      brush: blackBrush,
      bounds: Rect.fromLTWH(rhX, badgeY, rightHeaderW, badgeH),
    );
    g.drawString(
      'GST TAX INVOICE',
      fonts.badge,
      brush: whiteBrush,
      bounds: Rect.fromLTWH(rhX, badgeY, rightHeaderW, badgeH),
      format: PdfStringFormat(
        alignment: PdfTextAlignment.center,
        lineAlignment: PdfVerticalAlignment.middle,
      ),
    );
    g.drawString(
      copyLabel,
      fonts.label,
      brush: mutedBrush,
      bounds: Rect.fromLTWH(rhX, badgeY + badgeH + 5, rightHeaderW, 10),
      format: PdfStringFormat(alignment: PdfTextAlignment.right),
    );
    g.drawString(
      'GSTIN',
      fonts.label,
      brush: mutedBrush,
      bounds: Rect.fromLTWH(rhX, badgeY + badgeH + 19, rightHeaderW, 9),
      format: PdfStringFormat(alignment: PdfTextAlignment.right),
    );
    g.drawString(
      sellerGstin,
      fonts.bodyBold,
      brush: blackBrush,
      bounds: Rect.fromLTWH(rhX, badgeY + badgeH + 28, rightHeaderW, 13),
      format: PdfStringFormat(alignment: PdfTextAlignment.right),
    );

    g.drawLine(rulePen, Offset(0, band2Y), Offset(w, band2Y));

    // --- BAND 2: Structured 4-Column Metadata Grid ---
    final String posStateName =
        IndianStates.byCode(invoice.placeOfSupply)?.name ??
        invoice.placeOfSupply;
    final List<double> metaWidths = <double>[
      w * 0.28,
      w * 0.22,
      w * 0.28,
      w * 0.22,
    ];
    final List<List<(String, String)>> metaRows = <List<(String, String)>>[
      <(String, String)>[
        ('INVOICE NO.', invoice.invNo),
        ('INVOICE DATE', DateFormatUtils.displayDdMmYyyy(invoice.invDate)),
        ('CHALLAN NO.', _orDash(invoice.challanNo)),
        (
          'CHALLAN DATE',
          _orDash(DateFormatUtils.displayDdMmYyyy(invoice.challanDate)),
        ),
      ],
      <(String, String)>[
        ('PLACE OF SUPPLY', '${invoice.placeOfSupply} - $posStateName'),
        ('VEHICLE NO.', _orDash(invoice.vehicleNo)),
        (
          'SUPPLY DATE & TIME',
          _orDash(DateFormatUtils.displayDdMmYyyy(invoice.supplyDt)),
        ),
        ('TAX TYPE', invoice.taxType == 'IGST' ? 'IGST' : 'CGST + SGST'),
      ],
    ];

    for (int r = 0; r < metaRows.length; r++) {
      final double ry = band2Y + (r * band2RowH);
      if (r == 1) {
        g.drawLine(gridPen, Offset(0, ry), Offset(w, ry));
      }
      double mx = 0;
      for (int c = 0; c < metaRows[r].length; c++) {
        final double cw = metaWidths[c];
        if (c > 0) {
          g.drawLine(hairPen, Offset(mx, ry), Offset(mx, ry + band2RowH));
        }
        final (String label, String value) = metaRows[r][c];
        g.drawString(
          label,
          fonts.label,
          brush: mutedBrush,
          bounds: Rect.fromLTWH(mx + _pad, ry + 5, cw - (_pad * 1.6), 9),
        );
        g.drawString(
          value,
          fonts.bodyBold,
          brush: blackBrush,
          bounds: Rect.fromLTWH(mx + _pad, ry + 14, cw - (_pad * 1.6), 12),
        );
        mx += cw;
      }
    }

    double extraMetaY = band2Y + (band2RowH * 2);
    if (hasTradeRow) {
      g.drawLine(gridPen, Offset(0, extraMetaY), Offset(w, extraMetaY));
      final List<(String, String)> tradeCells = <(String, String)>[
        ('MODE / TERMS OF PAYMENT', _orDash(invoice.paymentTerms)),
        ('REFERENCE NO. & DATE', _orDash(invoice.referenceNoDate)),
        ('DISPATCHED THROUGH', _orDash(invoice.dispatchedThrough)),
        ('DESTINATION', _orDash(invoice.destination)),
      ];
      double tx = 0;
      for (int c = 0; c < tradeCells.length; c++) {
        final double cw = metaWidths[c];
        if (c > 0) {
          g.drawLine(
            hairPen,
            Offset(tx, extraMetaY),
            Offset(tx, extraMetaY + band2CompactRowH),
          );
        }
        g.drawString(
          tradeCells[c].$1,
          fonts.label,
          brush: mutedBrush,
          bounds: Rect.fromLTWH(tx + _pad, extraMetaY + 3, cw - (_pad * 1.5), 8),
        );
        g.drawString(
          tradeCells[c].$2,
          fonts.smallBold,
          brush: blackBrush,
          bounds: Rect.fromLTWH(
            tx + _pad,
            extraMetaY + 11.5,
            cw - (_pad * 1.5),
            11,
          ),
        );
        tx += cw;
      }
      extraMetaY += band2CompactRowH;
    }
    if (hasDeliveryTerms) {
      g.drawLine(gridPen, Offset(0, extraMetaY), Offset(w, extraMetaY));
      g.drawString(
        'TERMS OF DELIVERY: ',
        fonts.label,
        brush: mutedBrush,
        bounds: Rect.fromLTWH(_pad, extraMetaY + 3, 72, 10),
      );
      g.drawString(
        invoice.deliveryTerms.trim(),
        fonts.smallBold,
        brush: blackBrush,
        bounds: Rect.fromLTWH(_pad + 68, extraMetaY + 2.5, w - _pad * 2 - 68, 11),
      );
    }
    g.drawLine(rulePen, Offset(0, band3Y), Offset(w, band3Y));

    // --- BAND 3: Receiver & Consignee (Exact 50/50 Split, Full Wrapping) ---
    g.drawLine(gridPen, Offset(halfW, band3Y), Offset(halfW, band4Y));
    _drawPartyBlock(
      g,
      title: 'BILLED TO (RECEIVER)',
      party: receiver,
      bounds: Rect.fromLTWH(_pad, band3Y + _pad - 1, partyInnerW, band3H - (_pad * 1.5)),
      fonts: fonts,
      blackBrush: blackBrush,
      darkBrush: darkBrush,
      mutedBrush: mutedBrush,
      hairPen: hairPen,
    );
    _drawPartyBlock(
      g,
      title: 'SHIPPED TO (CONSIGNEE)',
      party: consignee,
      bounds: Rect.fromLTWH(
        halfW + _pad,
        band3Y + _pad - 1,
        partyInnerW,
        band3H - (_pad * 1.5),
      ),
      fonts: fonts,
      blackBrush: blackBrush,
      darkBrush: darkBrush,
      mutedBrush: mutedBrush,
      hairPen: hairPen,
    );
    g.drawLine(rulePen, Offset(0, band4Y), Offset(w, band4Y));

    // --- BAND 4: Line Items Table (9 Columns, dedicated PO Date) ---
    final List<double> colWidths = <double>[
      w * 0.045, // SL
      w * 0.140, // PO NO.
      w * 0.090, // PO DATE
      w * 0.240, // DESCRIPTION
      w * 0.065, // HSN
      w * 0.125, // QUANTITY
      w * 0.065, // UNIT
      w * 0.120, // RATE
      w * 0.110, // AMOUNT
    ];
    final List<String> headers = <String>[
      'SL',
      'PO NO.',
      'PO DATE',
      'DESCRIPTION',
      'HSN',
      'QUANTITY',
      'UNIT',
      'RATE',
      'AMOUNT',
    ];
    final List<PdfTextAlignment> headerAligns = <PdfTextAlignment>[
      PdfTextAlignment.center,
      PdfTextAlignment.left,
      PdfTextAlignment.center,
      PdfTextAlignment.left,
      PdfTextAlignment.center,
      PdfTextAlignment.center,
      PdfTextAlignment.center,
      PdfTextAlignment.right,
      PdfTextAlignment.right,
    ];

    double cx = 0;
    for (int i = 0; i < headers.length; i++) {
      g.drawString(
        headers[i],
        fonts.section,
        brush: blackBrush,
        bounds: Rect.fromLTWH(cx + 5, band4Y + 2, colWidths[i] - 10, headerH - 2),
        format: PdfStringFormat(
          alignment: headerAligns[i],
          lineAlignment: PdfVerticalAlignment.middle,
        ),
      );
      cx += colWidths[i];
      if (i < headers.length - 1) {
        g.drawLine(hairPen, Offset(cx, band4Y), Offset(cx, band5Y));
      }
    }
    g.drawLine(rulePen, Offset(0, band4Y + headerH), Offset(w, band4Y + headerH));

    // Compute Total Quantity when all line items share a single non-empty unit.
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
      final String qtyWords = IndianWords.formatQuantityWords(qtyDec, item.unit);
      final String rateWords = IndianWords.formatRateWords(item.ratePaise);
      final String qtyCell = '${item.qtyDecimal} ${item.unit}\n$qtyWords';
      final String rateCell =
          'RS.${IndianCurrency.formatPaise(item.ratePaise)}\n$rateWords';
      final String amountCell = IndianCurrency.formatPaise(item.amountPaise);
      final String slText = item.slNo.toString().padLeft(2, '0');

      final (String poNo, String poDate) = _splitOrderNoAndDate(
        item.orderNoDate,
      );
      final List<String> cells = <String>[
        slText,
        _orDash(poNo),
        _orDash(poDate),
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
        PdfTextAlignment.center,
        PdfTextAlignment.left,
        PdfTextAlignment.center,
        PdfTextAlignment.center,
        PdfTextAlignment.center,
        PdfTextAlignment.right,
        PdfTextAlignment.right,
      ];

      double maxRowHeight = 26;
      for (int c = 0; c < cells.length; c++) {
        final PdfFont f = c == 3 || c == 5 || c == 7 ? fonts.small : fonts.body;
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
        final PdfFont f = c == 8
            ? fonts.bodyBold
            : (c == 3 || c == 5 || c == 7 ? fonts.small : fonts.body);
        g.drawString(
          cells[c],
          f,
          brush: c == 1 || c == 2 || c == 3 ? blackBrush : darkBrush,
          bounds: Rect.fromLTWH(
            cellX + 4,
            rowY,
            colWidths[c] - 8,
            band5Y - rowY - 4,
          ),
          format: PdfStringFormat(alignment: aligns[c]),
        );
        cellX += colWidths[c];
      }
      rowY += maxRowHeight + 9;
      if (idx < items.length - 1 && rowY < itemsBottomY - 6) {
        g.drawLine(gridPen, Offset(0, rowY - 4), Offset(w, rowY - 4));
      }
    }

    if (uniformUnit != null) {
      g.drawRectangle(
        brush: tintBrush,
        bounds: Rect.fromLTWH(0.5, itemsBottomY + 0.5, w - 1, totalRowH - 0.5),
      );
      g.drawLine(gridPen, Offset(0, itemsBottomY), Offset(w, itemsBottomY));
      final double descLeft = colWidths[0] + colWidths[1] + colWidths[2];
      final double qtyLeft = descLeft + colWidths[3] + colWidths[4];
      g.drawString(
        'Total Qty',
        fonts.section,
        brush: blackBrush,
        bounds: Rect.fromLTWH(descLeft + 4, itemsBottomY, colWidths[3] - 8, totalRowH),
        format: PdfStringFormat(
          alignment: PdfTextAlignment.right,
          lineAlignment: PdfVerticalAlignment.middle,
        ),
      );
      g.drawString(
        '$totalQty $uniformUnit',
        fonts.bodyBold,
        brush: blackBrush,
        bounds: Rect.fromLTWH(qtyLeft + 4, itemsBottomY, colWidths[5] - 8, totalRowH),
        format: PdfStringFormat(
          alignment: PdfTextAlignment.center,
          lineAlignment: PdfVerticalAlignment.middle,
        ),
      );
    }

    g.drawLine(rulePen, Offset(0, band5Y), Offset(w, band5Y));

    // --- BAND 5: Bank Details (Left 50%) & Tax Summary (Right 50%) ---
    g.drawLine(gridPen, Offset(halfW, band5Y), Offset(halfW, band6Y));
    g.drawString(
      'BANK DETAILS',
      fonts.section,
      brush: blackBrush,
      bounds: Rect.fromLTWH(_pad, band5Y + 7, partyInnerW, 11),
    );
    g.drawLine(
      hairPen,
      Offset(_pad, band5Y + 18),
      Offset(halfW - _pad, band5Y + 18),
    );

    final String holderName = _str(seller, 'account_holder_name').trim();
    final List<(String, String)> bankRows = <(String, String)>[
      ('A/c Holder', holderName.isNotEmpty ? holderName : sellerName),
      ('Bank Name', _str(seller, 'bank_name')),
      ('Branch', _str(seller, 'branch_name')),
      ('Account No.', _str(seller, 'account_no')),
      ('IFSC Code', _str(seller, 'ifsc')),
      ('MICR Code', _str(seller, 'micr')),
      ('PAN No.', sellerPan),
    ];
    for (int i = 0; i < bankRows.length; i++) {
      final double ry = band5Y + 23 + (i * 14.5);
      g.drawString(
        bankRows[i].$1,
        fonts.smallBold,
        brush: mutedBrush,
        bounds: Rect.fromLTWH(_pad, ry, 54, 12.5),
      );
      g.drawString(
        ': ${_orDash(bankRows[i].$2)}',
        fonts.bodyBold,
        brush: blackBrush,
        bounds: Rect.fromLTWH(_pad + 54, ry, partyInnerW - 54, 12.5),
      );
    }

    // Right column: tax & net payable summary.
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
          brush: tintBrush,
          bounds: Rect.fromLTWH(halfW + 0.5, ry, halfW - 1, totRowH),
        );
        g.drawLine(gridPen, Offset(halfW, ry), Offset(w, ry));
        g.drawLine(gridPen, Offset(halfW, ry + totRowH), Offset(w, ry + totRowH));
      }
      final PdfFont f = bold ? fonts.bodyBold : fonts.body;
      g.drawString(
        label,
        f,
        brush: bold ? blackBrush : darkBrush,
        bounds: Rect.fromLTWH(halfW + _pad, ry, (halfW * 0.62) - _pad, totRowH),
        format: PdfStringFormat(lineAlignment: PdfVerticalAlignment.middle),
      );
      g.drawString(
        val,
        f,
        brush: bold ? blackBrush : darkBrush,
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

    // Solid black high-contrast Net Amount bar.
    const double netBarH = 20.0;
    final double netBarY = band6Y - netBarH;
    g.drawRectangle(
      brush: blackBrush,
      bounds: Rect.fromLTWH(halfW, netBarY, halfW, netBarH),
    );
    g.drawString(
      'NET AMOUNT (Rs.)',
      fonts.badge,
      brush: whiteBrush,
      bounds: Rect.fromLTWH(halfW + _pad, netBarY, halfW * 0.56 - _pad, netBarH),
      format: PdfStringFormat(lineAlignment: PdfVerticalAlignment.middle),
    );
    g.drawString(
      IndianCurrency.formatPaise(finalNetPaise),
      fonts.badge,
      brush: whiteBrush,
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

    g.drawLine(rulePen, Offset(0, band6Y), Offset(w, band6Y));

    // --- BAND 6: Amount in Words, E. & O.E., and Tax Amount in Words ---
    final String netWords = IndianWords.formatCurrencyWords(finalNetPaise);
    final int totalTaxPaise =
        invoice.igstPaise + invoice.cgstPaise + invoice.sgstPaise;
    final String taxWords = IndianWords.formatCurrencyWords(totalTaxPaise);
    g.drawString(
      'AMOUNT CHARGEABLE (IN WORDS)',
      fonts.label,
      brush: mutedBrush,
      bounds: Rect.fromLTWH(_pad, band6Y + 4, w - 80, 9),
    );
    g.drawString(
      'E. & O.E.',
      fonts.label,
      brush: darkBrush,
      bounds: Rect.fromLTWH(w - 68, band6Y + 4, 60, 9),
      format: PdfStringFormat(alignment: PdfTextAlignment.right),
    );
    g.drawString(
      'Rupees : $netWords',
      fonts.bodyBold,
      brush: blackBrush,
      bounds: Rect.fromLTWH(_pad, band6Y + 13, w - (_pad * 2), 13.5),
    );
    g.drawString(
      'Tax Amount (in words) : $taxWords',
      fonts.smallBold,
      brush: darkBrush,
      bounds: Rect.fromLTWH(_pad, band6Y + 28, w - (_pad * 2), 12),
    );

    // --- HSN/SAC TAX SUMMARY TABLE ---
    if (hsnRows.isNotEmpty) {
      g.drawLine(rulePen, Offset(0, hsnY), Offset(w, hsnY));
      _drawHsnSummaryTable(
        g: g,
        y: hsnY,
        width: w,
        headerH: hsnHeaderH,
        rowH: hsnRowH,
        totalH: hsnTotalH,
        rows: hsnRows,
        invoice: invoice,
        isIgst: isIgst,
        stateTaxLabel: stateTaxLabel,
        halfPct: halfPct,
        fullPct: fullPct,
        fonts: fonts,
        blackBrush: blackBrush,
        darkBrush: darkBrush,
        tintBrush: tintBrush,
        gridPen: gridPen,
        hairPen: hairPen,
      );
    }

    g.drawLine(rulePen, Offset(0, band7Y), Offset(w, band7Y));

    // --- BAND 7: Declaration, Enclosures & Dedicated Signature Box ---
    final double sigColW = _signatureBoxWidth + (_pad * 2);
    final double declColW = w - sigColW;
    final String declaration = _str(seller, 'declaration').trim();
    final String signatoryTitle = _str(seller, 'signatory_title').trim();

    g.drawLine(
      hairPen,
      Offset(declColW, band7Y),
      Offset(declColW, docH),
    );

    g.drawString(
      'DECLARATION',
      fonts.section,
      brush: blackBrush,
      bounds: Rect.fromLTWH(_pad, band7Y + 8, declColW - (_pad * 2), 10),
    );
    g.drawString(
      declaration,
      fonts.small,
      brush: darkBrush,
      bounds: Rect.fromLTWH(_pad, band7Y + 20, declColW - (_pad * 2), 40),
    );
    g.drawString(
      'Packing    : ${_orDash(invoice.packingNote)}',
      fonts.smallBold,
      brush: darkBrush,
      bounds: Rect.fromLTWH(_pad, band7Y + 58, declColW - (_pad * 2), 13),
    );
    g.drawString(
      'Enclosures : ${_orDash(invoice.enclosures)}',
      fonts.smallBold,
      brush: darkBrush,
      bounds: Rect.fromLTWH(_pad, band7Y + 72, declColW - (_pad * 2), 13),
    );

    final double sigLeft = w - _signatureBoxWidth - _pad;
    final double forHeight = _measureHeight(
      'For $sellerName',
      fonts.bodyBold,
      _signatureBoxWidth,
    ).clamp(13.0, 26.0);
    g.drawString(
      'For $sellerName',
      fonts.bodyBold,
      brush: blackBrush,
      bounds: Rect.fromLTWH(
        declColW + 6,
        band7Y + 8,
        sigColW - 12,
        forHeight,
      ),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );

    final Rect sigBounds = Rect.fromLTWH(
      sigLeft,
      band7Y + 10 + forHeight,
      _signatureBoxWidth,
      _signatureBoxHeight,
    );
    final PdfPen guidePen = PdfPen(_borderSubtle, width: 0.65)
      ..dashStyle = PdfDashStyle.dash;
    g.drawRectangle(pen: guidePen, bounds: sigBounds);

    g.drawString(
      signatoryTitle,
      fonts.bodyBold,
      brush: blackBrush,
      bounds: Rect.fromLTWH(
        sigLeft,
        sigBounds.bottom + 5,
        _signatureBoxWidth,
        (band7H - (sigBounds.bottom - band7Y) - 6).clamp(12.0, 22.0),
      ),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );

    // --- Micro Footer Strip (outside frame, uniform spacing) ---
    g.drawString(
      'Computer Generated GST Tax Invoice  •  All dates in DD/MM/YYYY format',
      fonts.footer,
      brush: mutedBrush,
      bounds: Rect.fromLTWH(2, docH + 4, w * 0.75, 11),
    );
    g.drawString(
      'Page $pageNumber of $totalPages',
      fonts.footer,
      brush: mutedBrush,
      bounds: Rect.fromLTWH(w * 0.75, docH + 4, w * 0.25 - 2, 11),
      format: PdfStringFormat(alignment: PdfTextAlignment.right),
    );

    return sigBounds;
  }

  /// Renders a crisp, resolution-independent vector QR code (ISO/IEC 18004)
  /// offline inside [bounds] using `package:qr`.
  static void _drawVectorQrCode({
    required PdfGraphics g,
    required String data,
    required Rect bounds,
    required PdfBrush blackBrush,
    required PdfBrush whiteBrush,
  }) {
    try {
      final QrCode qr = QrCode.fromData(
        data: data,
        errorCorrectLevel: QrErrorCorrectLevel.L,
      );
      final QrImage image = QrImage(qr);
      final int count = image.moduleCount;
      // Quiet zone of 2 modules on every side for reliable scanner reads.
      final int totalModules = count + 4;
      final double moduleSize = bounds.width / totalModules;

      g.drawRectangle(brush: whiteBrush, bounds: bounds);
      for (int row = 0; row < count; row++) {
        for (int col = 0; col < count; col++) {
          if (image.isDark(row, col)) {
            g.drawRectangle(
              brush: blackBrush,
              bounds: Rect.fromLTWH(
                bounds.left + ((col + 2) * moduleSize),
                bounds.top + ((row + 2) * moduleSize),
                moduleSize + 0.05,
                moduleSize + 0.05,
              ),
            );
          }
        }
      }
    } catch (_) {
      // If payload exceeds QR capacity, leave quiet box rather than crashing PDF export.
      g.drawRectangle(brush: whiteBrush, bounds: bounds);
    }
  }

  static int _computeRoundOffPaise(int netPaise) {
    final int rem = netPaise % 100;
    if (rem == 0) {
      return 0;
    }
    return rem >= 50 ? (100 - rem) : -rem;
  }

  /// Groups invoice line items by `(HSN/SAC, effective gstBps)` and allocates
  /// forwarding, freight, and GST using exact integer paise (`BigInt`) so
  /// mixed-rate invoices (e.g., 12% + 18%) display true per-rate rows whose
  /// column totals match the invoice header to the exact paisa.
  static List<_HsnTaxRow> _buildHsnSummary({
    required List<InvoiceItemRecord> items,
    required InvoiceRecord invoice,
  }) {
    if (items.isEmpty) {
      return const <_HsnTaxRow>[];
    }
    final Map<(String, int), int> baseByKey = <(String, int), int>{};
    for (final InvoiceItemRecord item in items) {
      final String hsn = item.hsnCode.trim().isEmpty ? '—' : item.hsnCode.trim();
      final int rateBps = item.gstBps ?? invoice.gstBps;
      final (String, int) key = (hsn, rateBps);
      baseByKey[key] = (baseByKey[key] ?? 0) + item.amountPaise;
    }

    // Cap at 4 rows (top 3 + "Others") so the summary stays compact on A4.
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

    // Weight tax allocation by `(taxableShare * rowGstBps)` so mixed-rate
    // invoices allocate exact per-rate taxes matching the header total.
    final List<int> taxWeights = List<int>.generate(
      entries.length,
      (int i) => taxableShares[i] * entries[i].key.$2,
    );
    final List<int> cgstShares = allocate(invoice.cgstPaise, taxWeights);
    final List<int> sgstShares = allocate(invoice.sgstPaise, taxWeights);
    final List<int> igstShares = allocate(invoice.igstPaise, taxWeights);

    return List<_HsnTaxRow>.generate(entries.length, (int i) {
      return _HsnTaxRow(
        hsn: entries[i].key.$1,
        gstBps: entries[i].key.$2,
        taxablePaise: taxableShares[i],
        cgstPaise: cgstShares[i],
        sgstPaise: sgstShares[i],
        igstPaise: igstShares[i],
      );
    });
  }

  static void _drawHsnSummaryTable({
    required PdfGraphics g,
    required double y,
    required double width,
    required double headerH,
    required double rowH,
    required double totalH,
    required List<_HsnTaxRow> rows,
    required InvoiceRecord invoice,
    required bool isIgst,
    required String stateTaxLabel,
    required String halfPct,
    required String fullPct,
    required _InvoiceFonts fonts,
    required PdfBrush blackBrush,
    required PdfBrush darkBrush,
    required PdfBrush tintBrush,
    required PdfPen gridPen,
    required PdfPen hairPen,
  }) {
    final double tableBottom = y + headerH + (rows.length * rowH) + totalH;
    g.drawRectangle(
      brush: tintBrush,
      bounds: Rect.fromLTWH(0.5, y + 0.5, width - 1, headerH - 0.5),
    );
    g.drawRectangle(
      brush: tintBrush,
      bounds: Rect.fromLTWH(
        0.5,
        tableBottom - totalH + 0.5,
        width - 1,
        totalH - 0.5,
      ),
    );

    final List<double> cols = isIgst
        ? <double>[
            width * 0.24, // HSN/SAC
            width * 0.22, // Taxable Value
            width * 0.12, // IGST Rate
            width * 0.20, // IGST Amount
            width * 0.22, // Total Tax Amount
          ]
        : <double>[
            width * 0.18, // HSN/SAC
            width * 0.18, // Taxable Value
            width * 0.08, // CGST %
            width * 0.13, // CGST Amt
            width * 0.08, // SGST/UTGST %
            width * 0.13, // SGST/UTGST Amt
            width * 0.22, // Total Tax Amount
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
        brush: blackBrush,
        bounds: Rect.fromLTWH(cx + 3, y + 1, cols[c] - 6, headerH - 2),
        format: PdfStringFormat(
          alignment: c == 0 ? PdfTextAlignment.left : PdfTextAlignment.right,
          lineAlignment: PdfVerticalAlignment.middle,
        ),
      );
      cx += cols[c];
      if (c < cols.length - 1) {
        g.drawLine(hairPen, Offset(cx, y), Offset(cx, tableBottom));
      }
    }
    g.drawLine(gridPen, Offset(0, y + headerH), Offset(width, y + headerH));

    for (int r = 0; r < rows.length; r++) {
      final _HsnTaxRow row = rows[r];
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
          brush: c == 0 ? blackBrush : darkBrush,
          bounds: Rect.fromLTWH(rx + 3, ry, cols[c] - 6, rowH),
          format: PdfStringFormat(
            alignment: c == 0 ? PdfTextAlignment.left : PdfTextAlignment.right,
            lineAlignment: PdfVerticalAlignment.middle,
          ),
        );
        rx += cols[c];
      }
      if (r < rows.length - 1) {
        g.drawLine(hairPen, Offset(0, ry + rowH), Offset(width, ry + rowH));
      }
    }

    final double ty = tableBottom - totalH;
    g.drawLine(gridPen, Offset(0, ty), Offset(width, ty));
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
        brush: blackBrush,
        bounds: Rect.fromLTWH(tx + 3, ty, cols[c] - 6, totalH),
        format: PdfStringFormat(
          alignment: c == 0 ? PdfTextAlignment.left : PdfTextAlignment.right,
          lineAlignment: PdfVerticalAlignment.middle,
        ),
      );
      tx += cols[c];
    }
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

  static Future<Uint8List?> _renderWatermarkPng({
    required String companyName,
    required Size area,
  }) async {
    final String label = companyName.length > 34
        ? companyName.substring(0, 34)
        : companyName;
    const double scale = 2.0; // Crisp print quality (~144–200+ DPI bitmap)
    final int pxW = (area.width * scale).ceil();
    final int pxH = (area.height * scale).ceil();

    try {
      String fontFamily = 'Calibri';
      if (!_watermarkFontLoaded) {
        final File boldFile = File(r'C:\Windows\Fonts\calibrib.ttf');
        if (boldFile.existsSync()) {
          final Uint8List fontBytes = await boldFile.readAsBytes();
          await ui.loadFontFromList(
            fontBytes,
            fontFamily: _watermarkFontFamily,
          );
          _watermarkFontLoaded = true;
        }
      }
      if (_watermarkFontLoaded) {
        fontFamily = _watermarkFontFamily;
      }

      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final ui.Canvas canvas = ui.Canvas(
        recorder,
        Rect.fromLTWH(0, 0, pxW.toDouble(), pxH.toDouble()),
      );
      canvas.scale(scale, scale);

      final ui.ParagraphBuilder builder =
          ui.ParagraphBuilder(
              ui.ParagraphStyle(
                fontFamily: fontFamily,
                fontSize: 15,
                fontWeight: ui.FontWeight.bold,
              ),
            )
            ..pushStyle(
              ui.TextStyle(
                color: const ui.Color(0x0E000000), // ~5.5% black alpha
                fontFamily: fontFamily,
                fontSize: 15,
                fontWeight: ui.FontWeight.bold,
              ),
            )
            ..addText(label);
      final ui.Paragraph paragraph = builder.build()
        ..layout(const ui.ParagraphConstraints(width: 420));

      final double textW = paragraph.maxIntrinsicWidth.clamp(100.0, 400.0);
      final double textH = paragraph.height;
      final double stepX = (textW + 64).clamp(165.0, 290.0);
      const double stepY = 112.0;

      canvas
        ..clipRect(Rect.fromLTWH(0, 0, area.width, area.height))
        ..translate(area.width / 2, area.height / 2)
        ..rotate(-32 * math.pi / 180);

      final double spanX = area.width * 1.15;
      final double spanY = area.height * 1.15;
      int row = 0;
      for (double y = -spanY; y <= spanY; y += stepY) {
        final double offsetX = row.isOdd ? stepX / 2 : 0;
        for (double x = -spanX + offsetX; x <= spanX; x += stepX) {
          canvas.drawParagraph(paragraph, Offset(x, y - (textH / 2)));
        }
        row++;
      }

      final ui.Picture picture = recorder.endRecording();
      final ui.Image image = await picture.toImage(pxW, pxH);
      final ByteData? data = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      image.dispose();
      picture.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      // Never fail invoice generation if offscreen rasterization is unavailable.
      return null;
    }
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
    double total = (_pad * 2) + 15; // padding + section header + rule
    final String name = _str(party, 'name');
    final String addr = _str(party, 'address');
    final String state = _str(party, 'state_name');
    final String code = _str(party, 'state_code');
    final String gstin = _str(party, 'gstin');
    final String div = _str(party, 'railway_division');
    final String phone = _str(party, 'phone');
    final String email = _str(party, 'email');

    total += _measureHeight(name, fonts.bodyBold, width);
    total += _measureHeight(addr, fonts.small, width);
    total += _measureHeight('State: $state ($code)', fonts.body, width);
    total += _measureHeight('GSTIN: $gstin', fonts.bodyBold, width);
    if (div.isNotEmpty) {
      total += _measureHeight('Railway Division: $div', fonts.small, width);
    }
    if (phone.isNotEmpty || email.isNotEmpty) {
      total += _measureHeight('$phone | $email', fonts.small, width);
    }
    return total + 6;
  }

  static void _drawPartyBlock(
    PdfGraphics g, {
    required String title,
    required Map<String, Object?> party,
    required Rect bounds,
    required _InvoiceFonts fonts,
    required PdfBrush blackBrush,
    required PdfBrush darkBrush,
    required PdfBrush mutedBrush,
    required PdfPen hairPen,
  }) {
    double py = bounds.top;
    g.drawString(
      title,
      fonts.section,
      brush: blackBrush,
      bounds: Rect.fromLTWH(bounds.left, py, bounds.width, 10),
    );
    py += 11;
    g.drawLine(
      hairPen,
      Offset(bounds.left, py),
      Offset(bounds.left + bounds.width, py),
    );
    py += 4;

    final String name = _str(party, 'name').trim();
    final String addr = _str(party, 'address').trim();
    final String state = _str(party, 'state_name').trim();
    final String stateCode = _str(party, 'state_code').trim();
    final String gstin = _str(party, 'gstin').trim();
    final String div = _str(party, 'railway_division').trim();
    final String phone = _str(party, 'phone').trim();
    final String email = _str(party, 'email').trim();

    final List<(String, PdfFont, PdfBrush)> lines =
        <(String, PdfFont, PdfBrush)>[
          (name, fonts.bodyBold, blackBrush),
          if (addr.isNotEmpty) (addr, fonts.small, darkBrush),
          (
            'State: $state${stateCode.isNotEmpty ? ' (Code: $stateCode)' : ''}',
            fonts.body,
            darkBrush,
          ),
          ('GSTIN: ${_orDash(gstin)}', fonts.bodyBold, blackBrush),
          if (div.isNotEmpty) ('Railway Division: $div', fonts.smallBold, darkBrush),
          if (phone.isNotEmpty || email.isNotEmpty)
            (
              <String>[
                if (phone.isNotEmpty) 'Ph: $phone',
                if (email.isNotEmpty) email,
              ].join('  |  '),
              fonts.small,
              mutedBrush,
            ),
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

  static (String poNo, String poDate) _splitOrderNoAndDate(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return ('', '');
    }
    final RegExpMatch? match = RegExp(
      r'^(.*?)\s*DT\.?\s*(\d{1,2}[-./]\d{1,2}[-./]\d{4})\.?$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (match != null) {
      return (
        match.group(1)!.trim(),
        DateFormatUtils.displayDdMmYyyy(match.group(2)!),
      );
    }
    if (DateFormatUtils.tryParseDate(trimmed) != null) {
      return ('', DateFormatUtils.displayDdMmYyyy(trimmed));
    }
    return (trimmed, '');
  }

  static String _orDash(String value) {
    final String t = value.trim();
    return t.isEmpty ? '—' : t;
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
