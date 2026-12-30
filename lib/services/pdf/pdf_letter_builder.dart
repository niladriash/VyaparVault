import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'dart:ui' as ui;

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../core/utils/date_format_utils.dart';
import '../../data/models/company_record.dart';
import '../../features/letters/domain/rich_text_parser.dart';
import '../dsc/dsc_provider.dart';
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

final class _LetterFonts {
  const _LetterFonts({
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

  PdfFont pick({required bool bold, required bool italic}) {
    if (bold && italic) return bodyBoldItalic;
    if (bold) return bodyBold;
    if (italic) return bodyItalic;
    return body;
  }

  static _LetterFonts load() {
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
        return _LetterFonts(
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
    return _LetterFonts(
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

/// Builds modern, minimalist monochrome (black & white) A4 Company Letterhead
/// PDFs using asymmetric editorial typography, structured metadata strips,
/// accent-bar recipient/subject blocks, unselectable watermark, multi-page
/// pagination, and a reserved signature box compatible with both manual
/// sign/stamp and eMudhra USB DSC signing.
abstract final class PdfLetterBuilder {
  static const Size _a4Size = Size(595.28, 841.89);
  static const double _margin = 38.0; // ~13.4mm clean modern margins
  static const double _footerH = 22.0;
  static const double _sigBoxW = 170.0;
  static const double _sigBoxH = 55.0;
  static const String _wmFontFamily = 'VvLetterWatermarkFont';
  static bool _wmFontLoaded = false;

  // Strict monochrome editorial palette.
  static final PdfColor _black = PdfColor(10, 10, 10);
  static final PdfColor _bodyInk = PdfColor(24, 24, 24);
  static final PdfColor _darkGray = PdfColor(68, 68, 68);
  static final PdfColor _mutedGray = PdfColor(112, 112, 112);
  static final PdfColor _surfaceTint = PdfColor(245, 245, 245);
  static final PdfColor _surfaceSoft = PdfColor(250, 250, 250);
  static final PdfColor _borderLight = PdfColor(214, 214, 214);
  static final PdfColor _borderDash = PdfColor(186, 186, 186);

  /// Generates an unsigned modern B&W A4 company letterhead PDF.
  static Future<BuiltLetterPdf> build(LetterDocumentInput input) async {
    final CompanyRecord co = input.company;
    final String sellerUpper = co.name.trim().toUpperCase();
    final String displayDate = DateFormatUtils.displayDdMmYyyy(input.date);
    final _LetterFonts fonts = _LetterFonts.load();

    final PdfBrush blackBrush = PdfSolidBrush(_black);
    final PdfBrush bodyBrush = PdfSolidBrush(_bodyInk);
    final PdfBrush darkBrush = PdfSolidBrush(_darkGray);
    final PdfBrush mutedBrush = PdfSolidBrush(_mutedGray);
    final PdfBrush tintBrush = PdfSolidBrush(_surfaceTint);
    final PdfBrush softBrush = PdfSolidBrush(_surfaceSoft);
    final PdfPen strongPen = PdfPen(_black, width: 1.0);
    final PdfPen lightPen = PdfPen(_borderLight, width: 0.55);
    final PdfPen dashPen = PdfPen(_borderDash, width: 0.65)
      ..dashStyle = PdfDashStyle.dash;

    final Uint8List? watermarkPng = input.includeWatermark
        ? await _renderWatermarkPng(
            companyName: sellerUpper.isEmpty ? 'OFFICIAL LETTER' : sellerUpper,
            area: Size(
              _a4Size.width - (_margin * 2),
              _a4Size.height - (_margin * 2),
            ),
          )
        : null;

    final PdfDocument doc = PdfDocument();
    doc.pageSettings
      ..size = _a4Size
      ..margins.all = _margin;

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
            ? _drawModernMasthead(
                g,
                size.width,
                co,
                fonts,
                blackBrush,
                darkBrush,
                mutedBrush,
                strongPen,
              )
            : _drawProfessionalMasthead(
                g,
                size.width,
                co,
                fonts,
                blackBrush,
                darkBrush,
                mutedBrush,
              );
      } else {
        if (isModern) {
          g.drawRectangle(
            brush: blackBrush,
            bounds: Rect.fromLTWH(0, 0, size.width, 2.0),
          );
          g.drawString(
            sellerUpper,
            fonts.smallBold,
            brush: blackBrush,
            bounds: Rect.fromLTWH(0, 7, size.width * 0.62, 12),
          );
          final String contMeta = <String>[
            if (input.refNo.trim().isNotEmpty) 'Ref: ${input.refNo.trim()}',
            displayDate,
          ].join('  •  ');
          g.drawString(
            contMeta,
            fonts.footer,
            brush: mutedBrush,
            bounds: Rect.fromLTWH(size.width * 0.62, 8, size.width * 0.38, 12),
            format: PdfStringFormat(alignment: PdfTextAlignment.right),
          );
          g.drawLine(lightPen, const Offset(0, 22), Offset(size.width, 22));
        } else {
          g.drawString(
            sellerUpper,
            fonts.smallBold,
            brush: mutedBrush,
            bounds: Rect.fromLTWH(0, 0, size.width * 0.7, 14),
          );
          g.drawLine(
            PdfPen(_black, width: 0.6),
            const Offset(0, 15),
            Offset(size.width, 15),
          );
        }
      }
      if (watermarkPng != null) {
        g.drawImage(
          PdfBitmap(watermarkPng),
          Rect.fromLTWH(0, 0, size.width, size.height - _footerH),
        );
      }
      return page;
    }

    PdfPage page = addLetterPage(isFirst: true);
    PdfGraphics g = page.graphics;
    final Size clientSize = page.getClientSize();
    final double w = clientSize.width;
    final double maxBodyY = clientSize.height - _footerH - 10;

    double y = firstHeaderBottomY + 12;

    if (isModern) {
      // --- Modern 3-Column Metadata Strip ---
      const double metaH = 32.0;
      g.drawRectangle(
        brush: tintBrush,
        bounds: Rect.fromLTWH(0, y, w, metaH),
      );
      g.drawLine(lightPen, Offset(0, y), Offset(w, y));
      g.drawLine(lightPen, Offset(0, y + metaH), Offset(w, y + metaH));

      final List<(String, String, double)> metaCols =
          <(String, String, double)>[
            (
              'REFERENCE NO.',
              input.refNo.trim().isEmpty ? '—' : input.refNo.trim(),
              w * 0.42,
            ),
            ('DATE', displayDate, w * 0.25),
            ('DOCUMENT', 'OFFICIAL LETTER', w * 0.33),
          ];
      double mx = 0;
      for (int i = 0; i < metaCols.length; i++) {
        final (String lbl, String val, double cw) = metaCols[i];
        if (i > 0) {
          g.drawLine(lightPen, Offset(mx, y + 6), Offset(mx, y + metaH - 6));
        }
        g.drawString(
          lbl,
          fonts.label,
          brush: mutedBrush,
          bounds: Rect.fromLTWH(mx + 10, y + 6, cw - 16, 8),
        );
        g.drawString(
          val,
          fonts.smallBold,
          brush: blackBrush,
          bounds: Rect.fromLTWH(mx + 10, y + 15, cw - 16, 12),
        );
        mx += cw;
      }
      y += metaH + 16;

      // --- Modern Left-Accent Recipient Block ---
      if (input.recipientBlock.trim().isNotEmpty) {
        final String recip = input.recipientBlock.trim();
        final double rh = _measureHeight(recip, fonts.body, w * 0.72);
        final double cardH = rh + 24;
        g.drawRectangle(
          brush: softBrush,
          bounds: Rect.fromLTWH(0, y, w * 0.78, cardH),
        );
        g.drawRectangle(
          brush: blackBrush,
          bounds: Rect.fromLTWH(0, y, 2.2, cardH),
        );
        g.drawString(
          'ADDRESSED TO',
          fonts.label,
          brush: mutedBrush,
          bounds: Rect.fromLTWH(11, y + 6, w * 0.72, 9),
        );
        g.drawString(
          recip,
          fonts.body,
          brush: bodyBrush,
          bounds: Rect.fromLTWH(11, y + 16, w * 0.72, rh + 2),
        );
        y += cardH + 16;
      }

      // --- Modern Subject Callout Bar ---
      if (input.subject.trim().isNotEmpty) {
        final String subj = input.subject.trim();
        final double sh = _measureHeight(subj, fonts.subject, w - 24);
        final double barH = sh + 22;
        g.drawRectangle(
          brush: tintBrush,
          bounds: Rect.fromLTWH(0, y, w, barH),
        );
        g.drawRectangle(
          brush: blackBrush,
          bounds: Rect.fromLTWH(0, y, 2.8, barH),
        );
        g.drawString(
          'SUBJECT',
          fonts.label,
          brush: mutedBrush,
          bounds: Rect.fromLTWH(12, y + 5, w - 24, 9),
        );
        g.drawString(
          subj,
          fonts.subject,
          brush: blackBrush,
          bounds: Rect.fromLTWH(12, y + 14, w - 24, sh + 2),
        );
        y += barH + 18;
      }
    } else {
      // --- Professional Classic Ref / Date Row ---
      if (input.refNo.trim().isNotEmpty) {
        g.drawString(
          'Ref: ${input.refNo.trim()}',
          fonts.bodyBold,
          brush: blackBrush,
          bounds: Rect.fromLTWH(0, y, w * 0.62, 16),
        );
      }
      g.drawString(
        'Date: $displayDate',
        fonts.bodyBold,
        brush: blackBrush,
        bounds: Rect.fromLTWH(w * 0.62, y, w * 0.38, 16),
        format: PdfStringFormat(alignment: PdfTextAlignment.right),
      );
      y += 24;

      if (input.recipientBlock.trim().isNotEmpty) {
        g.drawString(
          'To,',
          fonts.bodyBold,
          brush: blackBrush,
          bounds: Rect.fromLTWH(0, y, w, 14),
        );
        y += 14;
        final String recip = input.recipientBlock.trim();
        final double rh = _measureHeight(recip, fonts.body, w * 0.78);
        g.drawString(
          recip,
          fonts.body,
          brush: blackBrush,
          bounds: Rect.fromLTWH(0, y, w * 0.78, rh + 2),
        );
        y += rh + 14;
      }

      if (input.subject.trim().isNotEmpty) {
        final String subj = 'Sub: ${input.subject.trim()}';
        final double sh = _measureHeight(subj, fonts.bodyBold, w);
        g.drawString(
          subj,
          fonts.bodyBold,
          brush: blackBrush,
          bounds: Rect.fromLTWH(0, y, w, sh + 2),
        );
        y += sh + 2;
        g.drawLine(PdfPen(_black, width: 0.6), Offset(0, y), Offset(w, y));
        y += 14;
      }
    }

    // --- Rich-Text Body with Multi-Page Pagination ---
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
      final double blockH = _measureBlockHeight(block, textW, fonts);

      if (y + blockH > maxBodyY && y > 60) {
        page = addLetterPage(isFirst: false);
        g = page.graphics;
        y = 34;
      }

      if (block.kind == LetterBlockKind.bullet) {
        if (isModern) {
          g.drawRectangle(
            brush: blackBrush,
            bounds: Rect.fromLTWH(6, y + 4.2, 3.2, 3.2),
          );
        } else {
          g.drawString(
            '•',
            fonts.bodyBold,
            brush: blackBrush,
            bounds: Rect.fromLTWH(4, y, 14, 15),
          );
        }
      } else if (block.kind == LetterBlockKind.numbered) {
        g.drawString(
          block.listPrefix,
          fonts.smallBold,
          brush: blackBrush,
          bounds: Rect.fromLTWH(2, y + 1.0, 15, 14),
        );
      }

      final double startY = y;
      y = _drawRichBlock(
        g,
        block: block,
        x: indent,
        y: y,
        maxWidth: textW,
        fonts: fonts,
        brush: block.kind == LetterBlockKind.heading ? blackBrush : bodyBrush,
        lineGap: block.kind == LetterBlockKind.heading ? 3.5 : 3.2,
      );

      if (isModern && block.kind == LetterBlockKind.heading && y > startY) {
        g.drawLine(
          lightPen,
          Offset(0, y - 1.5),
          Offset(w, y - 1.5),
        );
        y += 6;
      } else {
        y += isList ? 3.5 : 4.5;
      }
    }

    // --- Executive Closing & Signature/Stamp Block ---
    const double closingBlockH = 134.0;
    if (y + closingBlockH > maxBodyY) {
      page = addLetterPage(isFirst: false);
      g = page.graphics;
      y = 38;
    } else {
      y += 22;
    }

    if (isModern) {
      g.drawLine(lightPen, Offset(0, y), Offset(w, y));
      y += 14;
    }

    final double sigColLeft = w - _sigBoxW;
    g.drawString(
      'Yours faithfully,',
      fonts.small,
      brush: mutedBrush,
      bounds: Rect.fromLTWH(sigColLeft, y, _sigBoxW, 12),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );
    y += 13;

    final double forH = _measureHeight(
      'For $sellerUpper',
      fonts.smallBold,
      _sigBoxW,
    ).clamp(12.0, 26.0);
    g.drawString(
      'For $sellerUpper',
      fonts.smallBold,
      brush: blackBrush,
      bounds: Rect.fromLTWH(sigColLeft, y, _sigBoxW, forH),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );

    final double sigTop = y + forH + 5;
    final Rect sigBounds = Rect.fromLTWH(
      sigColLeft,
      sigTop,
      _sigBoxW,
      _sigBoxH,
    );
    g.drawRectangle(
      brush: isModern ? softBrush : null,
      pen: dashPen,
      bounds: sigBounds,
    );

    g.drawString(
      co.signatoryTitle.trim().isEmpty
          ? 'AUTHORISED SIGNATORY'
          : co.signatoryTitle.trim(),
      fonts.label,
      brush: blackBrush,
      bounds: Rect.fromLTWH(sigColLeft, sigBounds.bottom + 6, _sigBoxW, 12),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );

    // Enclosures aligned cleanly on the left opposite the signature block.
    if (input.enclosures.trim().isNotEmpty) {
      final double enclW = w - _sigBoxW - 24;
      if (isModern) {
        g.drawString(
          'ENCLOSURES',
          fonts.label,
          brush: mutedBrush,
          bounds: Rect.fromLTWH(0, sigTop + 14, enclW, 9),
        );
        g.drawString(
          input.enclosures.trim(),
          fonts.smallBold,
          brush: darkBrush,
          bounds: Rect.fromLTWH(0, sigTop + 24, enclW, 38),
        );
      } else {
        g.drawString(
          'Encl: ${input.enclosures.trim()}',
          fonts.smallBold,
          brush: darkBrush,
          bounds: Rect.fromLTWH(0, sigBounds.bottom - 14, enclW, 26),
        );
      }
    }

    // --- Crisp Uniform Footer on Every Page ---
    final int totalPages = pages.length;
    for (int i = 0; i < totalPages; i++) {
      final PdfPage pItem = pages[i];
      final Size ps = pItem.getClientSize();
      final PdfGraphics pg = pItem.graphics;
      final double fy = ps.height - 12;
      pg.drawLine(
        lightPen,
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
        brush: mutedBrush,
        bounds: Rect.fromLTWH(0, fy, ps.width * 0.78, 12),
      );
      pg.drawString(
        'Page ${i + 1} of $totalPages',
        fonts.footerBold,
        brush: darkBrush,
        bounds: Rect.fromLTWH(ps.width * 0.78, fy, ps.width * 0.22, 12),
        format: PdfStringFormat(alignment: PdfTextAlignment.right),
      );
    }

    final int sigPageIdx = pages.length - 1;
    final List<int> bytes = await doc.save();
    doc.dispose();

    return BuiltLetterPdf(
      bytes: Uint8List.fromList(bytes),
      signatureBounds: sigBounds,
      signaturePageIndex: sigPageIdx,
      pageCount: totalPages,
    );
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
        brush: PdfSolidBrush(_black),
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

  /// Draws the classic centered double-rule Professional masthead and returns
  /// its bottom Y coordinate.
  static double _drawProfessionalMasthead(
    PdfGraphics g,
    double w,
    CompanyRecord co,
    _LetterFonts fonts,
    PdfBrush blackBrush,
    PdfBrush darkBrush,
    PdfBrush mutedBrush,
  ) {
    double hy = 0;
    final String upper = co.name.trim().toUpperCase();
    final double nameH = _measureHeight(upper, fonts.companyTitle, w);
    g.drawString(
      upper,
      fonts.companyTitle,
      brush: blackBrush,
      bounds: Rect.fromLTWH(0, hy, w, nameH),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );
    hy += nameH;

    final double addrH = _measureHeight(co.address.trim(), fonts.small, w);
    g.drawString(
      co.address.trim(),
      fonts.small,
      brush: darkBrush,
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
        brush: mutedBrush,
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
        brush: darkBrush,
        bounds: Rect.fromLTWH(0, hy, w, 12),
        format: PdfStringFormat(alignment: PdfTextAlignment.center),
      );
      hy += 13;
    }

    g.drawLine(PdfPen(_black, width: 1.6), Offset(0, hy), Offset(w, hy));
    g.drawLine(
      PdfPen(_black, width: 0.6),
      Offset(0, hy + 2.8),
      Offset(w, hy + 2.8),
    );
    return hy + 4;
  }

  /// Draws the asymmetric modern B&W masthead and returns its bottom Y coordinate.
  static double _drawModernMasthead(
    PdfGraphics g,
    double w,
    CompanyRecord co,
    _LetterFonts fonts,
    PdfBrush blackBrush,
    PdfBrush darkBrush,
    PdfBrush mutedBrush,
    PdfPen strongPen,
  ) {
    // Top crisp editorial black accent bar.
    g.drawRectangle(brush: blackBrush, bounds: Rect.fromLTWH(0, 0, w, 3.5));

    const double rightW = 165.0;
    final double leftW = w - rightW - 20.0;
    final String upper = co.name.trim().toUpperCase();
    final double nameH = _measureHeight(upper, fonts.companyTitle, leftW);
    final double addrH = _measureHeight(co.address.trim(), fonts.small, leftW);

    double ly = 13.0;
    g.drawString(
      upper,
      fonts.companyTitle,
      brush: blackBrush,
      bounds: Rect.fromLTWH(0, ly, leftW, nameH),
    );
    ly += nameH + 1;
    g.drawString(
      co.address.trim(),
      fonts.small,
      brush: darkBrush,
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
        brush: mutedBrush,
        bounds: Rect.fromLTWH(0, ly, leftW, 12),
      );
      ly += 12;
    }

    // Right column: crisp right-aligned contact & tax identity block.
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
        brush: mutedBrush,
        bounds: Rect.fromLTWH(rx, ry, rightW, 8),
        format: PdfStringFormat(alignment: PdfTextAlignment.right),
      );
      g.drawString(
        val,
        fonts.smallBold,
        brush: blackBrush,
        bounds: Rect.fromLTWH(rx, ry + 7.5, rightW, 11.5),
        format: PdfStringFormat(alignment: PdfTextAlignment.right),
      );
      ry += 20.5;
    }

    final double bottomY = (ly > ry ? ly : ry) + 6;
    g.drawLine(strongPen, Offset(0, bottomY), Offset(w, bottomY));
    return bottomY;
  }

  static double _measureBlockHeight(
    LetterBlock block,
    double maxWidth,
    _LetterFonts fonts,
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

  static double _drawRichBlock(
    PdfGraphics g, {
    required LetterBlock block,
    required double x,
    required double y,
    required double maxWidth,
    required _LetterFonts fonts,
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
            PdfPen(_black, width: 0.65),
            Offset(cx, uy),
            Offset(cx + tw, uy),
          );
        }
        cx += tw;
      }
    }
    return cy + lineH + lineGap;
  }

  static double _measureHeight(String text, PdfFont font, double width) {
    if (text.trim().isEmpty || width <= 0) {
      return font.height;
    }
    return font.measureString(text, layoutArea: Size(width, 2000)).height + 2;
  }

  static Future<Uint8List?> _renderWatermarkPng({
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
                color: const ui.Color(0x0A000000), // Ultra-subtle ~3.9% alpha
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
