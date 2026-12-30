import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../core/utils/validators.dart';
import '../../data/models/invoice_record.dart';
import '../../data/repositories/invoice_repo.dart';
import '../dsc/dsc_provider.dart';
import 'pdf_invoice_builder.dart';

/// Bridges Syncfusion `IPdfExternalSigner` to the platform [DscProvider].
///
/// The hardware token private key never leaves the USB device.
final class DscExternalPdfSigner implements IPdfExternalSigner {
  /// Creates a [DscExternalPdfSigner] targeting [certificate].
  DscExternalPdfSigner({
    required this.dscProvider,
    required this.certificate,
  });

  final DscProvider dscProvider;
  final DscCertificate certificate;

  static final Sha256 _sha256 = Sha256();

  @override
  DigestAlgorithm get hashAlgorithm => DigestAlgorithm.sha256;

  @override
  Future<SignerResult?> sign(List<int> message) async {
    final Hash digest = await _sha256.hash(message);
    final Uint8List sig = await dscProvider.signDigest(
      thumbprint: certificate.thumbprint,
      digest: Uint8List.fromList(digest.bytes),
    );
    return SignerResult(sig);
  }

  @override
  SignerResult? signSync(List<int> message) => throw UnsupportedError(
    'Hardware DSC signing is asynchronous; use async document.save().',
  );
}

/// Result produced after signing, saving, and atomically locking an invoice.
final class SignedInvoiceOutput {
  const SignedInvoiceOutput({
    required this.invoice,
    required this.signedPdfPath,
    required this.signedPdfSha256,
  });

  final InvoiceRecord invoice;
  final String signedPdfPath;
  final String signedPdfSha256;
}

/// Orchestrates A4 PDF generation, external eMudhra DSC signing, safe disk
/// persistence, SHA-256 hashing, and atomic `InvoiceRepo.markSigned` commit.
class PdfSignerService {
  /// Creates a [PdfSignerService].
  PdfSignerService({required this._dscProvider, required this._invoiceRepo});

  final DscProvider _dscProvider;
  final InvoiceRepo _invoiceRepo;

  static final Sha256 _sha256 = Sha256();

  /// Signs [invoice] with [certificate], writes sanitized PDF into [outputDir],
  /// and atomically marks the invoice `SIGNED`.
  Future<SignedInvoiceOutput> signAndCommit({
    required InvoiceRecord invoice,
    required List<InvoiceItemRecord> items,
    required DscCertificate certificate,
    required Directory outputDir,
    required String authMode,
    String? timestampServerUrl,
    bool includeWatermark = true,
    List<String> copyLabels = PdfInvoiceBuilder.defaultCopyLabels,
    bool roundOffToRupee = false,
  }) async {
    if (invoice.status == InvoiceStatus.signed) {
      throw StateError('Signed invoice immutable');
    }
    final Uint8List? certDer = certificate.certDer;
    if (certDer == null || certDer.isEmpty) {
      throw ArgumentError(
        'Selected DSC certificate is missing DER bytes for CMS signing.',
      );
    }

    final BuiltInvoicePdf built = await PdfInvoiceBuilder.build(
      invoice: invoice,
      items: items,
      includeWatermark: includeWatermark,
      copyLabels: copyLabels,
      roundOffToRupee: roundOffToRupee,
    );

    final PdfDocument document = PdfDocument(inputBytes: built.bytes);
    try {
      final PdfPage page = document.pages[built.signaturePageIndex];
      final PdfSignature signature = PdfSignature(
        reason: 'GST Tax Invoice ${invoice.invNo}',
        locationInfo: invoice.placeOfSupply,
        digestAlgorithm: DigestAlgorithm.sha256,
        cryptographicStandard: CryptographicStandard.cms,
      );

      if (timestampServerUrl != null && timestampServerUrl.trim().isNotEmpty) {
        signature.timestampServer = TimestampServer(
          Uri.parse(timestampServerUrl.trim()),
        );
      }

      signature.addExternalSigner(
        DscExternalPdfSigner(
          dscProvider: _dscProvider,
          certificate: certificate,
        ),
        <List<int>>[certDer],
      );

      final PdfSignatureField field = PdfSignatureField(
        page,
        'DscSignature',
        bounds: built.signatureBounds,
        signature: signature,
      );
      final PdfGraphics ag = field.appearance.normal.graphics!;
      final PdfFont stampFont = PdfStandardFont(PdfFontFamily.helvetica, 7.0);
      final PdfBrush stampBrush = PdfSolidBrush(PdfColor(0, 0, 0));
      ag.drawString(
        'Digitally signed by:\n${certificate.subjectCommonName}\n'
        'Date: ${DateTime.now().toUtc().toIso8601String()}',
        stampFont,
        brush: stampBrush,
        bounds: Rect.fromLTWH(
          4,
          4,
          built.signatureBounds.width - 8,
          built.signatureBounds.height - 8,
        ),
      );
      document.form.fields.add(field);

      final Uint8List signedBytes = Uint8List.fromList(await document.save());
      final Hash hash = await _sha256.hash(signedBytes);
      final String sha256Hex = _bytesToHex(hash.bytes);

      await outputDir.create(recursive: true);
      final String safeStem = Validators.sanitizeInvoiceFilename(invoice.invNo);
      final String targetPath = p.join(outputDir.path, '${safeStem}_signed.pdf');
      await File(targetPath).writeAsBytes(signedBytes, flush: true);

      final InvoiceRecord signedRecord = await _invoiceRepo.markSigned(
        invoiceId: invoice.id,
        signedPdfPath: targetPath,
        signedPdfSha256: sha256Hex,
        signerCn: certificate.subjectCommonName,
        authMode: authMode,
      );

      return SignedInvoiceOutput(
        invoice: signedRecord,
        signedPdfPath: targetPath,
        signedPdfSha256: sha256Hex,
      );
    } finally {
      document.dispose();
    }
  }

  /// Computes lowercase hex SHA-256 of arbitrary [bytes].
  static Future<String> sha256Hex(List<int> bytes) async {
    final Hash hash = await _sha256.hash(bytes);
    return _bytesToHex(hash.bytes);
  }

  static String _bytesToHex(List<int> bytes) {
    final StringBuffer out = StringBuffer();
    for (final int b in bytes) {
      out.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return out.toString();
  }
}
