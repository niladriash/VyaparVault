import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../../core/constants/indian_states.dart';
import '../../../core/utils/date_format_utils.dart';
import '../../../data/models/invoice_record.dart';
import 'invoice_pdf_theme.dart';
import 'invoice_pdf_watermark.dart';

/// Draws Bands 0–3 (optional e-Invoice strip, seller header, meta grid, parties).
abstract final class InvoicePdfHeaderParties {
  static const double _pad = InvoicePdfLayout.pad;

  /// Measures wrapped height of a Receiver/Consignee party block.
  static double measurePartyBlockHeight(
    Map<String, Object?> party,
    double width,
    InvoicePdfFonts fonts,
  ) {
    double total = (_pad * 2) + 15;
    final String name = InvoicePdfHelpers.str(party, 'name');
    final String addr = InvoicePdfHelpers.str(party, 'address');
    final String state = InvoicePdfHelpers.str(party, 'state_name');
    final String code = InvoicePdfHelpers.str(party, 'state_code');
    final String gstin = InvoicePdfHelpers.str(party, 'gstin');
    final String div = InvoicePdfHelpers.str(party, 'railway_division');
    final String phone = InvoicePdfHelpers.str(party, 'phone');
    final String email = InvoicePdfHelpers.str(party, 'email');

    total += InvoicePdfHelpers.measureHeight(name, fonts.bodyBold, width);
    total += InvoicePdfHelpers.measureHeight(addr, fonts.small, width);
    total += InvoicePdfHelpers.measureHeight(
      'State: $state ($code)',
      fonts.body,
      width,
    );
    total += InvoicePdfHelpers.measureHeight(
      'GSTIN: $gstin',
      fonts.bodyBold,
      width,
    );
    if (div.isNotEmpty) {
      total += InvoicePdfHelpers.measureHeight(
        'Railway Division: $div',
        fonts.small,
        width,
      );
    }
    if (phone.isNotEmpty || email.isNotEmpty) {
      total += InvoicePdfHelpers.measureHeight(
        '$phone | $email',
        fonts.small,
        width,
      );
    }
    return total + 6;
  }

  /// Draws the optional NIC-IRP e-Invoice strip with `94pt` vector QR code.
  static void drawEinvoiceStrip({
    required PdfGraphics g,
    required InvoiceRecord invoice,
    required double eInvY,
    required double eInvH,
    required double width,
    required bool hasQr,
    required InvoicePdfFonts fonts,
    required InvoicePdfPalette palette,
  }) {
    g.drawRectangle(
      brush: palette.tintBrush,
      bounds: Rect.fromLTWH(0.5, eInvY + 3.0, width - 1, eInvH - 3.5),
    );
    final double qrSize = hasQr ? 94.0 : 0.0;
    final double textW = hasQr
        ? (width - qrSize - (_pad * 3))
        : (width - (_pad * 2));
    g.drawString(
      invoice.irn.trim().isNotEmpty
          ? 'e-INVOICE  •  Digitally Signed by NIC-IRP'
          : 'e-INVOICE',
      fonts.section,
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(_pad, eInvY + 8, textW, 11),
    );
    double ey = eInvY + 23;
    if (invoice.irn.trim().isNotEmpty) {
      g.drawString(
        'IRN: ${invoice.irn.trim()}',
        fonts.smallBold,
        brush: palette.blackBrush,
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
        brush: palette.darkBrush,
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
        brush: palette.darkBrush,
        bounds: Rect.fromLTWH(_pad, ey, textW, 13),
      );
    }
    if (hasQr) {
      final double qrX = width - qrSize - _pad;
      final double qrY = eInvY + 7.0;
      InvoicePdfWatermark.drawVectorQrCode(
        g: g,
        data: invoice.signedQrCode.trim(),
        bounds: Rect.fromLTWH(qrX, qrY, qrSize, qrSize),
        blackBrush: palette.blackBrush,
        whiteBrush: palette.whiteBrush,
      );
      g.drawRectangle(
        pen: palette.hairPen,
        bounds: Rect.fromLTWH(qrX, qrY, qrSize, qrSize),
      );
    }
    g.drawLine(palette.rulePen, Offset(0, eInvY + eInvH), Offset(width, eInvY + eInvH));
  }

  /// Draws Band 1: Seller info (left) + `GST TAX INVOICE` badge & GSTIN (right).
  static void drawSellerHeader({
    required PdfGraphics g,
    required double band1Y,
    required double band2Y,
    required double width,
    required double leftHeaderW,
    required double rightHeaderW,
    required String sellerName,
    required String sellerAddress,
    required String contactLine,
    required String regLine,
    required String sellerGstin,
    required double sellerNameH,
    required double sellerAddrH,
    required String copyLabel,
    required InvoicePdfFonts fonts,
    required InvoicePdfPalette palette,
  }) {
    double hy = band1Y + _pad + 1;
    g.drawString(
      sellerName,
      fonts.title,
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(_pad, hy, leftHeaderW, sellerNameH),
    );
    hy += sellerNameH;
    g.drawString(
      sellerAddress,
      fonts.body,
      brush: palette.darkBrush,
      bounds: Rect.fromLTWH(_pad, hy, leftHeaderW, sellerAddrH),
    );
    hy += sellerAddrH;
    if (contactLine.isNotEmpty) {
      g.drawString(
        contactLine,
        fonts.small,
        brush: palette.mutedBrush,
        bounds: Rect.fromLTWH(_pad, hy, leftHeaderW, 11.5),
      );
      hy += 11.5;
    }
    if (regLine.isNotEmpty) {
      g.drawString(
        regLine,
        fonts.smallBold,
        brush: palette.darkBrush,
        bounds: Rect.fromLTWH(_pad, hy, leftHeaderW, 11.5),
      );
    }

    final double rhX = width - rightHeaderW - _pad;
    const double badgeH = 22.0;
    final double badgeY = band1Y + _pad + 2;
    g.drawRectangle(
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(rhX, badgeY, rightHeaderW, badgeH),
    );
    g.drawString(
      'GST TAX INVOICE',
      fonts.badge,
      brush: palette.whiteBrush,
      bounds: Rect.fromLTWH(rhX, badgeY, rightHeaderW, badgeH),
      format: PdfStringFormat(
        alignment: PdfTextAlignment.center,
        lineAlignment: PdfVerticalAlignment.middle,
      ),
    );
    g.drawString(
      copyLabel,
      fonts.label,
      brush: palette.mutedBrush,
      bounds: Rect.fromLTWH(rhX, badgeY + badgeH + 5, rightHeaderW, 10),
      format: PdfStringFormat(alignment: PdfTextAlignment.right),
    );
    g.drawString(
      'GSTIN',
      fonts.label,
      brush: palette.mutedBrush,
      bounds: Rect.fromLTWH(rhX, badgeY + badgeH + 19, rightHeaderW, 9),
      format: PdfStringFormat(alignment: PdfTextAlignment.right),
    );
    g.drawString(
      sellerGstin,
      fonts.bodyBold,
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(rhX, badgeY + badgeH + 28, rightHeaderW, 13),
      format: PdfStringFormat(alignment: PdfTextAlignment.right),
    );
    g.drawLine(palette.rulePen, Offset(0, band2Y), Offset(width, band2Y));
  }

  /// Draws Band 2: 4-column invoice/challan metadata + optional trade rows.
  static void drawMetaGrid({
    required PdfGraphics g,
    required InvoiceRecord invoice,
    required double band2Y,
    required double band3Y,
    required double width,
    required double rowH,
    required double compactRowH,
    required bool hasTradeRow,
    required bool hasDeliveryTerms,
    required InvoicePdfFonts fonts,
    required InvoicePdfPalette palette,
  }) {
    final String posStateName =
        IndianStates.byCode(invoice.placeOfSupply)?.name ??
        invoice.placeOfSupply;
    final List<double> metaWidths = <double>[
      width * 0.28,
      width * 0.22,
      width * 0.28,
      width * 0.22,
    ];
    final List<List<(String, String)>> metaRows = <List<(String, String)>>[
      <(String, String)>[
        ('INVOICE NO.', invoice.invNo),
        ('INVOICE DATE', DateFormatUtils.displayDdMmYyyy(invoice.invDate)),
        ('CHALLAN NO.', InvoicePdfHelpers.orDash(invoice.challanNo)),
        (
          'CHALLAN DATE',
          InvoicePdfHelpers.orDash(
            DateFormatUtils.displayDdMmYyyy(invoice.challanDate),
          ),
        ),
      ],
      <(String, String)>[
        ('PLACE OF SUPPLY', '${invoice.placeOfSupply} - $posStateName'),
        ('VEHICLE NO.', InvoicePdfHelpers.orDash(invoice.vehicleNo)),
        (
          'SUPPLY DATE & TIME',
          InvoicePdfHelpers.orDash(
            DateFormatUtils.displayDdMmYyyy(invoice.supplyDt),
          ),
        ),
        ('TAX TYPE', invoice.taxType == 'IGST' ? 'IGST' : 'CGST + SGST'),
      ],
    ];

    for (int r = 0; r < metaRows.length; r++) {
      final double ry = band2Y + (r * rowH);
      if (r == 1) {
        g.drawLine(palette.gridPen, Offset(0, ry), Offset(width, ry));
      }
      double mx = 0;
      for (int c = 0; c < metaRows[r].length; c++) {
        final double cw = metaWidths[c];
        if (c > 0) {
          g.drawLine(palette.hairPen, Offset(mx, ry), Offset(mx, ry + rowH));
        }
        final (String label, String value) = metaRows[r][c];
        g.drawString(
          label,
          fonts.label,
          brush: palette.mutedBrush,
          bounds: Rect.fromLTWH(mx + _pad, ry + 5, cw - (_pad * 1.6), 9),
        );
        g.drawString(
          value,
          fonts.bodyBold,
          brush: palette.blackBrush,
          bounds: Rect.fromLTWH(mx + _pad, ry + 14, cw - (_pad * 1.6), 12),
        );
        mx += cw;
      }
    }

    double extraMetaY = band2Y + (rowH * 2);
    if (hasTradeRow) {
      g.drawLine(
        palette.gridPen,
        Offset(0, extraMetaY),
        Offset(width, extraMetaY),
      );
      final List<(String, String)> tradeCells = <(String, String)>[
        ('MODE / TERMS OF PAYMENT', InvoicePdfHelpers.orDash(invoice.paymentTerms)),
        ('REFERENCE NO. & DATE', InvoicePdfHelpers.orDash(invoice.referenceNoDate)),
        (
          'DISPATCHED THROUGH',
          InvoicePdfHelpers.orDash(invoice.dispatchedThrough),
        ),
        ('DESTINATION', InvoicePdfHelpers.orDash(invoice.destination)),
      ];
      double tx = 0;
      for (int c = 0; c < tradeCells.length; c++) {
        final double cw = metaWidths[c];
        if (c > 0) {
          g.drawLine(
            palette.hairPen,
            Offset(tx, extraMetaY),
            Offset(tx, extraMetaY + compactRowH),
          );
        }
        g.drawString(
          tradeCells[c].$1,
          fonts.label,
          brush: palette.mutedBrush,
          bounds: Rect.fromLTWH(tx + _pad, extraMetaY + 3, cw - (_pad * 1.5), 8),
        );
        g.drawString(
          tradeCells[c].$2,
          fonts.smallBold,
          brush: palette.blackBrush,
          bounds: Rect.fromLTWH(
            tx + _pad,
            extraMetaY + 11.5,
            cw - (_pad * 1.5),
            11,
          ),
        );
        tx += cw;
      }
      extraMetaY += compactRowH;
    }
    if (hasDeliveryTerms) {
      g.drawLine(
        palette.gridPen,
        Offset(0, extraMetaY),
        Offset(width, extraMetaY),
      );
      g.drawString(
        'TERMS OF DELIVERY: ',
        fonts.label,
        brush: palette.mutedBrush,
        bounds: Rect.fromLTWH(_pad, extraMetaY + 3, 72, 10),
      );
      g.drawString(
        invoice.deliveryTerms.trim(),
        fonts.smallBold,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(
          _pad + 68,
          extraMetaY + 2.5,
          width - _pad * 2 - 68,
          11,
        ),
      );
    }
    g.drawLine(palette.rulePen, Offset(0, band3Y), Offset(width, band3Y));
  }

  /// Draws Band 3: Receiver & Consignee 50/50 split with full text wrapping.
  static void drawParties({
    required PdfGraphics g,
    required double band3Y,
    required double band3H,
    required double band4Y,
    required double width,
    required Map<String, Object?> receiver,
    required Map<String, Object?> consignee,
    required InvoicePdfFonts fonts,
    required InvoicePdfPalette palette,
  }) {
    final double halfW = width / 2;
    final double partyInnerW = halfW - (_pad * 2);
    g.drawLine(palette.gridPen, Offset(halfW, band3Y), Offset(halfW, band4Y));
    _drawPartyBlock(
      g,
      title: 'BILLED TO (RECEIVER)',
      party: receiver,
      bounds: Rect.fromLTWH(
        _pad,
        band3Y + _pad - 1,
        partyInnerW,
        band3H - (_pad * 1.5),
      ),
      fonts: fonts,
      palette: palette,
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
      palette: palette,
    );
    g.drawLine(palette.rulePen, Offset(0, band4Y), Offset(width, band4Y));
  }

  static void _drawPartyBlock(
    PdfGraphics g, {
    required String title,
    required Map<String, Object?> party,
    required Rect bounds,
    required InvoicePdfFonts fonts,
    required InvoicePdfPalette palette,
  }) {
    double py = bounds.top;
    g.drawString(
      title,
      fonts.section,
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(bounds.left, py, bounds.width, 10),
    );
    py += 11;
    g.drawLine(
      palette.hairPen,
      Offset(bounds.left, py),
      Offset(bounds.left + bounds.width, py),
    );
    py += 4;

    final String name = InvoicePdfHelpers.str(party, 'name').trim();
    final String addr = InvoicePdfHelpers.str(party, 'address').trim();
    final String state = InvoicePdfHelpers.str(party, 'state_name').trim();
    final String stateCode = InvoicePdfHelpers.str(party, 'state_code').trim();
    final String gstin = InvoicePdfHelpers.str(party, 'gstin').trim();
    final String div = InvoicePdfHelpers.str(party, 'railway_division').trim();
    final String phone = InvoicePdfHelpers.str(party, 'phone').trim();
    final String email = InvoicePdfHelpers.str(party, 'email').trim();

    final List<(String, PdfFont, PdfBrush)> lines =
        <(String, PdfFont, PdfBrush)>[
          (name, fonts.bodyBold, palette.blackBrush),
          if (addr.isNotEmpty) (addr, fonts.small, palette.darkBrush),
          (
            'State: $state${stateCode.isNotEmpty ? ' (Code: $stateCode)' : ''}',
            fonts.body,
            palette.darkBrush,
          ),
          (
            'GSTIN: ${InvoicePdfHelpers.orDash(gstin)}',
            fonts.bodyBold,
            palette.blackBrush,
          ),
          if (div.isNotEmpty)
            ('Railway Division: $div', fonts.smallBold, palette.darkBrush),
          if (phone.isNotEmpty || email.isNotEmpty)
            (
              <String>[
                if (phone.isNotEmpty) 'Ph: $phone',
                if (email.isNotEmpty) email,
              ].join('  |  '),
              fonts.small,
              palette.mutedBrush,
            ),
        ];

    for (final (String text, PdfFont font, PdfBrush brush) in lines) {
      final double h = InvoicePdfHelpers.measureHeight(text, font, bounds.width);
      g.drawString(
        text,
        font,
        brush: brush,
        bounds: Rect.fromLTWH(bounds.left, py, bounds.width, h + 1),
      );
      py += h + 1;
    }
  }
}
