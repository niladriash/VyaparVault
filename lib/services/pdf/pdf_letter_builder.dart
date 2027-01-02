import 'dart:typed_data';
import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../core/utils/date_format_utils.dart';
import '../../data/models/company_record.dart';
import '../../features/letters/domain/rich_text_parser.dart';
import '../dsc/dsc_provider.dart';
import 'letter/letter_pdf_rich_text.dart';
import 'letter/letter_pdf_templates.dart';
import 'letter/letter_pdf_theme.dart';
import 'pdf_signer_service.dart';

/// Selectable monochrome A4 letterhead templates.
enum LetterTemplate {
  modern('Modern'),
  professional('Professional');

  const LetterTemplate(this.label);
  final String label;
}

/// Input data for generating an official A4 company-letterhead PDF.
final class LetterDocumentInput {
  /// Creates a [LetterDocumentInput].
  const LetterDocumentInput({
    required this.company,
    required this.date,
    required this.recipientBlock,
    required this.subject,
    required this.body,
    this.refNo = '',
    this.enclosures = '',
    this.includeWatermark = true,
    this.template = LetterTemplate.modern,
  });

  final CompanyRecord company;
  final String refNo;
  final String date;
  final String recipientBlock;
  final String subject;
  final String body;
  final String enclosures;
  final bool includeWatermark;
  final LetterTemplate template;
}

/// Output produced by [PdfLetterBuilder.build].
final class BuiltLetterPdf {
  /// Creates a [BuiltLetterPdf].
  const BuiltLetterPdf({
    required this.bytes,
    required this.signatureBounds,
    required this.signaturePageIndex,
    required this.pageCount,
  });

  final Uint8List bytes;
  final Rect signatureBounds;
  final int signaturePageIndex;
  final int pageCount;
}

/// Builds modern & professional monochrome (black & white) A4 Company
/// Letterhead PDFs with unselectable watermark, multi-page pagination, and a
/// reserved signature box compatible with manual stamp or eMudhra USB DSC.
///
/// Delegates styling, templates, and rich-text layout to `services/pdf/letter/`.
abstract final class PdfLetterBuilder {
  /// Generates an unsigned modern or professional B&W A4 company letterhead PDF.
  static Future<BuiltLetterPdf> build(LetterDocumentInput input) async {
    final CompanyRecord co = input.company;
    final String sellerUpper = co.name.trim().toUpperCase();
    final String displayDate = DateFormatUtils.displayDdMmYyyy(input.date);
    final LetterPdfFonts fonts = LetterPdfFonts.load();
    final LetterPdfPalette palette = LetterPdfPalette();

    final Uint8List? watermarkPng = input.includeWatermark
        ? await LetterPdfHelpers.renderWatermarkPng(
            companyName: sellerUpper.isEmpty ? 'OFFICIAL LETTER' : sellerUpper,
            area: Size(
              LetterPdfLayout.a4Size.width - (LetterPdfLayout.margin * 2),
              LetterPdfLayout.a4Size.height - (LetterPdfLayout.margin * 2),
            ),
          )
        : null;

    final PdfDocument doc = PdfDocument();
    try {
      doc.pageSettings
        ..size = LetterPdfLayout.a4Size
        ..margins.all = LetterPdfLayout.margin;

      final bool isModern = input.template == LetterTemplate.modern;
      final List<PdfPage> pages = <PdfPage>[];
      double firstHeaderBottomY = 0;

      PdfPage addLetterPage({required bool isFirst}) {
        final PdfPage page = doc.pages.add();
        pages.add(page);
        final PdfGraphics g = page.graphics;
        final Size size = page.getClientSize();
        if (isFirst) {
          firstHeaderBottomY = isModern
              ? LetterPdfTemplates.drawModernMasthead(
                  g,
                  size.width,
                  co,
                  fonts,
                  palette,
                )
              : LetterPdfTemplates.drawProfessionalMasthead(
                  g,
                  size.width,
                  co,
                  fonts,
                  palette,
                );
        } else {
          if (isModern) {
            g.drawRectangle(
              brush: palette.blackBrush,
              bounds: Rect.fromLTWH(0, 0, size.width, 2.0),
            );
            g.drawString(
              sellerUpper,
              fonts.smallBold,
              brush: palette.blackBrush,
              bounds: Rect.fromLTWH(0, 7, size.width * 0.62, 12),
            );
            final String contMeta = <String>[
              if (input.refNo.trim().isNotEmpty) 'Ref: ${input.refNo.trim()}',
              displayDate,
            ].join('  •  ');
            g.drawString(
              contMeta,
              fonts.footer,
              brush: palette.mutedBrush,
              bounds: Rect.fromLTWH(
                size.width * 0.62,
                8,
                size.width * 0.38,
                12,
              ),
              format: PdfStringFormat(alignment: PdfTextAlignment.right),
            );
            g.drawLine(
              palette.lightPen,
              const Offset(0, 22),
              Offset(size.width, 22),
            );
          } else {
            g.drawString(
              sellerUpper,
              fonts.smallBold,
              brush: palette.mutedBrush,
              bounds: Rect.fromLTWH(0, 0, size.width * 0.7, 14),
            );
            g.drawLine(
              PdfPen(LetterPdfPalette.black, width: 0.6),
              const Offset(0, 15),
              Offset(size.width, 15),
            );
          }
        }
        if (watermarkPng != null) {
          g.drawImage(
            PdfBitmap(watermarkPng),
            Rect.fromLTWH(
              0,
              0,
              size.width,
              size.height - LetterPdfLayout.footerH,
            ),
          );
        }
        return page;
      }

      PdfPage page = addLetterPage(isFirst: true);
      PdfGraphics g = page.graphics;
      final Size clientSize = page.getClientSize();
      final double w = clientSize.width;
      final double maxBodyY = clientSize.height - LetterPdfLayout.footerH - 10;

      double y = isModern
          ? LetterPdfTemplates.drawModernIntroBlocks(
              g: g,
              startY: firstHeaderBottomY + 12,
              width: w,
              refNo: input.refNo,
              displayDate: displayDate,
              recipientBlock: input.recipientBlock,
              subject: input.subject,
              fonts: fonts,
              palette: palette,
            )
          : LetterPdfTemplates.drawProfessionalIntroBlocks(
              g: g,
              startY: firstHeaderBottomY + 12,
              width: w,
              refNo: input.refNo,
              displayDate: displayDate,
              recipientBlock: input.recipientBlock,
              subject: input.subject,
              fonts: fonts,
              palette: palette,
            );

      final List<LetterBlock> blocks = RichTextParser.parse(input.body);
      for (final LetterBlock block in blocks) {
        if (block.kind == LetterBlockKind.spacer) {
          y += 9;
          continue;
        }

        final bool isList =
            block.kind == LetterBlockKind.bullet ||
            block.kind == LetterBlockKind.numbered;
        final double indent = isList ? 20.0 : 0.0;
        final double textW = w - indent;
        final double blockH = LetterPdfRichText.measureBlockHeight(
          block,
          textW,
          fonts,
        );

        if (y + blockH > maxBodyY && y > 60) {
          page = addLetterPage(isFirst: false);
          g = page.graphics;
          y = 34;
        }

        if (block.kind == LetterBlockKind.bullet) {
          if (isModern) {
            g.drawRectangle(
              brush: palette.blackBrush,
              bounds: Rect.fromLTWH(6, y + 4.2, 3.2, 3.2),
            );
          } else {
            g.drawString(
              '•',
              fonts.bodyBold,
              brush: palette.blackBrush,
              bounds: Rect.fromLTWH(4, y, 14, 15),
            );
          }
        } else if (block.kind == LetterBlockKind.numbered) {
          g.drawString(
            block.listPrefix,
            fonts.smallBold,
            brush: palette.blackBrush,
            bounds: Rect.fromLTWH(2, y + 1.0, 15, 14),
          );
        }

        final double startY = y;
        y = LetterPdfRichText.drawRichBlock(
          g,
          block: block,
          x: indent,
          y: y,
          maxWidth: textW,
          fonts: fonts,
          brush: block.kind == LetterBlockKind.heading
              ? palette.blackBrush
              : palette.bodyBrush,
          lineGap: block.kind == LetterBlockKind.heading ? 3.5 : 3.2,
        );

        if (isModern && block.kind == LetterBlockKind.heading && y > startY) {
          g.drawLine(palette.lightPen, Offset(0, y - 1.5), Offset(w, y - 1.5));
          y += 6;
        } else {
          y += isList ? 3.5 : 4.5;
        }
      }

      const double closingBlockH = 134.0;
      if (y + closingBlockH > maxBodyY) {
        page = addLetterPage(isFirst: false);
        g = page.graphics;
        y = 38;
      } else {
        y += 22;
      }

      if (isModern) {
        g.drawLine(palette.lightPen, Offset(0, y), Offset(w, y));
        y += 14;
      }

      const double sigBoxW = LetterPdfLayout.sigBoxW;
      const double sigBoxH = LetterPdfLayout.sigBoxH;
      final double sigColLeft = w - sigBoxW;
      g.drawString(
        'Yours faithfully,',
        fonts.small,
        brush: palette.mutedBrush,
        bounds: Rect.fromLTWH(sigColLeft, y, sigBoxW, 12),
        format: PdfStringFormat(alignment: PdfTextAlignment.center),
      );
      y += 13;

      final double forH = LetterPdfHelpers.measureHeight(
        'For $sellerUpper',
        fonts.smallBold,
        sigBoxW,
      ).clamp(12.0, 26.0);
      g.drawString(
        'For $sellerUpper',
        fonts.smallBold,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(sigColLeft, y, sigBoxW, forH),
        format: PdfStringFormat(alignment: PdfTextAlignment.center),
      );

      final double sigTop = y + forH + 5;
      final Rect sigBounds = Rect.fromLTWH(
        sigColLeft,
        sigTop,
        sigBoxW,
        sigBoxH,
      );
      g.drawRectangle(
        brush: isModern ? palette.softBrush : null,
        pen: palette.dashPen,
        bounds: sigBounds,
      );
      g.drawString(
        co.signatoryTitle.trim().isEmpty
            ? 'AUTHORISED SIGNATORY'
            : co.signatoryTitle.trim(),
        fonts.label,
        brush: palette.blackBrush,
        bounds: Rect.fromLTWH(sigColLeft, sigBounds.bottom + 6, sigBoxW, 12),
        format: PdfStringFormat(alignment: PdfTextAlignment.center),
      );

      if (input.enclosures.trim().isNotEmpty) {
        final double enclW = w - sigBoxW - 24;
        if (isModern) {
          g.drawString(
            'ENCLOSURES',
            fonts.label,
            brush: palette.mutedBrush,
            bounds: Rect.fromLTWH(0, sigTop + 14, enclW, 9),
          );
          g.drawString(
            input.enclosures.trim(),
            fonts.smallBold,
            brush: palette.darkBrush,
            bounds: Rect.fromLTWH(0, sigTop + 24, enclW, 38),
          );
        } else {
          g.drawString(
            'Encl: ${input.enclosures.trim()}',
            fonts.smallBold,
            brush: palette.darkBrush,
            bounds: Rect.fromLTWH(0, sigBounds.bottom - 14, enclW, 26),
          );
        }
      }

      final int totalPages = pages.length;
      for (int i = 0; i < totalPages; i++) {
        final PdfPage pItem = pages[i];
        final Size ps = pItem.getClientSize();
        final PdfGraphics pg = pItem.graphics;
        final double fy = ps.height - 12;
        pg.drawLine(
          palette.lightPen,
          Offset(0, fy - 5),
          Offset(ps.width, fy - 5),
        );
        final String footerLeft = <String>[
          co.name.trim(),
          if (co.gstin.trim().isNotEmpty) 'GSTIN: ${co.gstin.trim()}',
          '${co.stateName} (${co.stateCode})',
        ].join('  •  ');
        pg.drawString(
          footerLeft,
          fonts.footer,
          brush: palette.mutedBrush,
          bounds: Rect.fromLTWH(0, fy, ps.width * 0.78, 12),
        );
        pg.drawString(
          'Page ${i + 1} of $totalPages',
          fonts.footerBold,
          brush: palette.darkBrush,
          bounds: Rect.fromLTWH(ps.width * 0.78, fy, ps.width * 0.22, 12),
          format: PdfStringFormat(alignment: PdfTextAlignment.right),
        );
      }

      final int sigPageIdx = pages.length - 1;
      final List<int> bytes = await doc.save();

      return BuiltLetterPdf(
        bytes: Uint8List.fromList(bytes),
        signatureBounds: sigBounds,
        signaturePageIndex: sigPageIdx,
        pageCount: totalPages,
      );
    } finally {
      doc.dispose();
    }
  }

  /// Signs a [BuiltLetterPdf] using an eMudhra USB DSC certificate via the
  /// shared [DscExternalPdfSigner] bridge and returns the signed PDF bytes.
  static Future<Uint8List> signWithDsc({
    required BuiltLetterPdf built,
    required DscProvider dscProvider,
    required DscCertificate certificate,
    required String subject,
  }) async {
    final Uint8List? certDer = certificate.certDer;
    if (certDer == null || certDer.isEmpty) {
      throw ArgumentError(
        'Selected DSC certificate is missing DER bytes for CMS signing.',
      );
    }
    final PdfDocument document = PdfDocument(inputBytes: built.bytes);
    try {
      final PdfPage page = document.pages[built.signaturePageIndex];
      final PdfSignature signature = PdfSignature(
        reason: subject.trim().isEmpty
            ? 'Official Company Letter'
            : 'Letter: ${subject.trim()}',
        digestAlgorithm: DigestAlgorithm.sha256,
        cryptographicStandard: CryptographicStandard.cms,
      );
      signature.addExternalSigner(
        DscExternalPdfSigner(
          dscProvider: dscProvider,
          certificate: certificate,
        ),
        <List<int>>[certDer],
      );
      final PdfSignatureField field = PdfSignatureField(
        page,
        'LetterDscSignature',
        bounds: built.signatureBounds,
        signature: signature,
      );
      final PdfGraphics ag = field.appearance.normal.graphics!;
      final PdfFont stampFont = PdfStandardFont(PdfFontFamily.helvetica, 7.0);
      ag.drawString(
        'Digitally signed by:\n${certificate.subjectCommonName}\n'
        'Date: ${DateFormatUtils.todayDdMmYyyy()}',
        stampFont,
        brush: PdfSolidBrush(LetterPdfPalette.black),
        bounds: Rect.fromLTWH(
          4,
          4,
          built.signatureBounds.width - 8,
          built.signatureBounds.height - 8,
        ),
      );
      document.form.fields.add(field);
      return Uint8List.fromList(await document.save());
    } finally {
      document.dispose();
    }
  }
}
