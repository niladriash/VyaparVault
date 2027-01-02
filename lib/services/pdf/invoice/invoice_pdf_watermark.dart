import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'dart:ui' as ui;

import 'package:qr/qr.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Rasterized diagonal watermark and vector QR rendering helpers for invoices.
abstract final class InvoicePdfWatermark {
  static const String _watermarkFontFamily = 'VvWatermarkFont';
  static bool _watermarkFontLoaded = false;

  /// Renders a high-DPI transparent diagonal company-name watermark PNG so it
  /// cannot be selected or copied in PDF viewers.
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
                color: const ui.Color(0x0E000000),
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
      return null;
    }
  }

  /// Renders a resolution-independent vector QR code (ISO/IEC 18004) offline
  /// inside [bounds] using `package:qr`.
  static void drawVectorQrCode({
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
      g.drawRectangle(brush: whiteBrush, bounds: bounds);
    }
  }
}
