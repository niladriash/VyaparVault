import 'dart:typed_data';
import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../core/constants/indian_states.dart';
import '../../data/models/invoice_record.dart';
import 'invoice/invoice_pdf_header_parties.dart';
import 'invoice/invoice_pdf_hsn_summary.dart';
import 'invoice/invoice_pdf_items_totals.dart';
import 'invoice/invoice_pdf_theme.dart';
import 'invoice/invoice_pdf_watermark.dart';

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

/// Builds modern, monochrome (black & white), print-ready A4 GST Tax Invoice
/// PDFs with a diagonal repeating company-name watermark for tamper resistance.
///
/// Delegates section rendering to focused helpers under `services/pdf/invoice/`.
abstract final class PdfInvoiceBuilder {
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
    final Map<String, Object?> seller = InvoicePdfHelpers.decodeSnapshot(
      invoice.sellerSnapshotJson,
    );
    final Map<String, Object?> receiver = InvoicePdfHelpers.decodeSnapshot(
      invoice.receiverSnapshotJson,
    );
    final Map<String, Object?> consignee = InvoicePdfHelpers.decodeSnapshot(
      invoice.consigneeSnapshotJson,
    );

    final PdfDocument document = PdfDocument();
    try {
      document.pageSettings
        ..size = InvoicePdfLayout.a4Size
        ..margins.all = InvoicePdfLayout.margin;

      final InvoicePdfFonts fonts = InvoicePdfFonts.load();
      final InvoicePdfPalette palette = InvoicePdfPalette();
      final String sellerName = InvoicePdfHelpers.str(
        seller,
        'name',
      ).trim().toUpperCase();
      final Size wmArea = Size(
        InvoicePdfLayout.a4Size.width - (InvoicePdfLayout.margin * 2),
        InvoicePdfLayout.a4Size.height -
            (InvoicePdfLayout.margin * 2) -
            InvoicePdfLayout.footerStripH,
      );
      final Uint8List? watermarkPng = includeWatermark
          ? await InvoicePdfWatermark.renderWatermarkPng(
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
          palette: palette,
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

      return BuiltInvoicePdf(
        bytes: Uint8List.fromList(rawBytes),
        signatureBounds: firstSigBounds,
        signaturePageIndex: 0,
      );
    } finally {
      document.dispose();
    }
  }

  static Rect _renderInvoicePage({
    required PdfPage page,
    required InvoiceRecord invoice,
    required List<InvoiceItemRecord> items,
    required Map<String, Object?> seller,
    required Map<String, Object?> receiver,
    required Map<String, Object?> consignee,
    required InvoicePdfFonts fonts,
    required InvoicePdfPalette palette,
    required Uint8List? watermarkPng,
    required String copyLabel,
    required int pageNumber,
    required int totalPages,
    required bool roundOffToRupee,
  }) {
    final PdfGraphics g = page.graphics;
    final Size clientSize = page.getClientSize();
    final double w = clientSize.width;
    final double docH = clientSize.height - InvoicePdfLayout.footerStripH;
    const double pad = InvoicePdfLayout.pad;

    final String sellerName = InvoicePdfHelpers.str(
      seller,
      'name',
    ).trim().toUpperCase();
    final String sellerAddress = InvoicePdfHelpers.str(
      seller,
      'address',
    ).trim();
    final String sellerState = InvoicePdfHelpers.str(
      seller,
      'state_name',
    ).trim();
    final String sellerStateCode = InvoicePdfHelpers.str(
      seller,
      'state_code',
    ).trim();
    final String sellerEmail = InvoicePdfHelpers.str(seller, 'email').trim();
    final String sellerPhone = InvoicePdfHelpers.str(seller, 'phone').trim();
    final String sellerGstin = InvoicePdfHelpers.str(seller, 'gstin').trim();
    final String sellerPan = InvoicePdfHelpers.str(seller, 'pan').trim();

    const double rightHeaderW = 166.0;
    final double leftHeaderW = w - rightHeaderW - (pad * 4);
    final double sellerNameH = InvoicePdfHelpers.measureHeight(
      sellerName,
      fonts.title,
      leftHeaderW,
    ).clamp(18.0, 44.0);
    final double sellerAddrH = InvoicePdfHelpers.measureHeight(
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
        (pad * 2) +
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

    final double partyInnerW = (w / 2) - (pad * 2);
    final double receiverH = InvoicePdfHeaderParties.measurePartyBlockHeight(
      receiver,
      partyInnerW,
      fonts,
    );
    final double consigneeH = InvoicePdfHeaderParties.measurePartyBlockHeight(
      consignee,
      partyInnerW,
      fonts,
    );
    final double band3H = (receiverH > consigneeH ? receiverH : consigneeH)
        .clamp(88.0, 190.0);

    final List<HsnTaxRow> hsnRows = InvoicePdfHsnSummary.build(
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
    final double eInvH = hasEInvoice ? (hasQr ? 108.0 : 48.0) : 0.0;

    const double eInvY = 0;
    final double band1Y = eInvH;
    final double band2Y = band1Y + band1H;
    final double band3Y = band2Y + band2H;
    final double band4Y = band3Y + band3H;
    final double tableH = (docH - band4Y - band5H - band6H - hsnH - band7MinH)
        .clamp(76.0, 400.0);
    final double band5Y = band4Y + tableH;
    final double band6Y = band5Y + band5H;
    final double hsnY = band6Y + band6H;
    final double band7Y = hsnY + hsnH;
    final double band7H = docH - band7Y;

    // Subtle monochrome surface tints below watermark.
    g.drawRectangle(
      brush: palette.tintBrush,
      bounds: Rect.fromLTWH(0.5, band2Y + 0.5, w - 1, band2H - 1),
    );
    g.drawRectangle(
      brush: palette.tintBrush,
      bounds: Rect.fromLTWH(0.5, band4Y + 0.5, w - 1, headerH - 0.5),
    );
    g.drawRectangle(
      brush: palette.tintBrush,
      bounds: Rect.fromLTWH(0.5, band6Y + 0.5, w - 1, band6H - 1),
    );
    if (watermarkPng != null) {
      g.drawImage(
        PdfBitmap(watermarkPng),
        Rect.fromLTWH(1, 1, w - 2, docH - 2),
      );
    }
    g.drawRectangle(
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(0, 0, w, 3.0),
    );
    g.drawRectangle(
      pen: palette.outerPen,
      bounds: Rect.fromLTWH(0, 0, w, docH),
    );

    if (hasEInvoice) {
      InvoicePdfHeaderParties.drawEinvoiceStrip(
        g: g,
        invoice: invoice,
        eInvY: eInvY,
        eInvH: eInvH,
        width: w,
        hasQr: hasQr,
        fonts: fonts,
        palette: palette,
      );
    }

    InvoicePdfHeaderParties.drawSellerHeader(
      g: g,
      band1Y: band1Y,
      band2Y: band2Y,
      width: w,
      leftHeaderW: leftHeaderW,
      rightHeaderW: rightHeaderW,
      sellerName: sellerName,
      sellerAddress: sellerAddress,
      contactLine: contactLine,
      regLine: regLine,
      sellerGstin: sellerGstin,
      sellerNameH: sellerNameH,
      sellerAddrH: sellerAddrH,
      copyLabel: copyLabel,
      fonts: fonts,
      palette: palette,
    );

    InvoicePdfHeaderParties.drawMetaGrid(
      g: g,
      invoice: invoice,
      band2Y: band2Y,
      band3Y: band3Y,
      width: w,
      rowH: band2RowH,
      compactRowH: band2CompactRowH,
      hasTradeRow: hasTradeRow,
      hasDeliveryTerms: hasDeliveryTerms,
      fonts: fonts,
      palette: palette,
    );

    InvoicePdfHeaderParties.drawParties(
      g: g,
      band3Y: band3Y,
      band3H: band3H,
      band4Y: band4Y,
      width: w,
      receiver: receiver,
      consignee: consignee,
      fonts: fonts,
      palette: palette,
    );

    InvoicePdfItemsTotals.drawItemsTable(
      g: g,
      items: items,
      band4Y: band4Y,
      band5Y: band5Y,
      width: w,
      headerH: headerH,
      totalRowH: totalRowH,
      fonts: fonts,
      palette: palette,
    );

    final int finalNetPaise = InvoicePdfItemsTotals.drawBankAndTotals(
      g: g,
      invoice: invoice,
      items: items,
      seller: seller,
      sellerName: sellerName,
      sellerPan: sellerPan,
      band5Y: band5Y,
      band6Y: band6Y,
      width: w,
      roundOffToRupee: roundOffToRupee,
      fonts: fonts,
      palette: palette,
    );

    InvoicePdfItemsTotals.drawWordsBand(
      g: g,
      invoice: invoice,
      finalNetPaise: finalNetPaise,
      band6Y: band6Y,
      width: w,
      fonts: fonts,
      palette: palette,
    );

    if (hsnRows.isNotEmpty) {
      g.drawLine(palette.rulePen, Offset(0, hsnY), Offset(w, hsnY));
      InvoicePdfHsnSummary.draw(
        g: g,
        y: hsnY,
        width: w,
        headerH: hsnHeaderH,
        rowH: hsnRowH,
        totalH: hsnTotalH,
        rows: hsnRows,
        invoice: invoice,
        isIgst: invoice.taxType == 'IGST',
        stateTaxLabel:
            IndianStates.isUtWithoutLegislature(invoice.placeOfSupply)
            ? 'UTGST'
            : 'SGST',
        fonts: fonts,
        palette: palette,
      );
    }

    return InvoicePdfItemsTotals.drawDeclarationAndFooter(
      g: g,
      invoice: invoice,
      seller: seller,
      sellerName: sellerName,
      band7Y: band7Y,
      band7H: band7H,
      docH: docH,
      width: w,
      pageNumber: pageNumber,
      totalPages: totalPages,
      fonts: fonts,
      palette: palette,
    );
  }
}
