import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../../services/pdf/pdf_export_service.dart';

/// Print & PDF preview screen backed by `printing`'s [PdfPreview].
class InvoicePreviewScreen extends StatelessWidget {
  /// Creates an [InvoicePreviewScreen] displaying [pdfBytes].
  const InvoicePreviewScreen({
    required this.title,
    required this.pdfBytes,
    required this.fileName,
    super.key,
  });

  /// App bar title for the preview screen.
  final String title;

  /// Raw PDF document bytes rendered by [PdfPreview].
  final Uint8List pdfBytes;

  /// Suggested file name used for downloading and printing.
  final String fileName;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: <Widget>[
          IconButton(
            tooltip: 'Download PDF',
            icon: const Icon(Icons.download_outlined),
            onPressed: () async {
              final Uri? saved = await PdfExportService().downloadRawPdf(
                fileName: fileName,
                pdfBytes: pdfBytes,
              );
              if (saved != null && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('PDF saved: $fileName')),
                );
              }
            },
          ),
        ],
      ),
      body: PdfPreview(
        pdfFileName: fileName,
        canChangeOrientation: false,
        canChangePageFormat: false,
        build: (_) async => pdfBytes,
      ),
    );
  }
}
