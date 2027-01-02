import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../../data/models/invoice_record.dart';
import 'invoice_pdf_theme.dart';

/// Draws Band 7 (declaration, enclosures, signature box) & micro footer strip.
Rect drawInvoiceDeclarationAndFooter({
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
  const double pad = InvoicePdfLayout.pad;
  g.drawLine(palette.rulePen, Offset(0, band7Y), Offset(width, band7Y));
  final double sigColW = InvoicePdfLayout.signatureBoxWidth + (pad * 2);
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
    bounds: Rect.fromLTWH(pad, band7Y + 8, declColW - (pad * 2), 10),
  );
  g.drawString(
    declaration,
    fonts.small,
    brush: palette.darkBrush,
    bounds: Rect.fromLTWH(pad, band7Y + 20, declColW - (pad * 2), 40),
  );
  g.drawString(
    'Packing    : ${InvoicePdfHelpers.orDash(invoice.packingNote)}',
    fonts.smallBold,
    brush: palette.darkBrush,
    bounds: Rect.fromLTWH(pad, band7Y + 58, declColW - (pad * 2), 13),
  );
  g.drawString(
    'Enclosures : ${InvoicePdfHelpers.orDash(invoice.enclosures)}',
    fonts.smallBold,
    brush: palette.darkBrush,
    bounds: Rect.fromLTWH(pad, band7Y + 72, declColW - (pad * 2), 13),
  );

  final double sigLeft = width - InvoicePdfLayout.signatureBoxWidth - pad;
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
