import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../../core/utils/validators.dart';
import '../../data/models/invoice_record.dart';
import 'pdf_invoice_builder.dart';
import 'pdf_signer_service.dart';

/// Platform save callback matching [FilePicker.saveFile] semantics.
typedef PdfSaveCallback = Future<Uri?> Function({
  required String fileName,
  required Uint8List bytes,
  required String mimeType,
  required String dialogTitle,
});

/// Result of exporting an invoice PDF (unsigned or signed).
final class PdfExportResult {
  /// Creates a [PdfExportResult].
  const PdfExportResult({
    required this.savedUri,
    required this.fileName,
    required this.byteLength,
    required this.sha256Hex,
    required this.isDigitallySigned,
  });

  /// Location returned by the OS save dialog.
  final Uri savedUri;

  /// Sanitized file name suggested to the save dialog.
  final String fileName;

  /// Size of the exported PDF in bytes.
  final int byteLength;

  /// SHA-256 hex digest of the exported PDF bytes.
  final String sha256Hex;

  /// Whether the exported bytes came from a digitally signed PDF artifact.
  final bool isDigitallySigned;
}

/// Exports GST Tax Invoice PDFs to a user-chosen location with **no required
/// digital signature**.
///
/// Digital signing remains strictly optional at the user's discretion.
class PdfExportService {
  /// Creates a [PdfExportService] with an optional injectable [saveCallback]
  /// for unit testing.
  PdfExportService({PdfSaveCallback? saveCallback})
    : _saveCallback = saveCallback ?? _defaultSave;

  final PdfSaveCallback _saveCallback;

  /// Prompts the user to save a PDF copy of [invoice].
  ///
  /// - If [invoice] is `SIGNED` and its signed artifact exists on disk,
  ///   exports those exact signed bytes.
  /// - Otherwise generates a crisp unsigned A4 PDF (white background, black
  ///   ink) without requiring a DSC token and without altering `status`.
  ///
  /// Returns `null` if the user cancels the save dialog.
  Future<PdfExportResult?> downloadInvoicePdf({
    required InvoiceRecord invoice,
    required List<InvoiceItemRecord> items,
    bool forceUnsigned = false,
    bool includeWatermark = true,
    List<String> copyLabels = PdfInvoiceBuilder.defaultCopyLabels,
    bool roundOffToRupee = false,
  }) async {
    final String safeStem = Validators.sanitizeInvoiceFilename(invoice.invNo);
    Uint8List? bytes;
    bool isSignedArtifact = false;

    if (!forceUnsigned &&
        invoice.status == InvoiceStatus.signed &&
        invoice.signedPdfPath != null &&
        invoice.signedPdfPath!.isNotEmpty) {
      final File signedFile = File(invoice.signedPdfPath!);
      if (signedFile.existsSync()) {
        bytes = await signedFile.readAsBytes();
        isSignedArtifact = true;
      }
    }

    if (bytes == null) {
      final BuiltInvoicePdf built = await PdfInvoiceBuilder.build(
        invoice: invoice,
        items: items,
        includeWatermark: includeWatermark,
        copyLabels: copyLabels,
        roundOffToRupee: roundOffToRupee,
      );
      bytes = built.bytes;
    }

    final String suffix = isSignedArtifact ? '_signed' : '';
    final String fileName = '$safeStem$suffix.pdf';

    final Uri? savedUri = await _saveCallback(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/pdf',
      dialogTitle: isSignedArtifact
          ? 'Save Signed GST Invoice PDF'
          : 'Save GST Invoice PDF (Unsigned)',
    );
    if (savedUri == null) {
      return null;
    }

    final String digest = await PdfSignerService.sha256Hex(bytes);
    return PdfExportResult(
      savedUri: savedUri,
      fileName: fileName,
      byteLength: bytes.length,
      sha256Hex: digest,
      isDigitallySigned: isSignedArtifact,
    );
  }

  /// Prompts the user to save already-generated raw [pdfBytes].
  Future<Uri?> downloadRawPdf({
    required String fileName,
    required Uint8List pdfBytes,
    String dialogTitle = 'Save GST Invoice PDF',
  }) {
    final String cleanStem = Validators.sanitizeInvoiceFilename(
      fileName.toLowerCase().endsWith('.pdf')
          ? fileName.substring(0, fileName.length - 4)
          : fileName,
    );
    return _saveCallback(
      fileName: '$cleanStem.pdf',
      bytes: pdfBytes,
      mimeType: 'application/pdf',
      dialogTitle: dialogTitle,
    );
  }

  static Future<Uri?> _defaultSave({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    required String dialogTitle,
  }) => FilePicker.saveFile(
    fileName: fileName,
    bytes: bytes,
    mimeType: mimeType,
    dialogTitle: dialogTitle,
  );
}
