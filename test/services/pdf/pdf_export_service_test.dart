import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/data/models/invoice_record.dart';
import 'package:gst_billing_suite/services/pdf/pdf_export_service.dart';
import 'package:path/path.dart' as p;

InvoiceRecord _sampleInvoice({
  String invNo = '../../SDI/ER/26-27/0036',
  InvoiceStatus status = InvoiceStatus.draft,
  String? signedPdfPath,
}) => InvoiceRecord(
  id: 'inv-exp-1',
  updatedAtUtc: 1,
  syncVersion: 1,
  originDeviceId: 'dev-1',
  companyId: 'co-1',
  invNo: invNo,
  invDate: '24.12.2026',
  placeOfSupply: '10',
  receiverId: 'r-1',
  receiverSnapshotJson: jsonEncode(<String, Object?>{
    'name': 'Receiver',
    'address': 'Kolkata',
    'state_name': 'West Bengal',
    'state_code': '19',
    'gstin': '19REC00000001Z1',
  }),
  consigneeId: 'c-1',
  consigneeSnapshotJson: jsonEncode(<String, Object?>{
    'name': 'Consignee',
    'address': 'Patna',
    'state_name': 'Bihar',
    'state_code': '10',
    'gstin': '10CON00000001Z1',
  }),
  sellerSnapshotJson: jsonEncode(<String, Object?>{
    'name': 'Seller',
    'address': 'Howrah',
    'state_name': 'West Bengal',
    'state_code': '19',
    'gstin': '19ABCDE1234F1Z5',
    'pan': 'ABCDE1234F',
    'phone': '9876543210',
    'email': 's@example.com',
    'bank_name': 'SBI',
    'branch_name': 'Howrah',
    'account_no': '123',
    'ifsc': 'SBIN0001234',
    'micr': '700002001',
    'signatory_title': 'PARTNER',
    'declaration': 'Decl',
  }),
  grossPaise: 10000,
  fwdMode: 'FLAT',
  taxablePaise: 10000,
  taxType: 'IGST',
  gstBps: 1800,
  igstPaise: 1800,
  netPaise: 11800,
  status: status,
  signedPdfPath: signedPdfPath,
);

void main() {
  test('exports unsigned PDF without DSC and sanitizes invoice filename', () async {
    String? capturedName;
    Uint8List? capturedBytes;
    String? capturedMime;
    String? capturedTitle;

    final PdfExportService service = PdfExportService(
      saveCallback: ({
        required String fileName,
        required Uint8List bytes,
        required String mimeType,
        required String dialogTitle,
      }) async {
        capturedName = fileName;
        capturedBytes = bytes;
        capturedMime = mimeType;
        capturedTitle = dialogTitle;
        return Uri.file(r'C:\exports\out.pdf');
      },
    );

    final InvoiceRecord draft = _sampleInvoice();
    final PdfExportResult? result = await service.downloadInvoicePdf(
      invoice: draft,
      items: const <InvoiceItemRecord>[],
    );

    expect(result, isNotNull);
    expect(result!.isDigitallySigned, isFalse);
    expect(result.fileName, 'SDI_ER_26-27_0036.pdf');
    expect(capturedName, 'SDI_ER_26-27_0036.pdf');
    expect(capturedMime, 'application/pdf');
    expect(capturedTitle, contains('Unsigned'));
    expect(latin1.decode(capturedBytes!.sublist(0, 5)), '%PDF-');
    expect(result.sha256Hex.length, 64);
    expect(draft.status, InvoiceStatus.draft);
  });

  test('returns null when user cancels save dialog', () async {
    final PdfExportService service = PdfExportService(
      saveCallback: ({
        required String fileName,
        required Uint8List bytes,
        required String mimeType,
        required String dialogTitle,
      }) async => null,
    );

    final PdfExportResult? result = await service.downloadInvoicePdf(
      invoice: _sampleInvoice(),
      items: const <InvoiceItemRecord>[],
    );
    expect(result, isNull);
  });

  test('exports existing signed artifact bytes when signed and present', () async {
    final Directory tmp = Directory.systemTemp.createTempSync('pdf_exp_test_');
    addTearDown(() {
      if (tmp.existsSync()) {
        tmp.deleteSync(recursive: true);
      }
    });
    final File signedFile = File(p.join(tmp.path, 'signed.pdf'));
    final Uint8List fakeSigned = Uint8List.fromList(utf8.encode('%PDF-SIGNED'));
    await signedFile.writeAsBytes(fakeSigned);

    Uint8List? capturedBytes;
    final PdfExportService service = PdfExportService(
      saveCallback: ({
        required String fileName,
        required Uint8List bytes,
        required String mimeType,
        required String dialogTitle,
      }) async {
        capturedBytes = bytes;
        return Uri.file(signedFile.path);
      },
    );

    final PdfExportResult? res = await service.downloadInvoicePdf(
      invoice: _sampleInvoice(
        invNo: 'SI/26-27/01',
        status: InvoiceStatus.signed,
        signedPdfPath: signedFile.path,
      ),
      items: const <InvoiceItemRecord>[],
    );
    expect(res?.isDigitallySigned, isTrue);
    expect(res?.fileName, 'SI_26-27_01_signed.pdf');
    expect(capturedBytes, equals(fakeSigned));
  });

  test('downloadRawPdf sanitizes name and appends .pdf extension', () async {
    String? capturedName;
    final PdfExportService service = PdfExportService(
      saveCallback: ({
        required String fileName,
        required Uint8List bytes,
        required String mimeType,
        required String dialogTitle,
      }) async {
        capturedName = fileName;
        return Uri.file(r'C:\exports\raw.pdf');
      },
    );

    await service.downloadRawPdf(
      fileName: '../bad/name.pdf',
      pdfBytes: Uint8List.fromList(<int>[1, 2, 3]),
    );
    expect(capturedName, 'bad_name.pdf');
  });
}
