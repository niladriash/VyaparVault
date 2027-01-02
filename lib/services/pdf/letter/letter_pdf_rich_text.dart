import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../../features/letters/domain/rich_text_parser.dart';
import 'letter_pdf_theme.dart';

/// Rich-text block measurement and word-wrapped drawing helpers for letter PDFs.
abstract final class LetterPdfRichText {
  /// Estimates the vertical height needed to render [block] within [maxWidth].
  static double measureBlockHeight(
    LetterBlock block,
    double maxWidth,
    LetterPdfFonts fonts,
  ) {
    final PdfFont ref = block.kind == LetterBlockKind.heading
        ? fonts.heading
        : fonts.body;
    final double lineCount =
        (ref
                    .measureString(
                      block.plainText,
                      layoutArea: Size(maxWidth, 2000),
                    )
                    .height /
                ref.height)
            .ceilToDouble()
            .clamp(1.0, 200.0);
    return (lineCount * (ref.height + 3.2)) + 2;
  }

  /// Renders styled spans (bold, italic, underline) and returns the next Y.
  static double drawRichBlock(
    PdfGraphics g, {
    required LetterBlock block,
    required double x,
    required double y,
    required double maxWidth,
    required LetterPdfFonts fonts,
    required PdfBrush brush,
    required double lineGap,
  }) {
    final bool isHeading = block.kind == LetterBlockKind.heading;
    double cx = x;
    double cy = y;
    double lineH = isHeading ? fonts.heading.height : fonts.body.height;

    for (final LetterTextSpan span in block.spans) {
      final PdfFont font = isHeading
          ? fonts.heading
          : fonts.pick(bold: span.bold, italic: span.italic);
      if (font.height > lineH) {
        lineH = font.height;
      }

      final double spaceWidth =
          (font.measureString('a a').width - font.measureString('aa').width)
              .clamp(2.2, 8.0);
      final List<String> words = span.text.split(RegExp(r'(?=\s)|(?<=\s)'));
      for (final String token in words) {
        if (token.isEmpty) continue;
        final bool isSpace = token.trim().isEmpty;
        final double tw = isSpace
            ? spaceWidth * token.length
            : font.measureString(token).width;
        if (cx > x && cx + tw > x + maxWidth && !isSpace) {
          cx = x;
          cy += lineH + lineGap;
        }
        if (isSpace && cx == x) {
          continue;
        }
        if (!isSpace) {
          g.drawString(
            token,
            font,
            brush: brush,
            bounds: Rect.fromLTWH(cx, cy, tw + 2, lineH + 2),
          );
        }
        if (span.underline) {
          final double uy = cy + lineH - 0.5;
          g.drawLine(
            PdfPen(LetterPdfPalette.black, width: 0.65),
            Offset(cx, uy),
            Offset(cx + tw, uy),
          );
        }
        cx += tw;
      }
    }
    return cy + lineH + lineGap;
  }
}
