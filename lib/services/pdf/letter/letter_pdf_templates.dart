import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../../data/models/company_record.dart';
import 'letter_pdf_theme.dart';

/// Masthead and intro-section drawers for Modern & Professional letter layouts.
abstract final class LetterPdfTemplates {
  /// Draws the classic centered double-rule Professional masthead.
  static double drawProfessionalMasthead(
    PdfGraphics g,
    double w,
    CompanyRecord co,
    LetterPdfFonts fonts,
    LetterPdfPalette palette,
  ) {
    double hy = 0;
    final String upper = co.name.trim().toUpperCase();
    final double nameH = LetterPdfHelpers.measureHeight(
      upper,
      fonts.companyTitle,
      w,
    );
    g.drawString(
      upper,
      fonts.companyTitle,
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(0, hy, w, nameH),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );
    hy += nameH;

    final double addrH = LetterPdfHelpers.measureHeight(
      co.address.trim(),
      fonts.small,
      w,
    );
    g.drawString(
      co.address.trim(),
      fonts.small,
      brush: palette.darkBrush,
      bounds: Rect.fromLTWH(0, hy, w, addrH),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );
    hy += addrH + 1;

    final String contact = <String>[
      if (co.email.trim().isNotEmpty) 'Email: ${co.email.trim()}',
      if (co.phone.trim().isNotEmpty) 'Mob: ${co.phone.trim()}',
    ].join('  |  ');
    if (contact.isNotEmpty) {
      g.drawString(
        contact,
        fonts.small,
        brush: palette.mutedBrush,
        bounds: Rect.fromLTWH(0, hy, w, 12),
        format: PdfStringFormat(alignment: PdfTextAlignment.center),
      );
      hy += 12;
    }

    final String taxIds = <String>[
      if (co.gstin.trim().isNotEmpty) 'GSTIN: ${co.gstin.trim()}',
      if (co.pan.trim().isNotEmpty) 'PAN: ${co.pan.trim()}',
    ].join('  |  ');
    if (taxIds.isNotEmpty) {
      g.drawString(
        taxIds,
        fonts.smallBold,
        brush: palette.darkBrush,
        bounds: Rect.fromLTWH(0, hy, w, 12),
        format: PdfStringFormat(alignment: PdfTextAlignment.center),
      );
      hy += 13;
    }

    g.drawLine(
      PdfPen(LetterPdfPalette.black, width: 1.6),
      Offset(0, hy),
      Offset(w, hy),
    );
    g.drawLine(
      PdfPen(LetterPdfPalette.black, width: 0.6),
      Offset(0, hy + 2.8),
      Offset(w, hy + 2.8),
    );
    return hy + 4;
  }

  /// Draws the asymmetric modern B&W masthead.
  static double drawModernMasthead(
    PdfGraphics g,
    double w,
    CompanyRecord co,
    LetterPdfFonts fonts,
    LetterPdfPalette palette,
  ) {
    g.drawRectangle(
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(0, 0, w, 3.5),
    );

    const double rightW = 165.0;
    final double leftW = w - rightW - 20.0;
    final String upper = co.name.trim().toUpperCase();
    final double nameH = LetterPdfHelpers.measureHeight(
      upper,
      fonts.companyTitle,
      leftW,
    );
    final double addrH = LetterPdfHelpers.measureHeight(
      co.address.trim(),
      fonts.small,
      leftW,
    );

    double ly = 13.0;
    g.drawString(
      upper,
      fonts.companyTitle,
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(0, ly, leftW, nameH),
    );
    ly += nameH + 1;
    g.drawString(
      co.address.trim(),
      fonts.small,
      brush: palette.darkBrush,
      bounds: Rect.fromLTWH(0, ly, leftW, addrH),
    );
    ly += addrH + 2;

    final String regLine = <String>[
      if (co.stateName.trim().isNotEmpty || co.stateCode.trim().isNotEmpty)
        '${co.stateName.trim()} (${co.stateCode.trim()})',
      if (co.pan.trim().isNotEmpty) 'PAN: ${co.pan.trim()}',
    ].join('  •  ');
    if (regLine.isNotEmpty) {
      g.drawString(
        regLine,
        fonts.smallBold,
        brush: palette.mutedBrush,
        bounds: Rect.fromLTWH(0, ly, leftW, 12),
      );
      ly += 12;
    }

    final double rx = w - rightW;
    double ry = 14.0;
    final List<(String, String)> rightRows = <(String, String)>[
      if (co.phone.trim().isNotEmpty) ('PHONE', co.phone.trim()),
      if (co.email.trim().isNotEmpty) ('EMAIL', co.email.trim()),
      if (co.gstin.trim().isNotEmpty) ('GSTIN', co.gstin.trim()),
    ];
    for (final (String lbl, String val) in rightRows) {
      g.drawString(
        lbl,
        fonts.label,
        brush: palette.mutedBrush,
        bounds: Rect.fromLTWH(rx, ry, rightW, 8),
        format: PdfStringFormat(alignment: PdfTextAlignment.right),
      );
      g.drawString(
        val,
        fonts.smallBold,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(rx, ry + 7.5, rightW, 11.5),
        format: PdfStringFormat(alignment: PdfTextAlignment.right),
      );
      ry += 20.5;
    }

    final double bottomY = (ly > ry ? ly : ry) + 6;
    g.drawLine(palette.strongPen, Offset(0, bottomY), Offset(w, bottomY));
    return bottomY;
  }

  /// Draws Modern metadata strip, left-accent recipient block, and subject bar.
  static double drawModernIntroBlocks({
    required PdfGraphics g,
    required double startY,
    required double width,
    required String refNo,
    required String displayDate,
    required String recipientBlock,
    required String subject,
    required LetterPdfFonts fonts,
    required LetterPdfPalette palette,
  }) {
    double y = startY;
    const double metaH = 32.0;
    g.drawRectangle(
      brush: palette.tintBrush,
      bounds: Rect.fromLTWH(0, y, width, metaH),
    );
    g.drawLine(palette.lightPen, Offset(0, y), Offset(width, y));
    g.drawLine(
      palette.lightPen,
      Offset(0, y + metaH),
      Offset(width, y + metaH),
    );

    final List<(String, String, double)> metaCols = <(String, String, double)>[
      ('REFERENCE NO.', refNo.trim().isEmpty ? '—' : refNo.trim(), width * 0.42),
      ('DATE', displayDate, width * 0.25),
      ('DOCUMENT', 'OFFICIAL LETTER', width * 0.33),
    ];
    double mx = 0;
    for (int i = 0; i < metaCols.length; i++) {
      final (String lbl, String val, double cw) = metaCols[i];
      if (i > 0) {
        g.drawLine(
          palette.lightPen,
          Offset(mx, y + 6),
          Offset(mx, y + metaH - 6),
        );
      }
      g.drawString(
        lbl,
        fonts.label,
        brush: palette.mutedBrush,
        bounds: Rect.fromLTWH(mx + 10, y + 6, cw - 16, 8),
      );
      g.drawString(
        val,
        fonts.smallBold,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(mx + 10, y + 15, cw - 16, 12),
      );
      mx += cw;
    }
    y += metaH + 16;

    if (recipientBlock.trim().isNotEmpty) {
      final String recip = recipientBlock.trim();
      final double rh = LetterPdfHelpers.measureHeight(
        recip,
        fonts.body,
        width * 0.72,
      );
      final double cardH = rh + 24;
      g.drawRectangle(
        brush: palette.softBrush,
        bounds: Rect.fromLTWH(0, y, width * 0.78, cardH),
      );
      g.drawRectangle(
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(0, y, 2.2, cardH),
      );
      g.drawString(
        'ADDRESSED TO',
        fonts.label,
        brush: palette.mutedBrush,
        bounds: Rect.fromLTWH(11, y + 6, width * 0.72, 9),
      );
      g.drawString(
        recip,
        fonts.body,
        brush: palette.bodyBrush,
        bounds: Rect.fromLTWH(11, y + 16, width * 0.72, rh + 2),
      );
      y += cardH + 16;
    }

    if (subject.trim().isNotEmpty) {
      final String subj = subject.trim();
      final double sh = LetterPdfHelpers.measureHeight(
        subj,
        fonts.subject,
        width - 24,
      );
      final double barH = sh + 22;
      g.drawRectangle(
        brush: palette.tintBrush,
        bounds: Rect.fromLTWH(0, y, width, barH),
      );
      g.drawRectangle(
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(0, y, 2.8, barH),
      );
      g.drawString(
        'SUBJECT',
        fonts.label,
        brush: palette.mutedBrush,
        bounds: Rect.fromLTWH(12, y + 5, width - 24, 9),
      );
      g.drawString(
        subj,
        fonts.subject,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(12, y + 14, width - 24, sh + 2),
      );
      y += barH + 18;
    }
    return y;
  }

  /// Draws Professional classic Ref/Date, `To,` block, and underlined subject.
  static double drawProfessionalIntroBlocks({
    required PdfGraphics g,
    required double startY,
    required double width,
    required String refNo,
    required String displayDate,
    required String recipientBlock,
    required String subject,
    required LetterPdfFonts fonts,
    required LetterPdfPalette palette,
  }) {
    double y = startY;
    if (refNo.trim().isNotEmpty) {
      g.drawString(
        'Ref: ${refNo.trim()}',
        fonts.bodyBold,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(0, y, width * 0.62, 16),
      );
    }
    g.drawString(
      'Date: $displayDate',
      fonts.bodyBold,
      brush: palette.blackBrush,
      bounds: Rect.fromLTWH(width * 0.62, y, width * 0.38, 16),
      format: PdfStringFormat(alignment: PdfTextAlignment.right),
    );
    y += 24;

    if (recipientBlock.trim().isNotEmpty) {
      g.drawString(
        'To,',
        fonts.bodyBold,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(0, y, width, 14),
      );
      y += 14;
      final String recip = recipientBlock.trim();
      final double rh = LetterPdfHelpers.measureHeight(
        recip,
        fonts.body,
        width * 0.78,
      );
      g.drawString(
        recip,
        fonts.body,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(0, y, width * 0.78, rh + 2),
      );
      y += rh + 14;
    }

    if (subject.trim().isNotEmpty) {
      final String subj = 'Sub: ${subject.trim()}';
      final double sh = LetterPdfHelpers.measureHeight(
        subj,
        fonts.bodyBold,
        width,
      );
      g.drawString(
        subj,
        fonts.bodyBold,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(0, y, width, sh + 2),
      );
      y += sh + 2;
      g.drawLine(
        PdfPen(LetterPdfPalette.black, width: 0.6),
        Offset(0, y),
        Offset(width, y),
      );
      y += 14;
    }
    return y;
  }
}
