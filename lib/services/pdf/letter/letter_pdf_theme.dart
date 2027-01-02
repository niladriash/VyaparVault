import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'dart:ui' as ui;

import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Shared geometry constants for A4 official letterhead PDFs.
abstract final class LetterPdfLayout {
  /// Standard A4 page dimensions in PDF points.
  static const Size a4Size = Size(595.28, 841.89);

  /// Outer page margin in PDF points.
  static const double margin = 38.0;

  /// Reserved height for the bottom micro-footer band.
  static const double footerH = 22.0;

  /// Width of the signature placeholder box.
  static const double sigBoxW = 170.0;

  /// Height of the signature placeholder box.
  static const double sigBoxH = 55.0;
}

/// Strict monochrome editorial palette and reusable brushes/pens for letters.
final class LetterPdfPalette {
  /// Creates a [LetterPdfPalette] with initialized brushes and pens.
  LetterPdfPalette()
    : blackBrush = PdfSolidBrush(black),
      bodyBrush = PdfSolidBrush(bodyInk),
      darkBrush = PdfSolidBrush(darkGray),
      mutedBrush = PdfSolidBrush(mutedGray),
      tintBrush = PdfSolidBrush(surfaceTint),
      softBrush = PdfSolidBrush(surfaceSoft),
      strongPen = PdfPen(black, width: 1.0),
      lightPen = PdfPen(borderLight, width: 0.55),
      dashPen = PdfPen(borderDash, width: 0.65)
        ..dashStyle = PdfDashStyle.dash;

  static final PdfColor black = PdfColor(10, 10, 10);
  static final PdfColor bodyInk = PdfColor(24, 24, 24);
  static final PdfColor darkGray = PdfColor(68, 68, 68);
  static final PdfColor mutedGray = PdfColor(112, 112, 112);
  static final PdfColor surfaceTint = PdfColor(245, 245, 245);
  static final PdfColor surfaceSoft = PdfColor(250, 250, 250);
  static final PdfColor borderLight = PdfColor(214, 214, 214);
  static final PdfColor borderDash = PdfColor(186, 186, 186);

  final PdfBrush blackBrush;
  final PdfBrush bodyBrush;
  final PdfBrush darkBrush;
  final PdfBrush mutedBrush;
  final PdfBrush tintBrush;
  final PdfBrush softBrush;
  final PdfPen strongPen;
  final PdfPen lightPen;
  final PdfPen dashPen;
}

/// Font ramp loaded from Windows Calibri with Helvetica fallback.
final class LetterPdfFonts {
  /// Creates a [LetterPdfFonts] bundle.
  const LetterPdfFonts({
    required this.companyTitle,
    required this.heading,
    required this.label,
    required this.subject,
    required this.body,
    required this.bodyBold,
    required this.bodyItalic,
    required this.bodyBoldItalic,
    required this.small,
    required this.smallBold,
    required this.footer,
    required this.footerBold,
  });

  final PdfFont companyTitle;
  final PdfFont heading;
  final PdfFont label;
  final PdfFont subject;
  final PdfFont body;
  final PdfFont bodyBold;
  final PdfFont bodyItalic;
  final PdfFont bodyBoldItalic;
  final PdfFont small;
  final PdfFont smallBold;
  final PdfFont footer;
  final PdfFont footerBold;

  /// Selects the matching body font variant for [bold] and [italic] flags.
  PdfFont pick({required bool bold, required bool italic}) {
    if (bold && italic) return bodyBoldItalic;
    if (bold) return bodyBold;
    if (italic) return bodyItalic;
    return body;
  }

  /// Loads Windows Calibri TrueType fonts, falling back to Helvetica.
  static LetterPdfFonts load() {
    final File reg = File(r'C:\Windows\Fonts\calibri.ttf');
    final File bold = File(r'C:\Windows\Fonts\calibrib.ttf');
    final File italic = File(r'C:\Windows\Fonts\calibrii.ttf');
    final File boldItalic = File(r'C:\Windows\Fonts\calibriz.ttf');

    if (reg.existsSync() && bold.existsSync()) {
      try {
        final List<int> rB = reg.readAsBytesSync();
        final List<int> bB = bold.readAsBytesSync();
        final List<int> iB = italic.existsSync()
            ? italic.readAsBytesSync()
            : rB;
        final List<int> biB = boldItalic.existsSync()
            ? boldItalic.readAsBytesSync()
            : bB;
        return LetterPdfFonts(
          companyTitle: PdfTrueTypeFont(bB, 17, style: PdfFontStyle.bold),
          heading: PdfTrueTypeFont(bB, 11.2, style: PdfFontStyle.bold),
          label: PdfTrueTypeFont(bB, 6.4, style: PdfFontStyle.bold),
          subject: PdfTrueTypeFont(bB, 10.6, style: PdfFontStyle.bold),
          body: PdfTrueTypeFont(rB, 10.1),
          bodyBold: PdfTrueTypeFont(bB, 10.1, style: PdfFontStyle.bold),
          bodyItalic: PdfTrueTypeFont(iB, 10.1, style: PdfFontStyle.italic),
          bodyBoldItalic: PdfTrueTypeFont(
            biB,
            10.1,
            style: PdfFontStyle.bold,
          ),
          small: PdfTrueTypeFont(rB, 8.2),
          smallBold: PdfTrueTypeFont(bB, 8.2, style: PdfFontStyle.bold),
          footer: PdfTrueTypeFont(rB, 7.2),
          footerBold: PdfTrueTypeFont(bB, 7.2, style: PdfFontStyle.bold),
        );
      } catch (_) {
        // Fall through to standard font safely.
      }
    }
    return LetterPdfFonts(
      companyTitle: PdfStandardFont(
        PdfFontFamily.helvetica,
        15,
        style: PdfFontStyle.bold,
      ),
      heading: PdfStandardFont(
        PdfFontFamily.helvetica,
        10.5,
        style: PdfFontStyle.bold,
      ),
      label: PdfStandardFont(
        PdfFontFamily.helvetica,
        6.0,
        style: PdfFontStyle.bold,
      ),
      subject: PdfStandardFont(
        PdfFontFamily.helvetica,
        9.8,
        style: PdfFontStyle.bold,
      ),
      body: PdfStandardFont(PdfFontFamily.helvetica, 9.4),
      bodyBold: PdfStandardFont(
        PdfFontFamily.helvetica,
        9.4,
        style: PdfFontStyle.bold,
      ),
      bodyItalic: PdfStandardFont(
        PdfFontFamily.helvetica,
        9.4,
        style: PdfFontStyle.italic,
      ),
      bodyBoldItalic: PdfStandardFont(
        PdfFontFamily.helvetica,
        9.4,
        style: PdfFontStyle.bold,
      ),
      small: PdfStandardFont(PdfFontFamily.helvetica, 7.8),
      smallBold: PdfStandardFont(
        PdfFontFamily.helvetica,
        7.8,
        style: PdfFontStyle.bold,
      ),
      footer: PdfStandardFont(PdfFontFamily.helvetica, 6.8),
      footerBold: PdfStandardFont(
        PdfFontFamily.helvetica,
        6.8,
        style: PdfFontStyle.bold,
      ),
    );
  }
}

/// Shared measurement and unselectable watermark helpers for letters.
abstract final class LetterPdfHelpers {
  static const String _wmFontFamily = 'VvLetterWatermarkFont';
  static bool _wmFontLoaded = false;

  /// Measures wrapped height of [text] inside [width].
  static double measureHeight(String text, PdfFont font, double width) {
    if (text.trim().isEmpty || width <= 0) {
      return font.height;
    }
    return font.measureString(text, layoutArea: Size(width, 2000)).height + 2;
  }

  /// Renders a high-DPI subtle repeating diagonal company watermark PNG.
  static Future<Uint8List?> renderWatermarkPng({
    required String companyName,
    required Size area,
  }) async {
    final String label = companyName.length > 34
        ? companyName.substring(0, 34)
        : companyName;
    const double scale = 2.0;
    final int pxW = (area.width * scale).ceil();
    final int pxH = (area.height * scale).ceil();

    try {
      String fontFamily = 'Calibri';
      if (!_wmFontLoaded) {
        final File boldFile = File(r'C:\Windows\Fonts\calibrib.ttf');
        if (boldFile.existsSync()) {
          final Uint8List fontBytes = await boldFile.readAsBytes();
          await ui.loadFontFromList(fontBytes, fontFamily: _wmFontFamily);
          _wmFontLoaded = true;
        }
      }
      if (_wmFontLoaded) {
        fontFamily = _wmFontFamily;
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
                fontSize: 14,
                fontWeight: ui.FontWeight.bold,
              ),
            )
            ..pushStyle(
              ui.TextStyle(
                color: const ui.Color(0x0A000000),
                fontFamily: fontFamily,
                fontSize: 14,
                fontWeight: ui.FontWeight.bold,
              ),
            )
            ..addText(label);
      final ui.Paragraph paragraph = builder.build()
        ..layout(const ui.ParagraphConstraints(width: 420));

      final double textW = paragraph.maxIntrinsicWidth.clamp(100.0, 400.0);
      final double textH = paragraph.height;
      final double stepX = (textW + 76).clamp(185.0, 310.0);
      const double stepY = 132.0;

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
      return null;
    }
  }
}
