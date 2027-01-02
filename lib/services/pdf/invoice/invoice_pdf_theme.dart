import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../../core/utils/date_format_utils.dart';

/// Shared geometry constants for A4 GST Tax Invoice PDFs.
abstract final class InvoicePdfLayout {
  /// A4 page size in PDF points (~210mm x 297mm).
  static const Size a4Size = Size(595.28, 841.89);

  /// Uniform page margin in PDF points (~10mm).
  static const double margin = 28.0;

  /// Standard cell inner padding.
  static const double pad = 10.0;

  /// Reserved height for the footer strip outside the outer frame.
  static const double footerStripH = 16.0;

  /// Width reserved for the optional eMudhra signature box.
  static const double signatureBoxWidth = 170.0;

  /// Height reserved for the optional eMudhra signature box.
  static const double signatureBoxHeight = 55.0;
}

/// Strict monochrome black & white print palette and reusable brushes/pens.
final class InvoicePdfPalette {
  /// Creates an [InvoicePdfPalette] with fresh brushes and pens.
  InvoicePdfPalette()
    : blackBrush = PdfSolidBrush(black),
      darkBrush = PdfSolidBrush(darkGray),
      mutedBrush = PdfSolidBrush(mutedGray),
      tintBrush = PdfSolidBrush(surfaceTint),
      whiteBrush = PdfSolidBrush(white),
      outerPen = PdfPen(borderStrong, width: 1.0),
      rulePen = PdfPen(borderStrong, width: 0.85),
      gridPen = PdfPen(borderSubtle, width: 0.55),
      hairPen = PdfPen(borderHairline, width: 0.45);

  static final PdfColor black = PdfColor(10, 10, 10);
  static final PdfColor darkGray = PdfColor(64, 64, 64);
  static final PdfColor mutedGray = PdfColor(102, 102, 102);
  static final PdfColor borderStrong = PdfColor(17, 17, 17);
  static final PdfColor borderSubtle = PdfColor(191, 191, 191);
  static final PdfColor borderHairline = PdfColor(217, 217, 217);
  static final PdfColor surfaceTint = PdfColor(244, 244, 244);
  static final PdfColor white = PdfColor(255, 255, 255);

  final PdfBrush blackBrush;
  final PdfBrush darkBrush;
  final PdfBrush mutedBrush;
  final PdfBrush tintBrush;
  final PdfBrush whiteBrush;
  final PdfPen outerPen;
  final PdfPen rulePen;
  final PdfPen gridPen;
  final PdfPen hairPen;
}

/// Font ramp loaded from Windows Calibri (Body) with Helvetica fallback.
final class InvoicePdfFonts {
  const InvoicePdfFonts({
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
  /// Helvetica cleanly on non-Windows environments.
  static InvoicePdfFonts load() {
    final File regularFile = File(r'C:\Windows\Fonts\calibri.ttf');
    final File boldFile = File(r'C:\Windows\Fonts\calibrib.ttf');
    if (regularFile.existsSync() && boldFile.existsSync()) {
      try {
        final List<int> regularBytes = regularFile.readAsBytesSync();
        final List<int> boldBytes = boldFile.readAsBytesSync();
        return InvoicePdfFonts(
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
    return InvoicePdfFonts(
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

/// Shared measurement and string helpers for invoice PDF rendering.
abstract final class InvoicePdfHelpers {
  /// Measures wrapped height of [text] inside [width] with a small buffer.
  static double measureHeight(String text, PdfFont font, double width) {
    if (text.trim().isEmpty || width <= 0) {
      return font.height;
    }
    return font.measureString(text, layoutArea: Size(width, 1000)).height + 2;
  }

  /// Splits `PO NO. DT. DD/MM/YYYY` into separate `(poNo, poDate)` strings.
  static (String poNo, String poDate) splitOrderNoAndDate(String raw) {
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

  /// Returns an em-dash when [value] is blank.
  static String orDash(String value) {
    final String t = value.trim();
    return t.isEmpty ? '—' : t;
  }

  /// Normalizes multiline legacy descriptions (`Name\nSpecs`) to
  /// `Product Name - (Specs)` while leaving single-line text unchanged.
  static String formatDescription(String raw) {
    final String trimmed = raw.trim();
    if (!trimmed.contains('\n')) {
      return trimmed;
    }
    final List<String> parts = trimmed
        .split('\n')
        .map((String s) => s.trim())
        .where((String s) => s.isNotEmpty)
        .toList(growable: false);
    if (parts.length <= 1) {
      return parts.isEmpty ? '' : parts.first;
    }
    return '${parts.first} - (${parts.sublist(1).join(' ')})';
  }

  /// Decodes a frozen party/seller snapshot JSON map safely.
  static Map<String, Object?> decodeSnapshot(String jsonStr) {
    final Object? decoded = jsonDecode(jsonStr);
    if (decoded is Map<String, Object?>) {
      return decoded;
    }
    return const <String, Object?>{};
  }

  /// Reads a string value from [map], defaulting to empty string.
  static String str(Map<String, Object?> map, String key) =>
      (map[key] as String?) ?? '';
}
