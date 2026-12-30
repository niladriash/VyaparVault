import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/data/db/app_database.dart';
import 'package:gst_billing_suite/data/models/company_record.dart';
import 'package:gst_billing_suite/data/models/invoice_record.dart';
import 'package:gst_billing_suite/data/models/party_record.dart';
import 'package:gst_billing_suite/data/repositories/audit_repo.dart';
import 'package:gst_billing_suite/data/repositories/company_repo.dart';
import 'package:gst_billing_suite/data/repositories/invoice_repo.dart';
import 'package:gst_billing_suite/data/repositories/party_repo.dart';
import 'package:gst_billing_suite/data/repositories/sync_outbox_repo.dart';
import 'package:gst_billing_suite/services/dsc/dsc_provider.dart';
import 'package:gst_billing_suite/services/pdf/pdf_invoice_builder.dart';
import 'package:gst_billing_suite/services/pdf/pdf_signer_service.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

final class _FakeDscProvider implements DscProvider {
  Uint8List? lastDigest;
  String? lastThumbprint;

  @override
  bool get isSupported => true;

  @override
  Future<List<DscCertificate>> listCertificates() async =>
      const <DscCertificate>[];

  @override
  Future<Uint8List> signDigest({
    required String thumbprint,
    required Uint8List digest,
  }) async {
    lastThumbprint = thumbprint;
    lastDigest = digest;
    return Uint8List.fromList(List<int>.filled(256, 0xAB));
  }
}

void main() {
  test('PdfInvoiceBuilder renders Golden Invoice A4 layout verbatim', () async {
    final String sellerJson = jsonEncode(<String, Object?>{
      'name': 'SAMPLE INDUSTRIES',
      'address': '12 Industrial Estate, Howrah - 711101',
      'state_name': 'West Bengal',
      'state_code': '19',
      'gstin': '19ABCDE1234F1Z5',
      'pan': 'ABCDE1234F',
      'phone': '9876543210',
      'email': 'billing@sample.example',
      'bank_name': 'State Bank of India',
      'branch_name': 'Howrah Main',
      'account_no': '123456789012',
      'ifsc': 'SBIN0001234',
      'micr': '700002001',
      'signatory_title': 'PARTNER',
      'declaration':
          'We declare that this invoice shows the actual price of the goods described.',
    });
    final String receiverJson = jsonEncode(<String, Object?>{
      'name': 'Sample Receiver HQ',
      'address': 'Kolkata',
      'state_name': 'West Bengal',
      'state_code': '19',
      'gstin': '19REC00000001Z1',
    });
    final String consigneeJson = jsonEncode(<String, Object?>{
      'name': 'Sample Consignee Depot',
      'address': 'Patna, Bihar',
      'state_name': 'Bihar',
      'state_code': '10',
      'gstin': '10CON00000001Z1',
    });

    final InvoiceRecord invoice = InvoiceRecord(
      id: 'inv-1',
      updatedAtUtc: 1,
      syncVersion: 1,
      originDeviceId: 'dev-1',
      companyId: 'co-1',
      invNo: 'SI/ER/26-27/0036',
      invDate: '24.12.2026',
      challanNo: 'CH-0036',
      challanDate: '24.12.2026',
      vehicleNo: 'WB11AB1234',
      supplyDt: '24.12.2026 10:30',
      placeOfSupply: '10',
      receiverId: 'r-1',
      receiverSnapshotJson: receiverJson,
      consigneeId: 'c-1',
      consigneeSnapshotJson: consigneeJson,
      sellerSnapshotJson: sellerJson,
      grossPaise: 17550000,
      fwdMode: 'PER_UNIT',
      fwdRatePaise: 450,
      fwdTotalPaise: 877500,
      frtPaise: 0,
      taxablePaise: 18427500,
      taxType: 'IGST',
      gstBps: 1800,
      cgstPaise: 0,
      sgstPaise: 0,
      igstPaise: 3316950,
      netPaise: 21744450,
      packingNote: 'Wooden Cases',
      enclosures: 'P O & G.C.',
    );

    final List<InvoiceItemRecord> items = <InvoiceItemRecord>[
      const InvoiceItemRecord(
        id: 'item-1',
        updatedAtUtc: 1,
        syncVersion: 1,
        originDeviceId: 'dev-1',
        invoiceId: 'inv-1',
        slNo: 1,
        orderNoDate: '55231232.1.01025 DT. 21.10.2023.',
        description: 'Brake Block IRS Spec',
        hsnCode: '8607',
        qtyDecimal: '1950',
        unit: 'NOS',
        ratePaise: 9000,
        amountPaise: 17550000,
      ),
    ];

    final BuiltInvoicePdf built = await PdfInvoiceBuilder.build(
      invoice: invoice,
      items: items,
    );

    expect(built.bytes.length, greaterThan(1000));
    expect(latin1.decode(built.bytes.sublist(0, 5)), '%PDF-');
    expect(built.signatureBounds.width, 170.0);
    expect(built.signatureBounds.height, 55.0);
    expect(built.signaturePageIndex, 0);

    final PdfDocument parsed = PdfDocument(inputBytes: built.bytes);
    final String text = PdfTextExtractor(parsed)
        .extractText()
        .replaceAll(RegExp(r'\s+'), ' ');
    parsed.dispose();

    expect(text, contains('GST TAX INVOICE'));
    expect(text, contains('SAMPLE INDUSTRIES'));
    expect(text, contains('1,75,500.00'));
    expect(text, contains('8,775.00'));
    expect(text, contains('1,84,275.00'));
    expect(text, contains('33,169.50'));
    expect(text, contains('2,17,444.50'));
    expect(text, contains('One Thousand Nine Hundred Fifty Nos only'));
    expect(text, contains('Rupees Ninety Only.'));
    expect(
      text,
      contains(
        'Two Lakh Seventeen Thousand Four Hundred Forty Four And Paise Fifty Only.',
      ),
    );
    expect(text, contains('For SAMPLE INDUSTRIES'));
    expect(text, contains('PARTNER'));
    expect(text, contains('PO DATE'));
    expect(text, contains('24/12/2026'));
    expect(text, contains('24/12/2026 10:30'));
    expect(text, contains('21/10/2023'));
    expect(text, isNot(contains('24.12.2026')));
    // Watermark must be rasterized (not selectable text glyphs): seller name
    // appears only in the header and "For ..." signatory line (2 occurrences).
    expect(
      RegExp('SAMPLE INDUSTRIES').allMatches(text).length,
      2,
    );
  });

  test('PdfInvoiceBuilder renders very long receiver and consignee names in full', () async {
    const String longReceiverName =
        'Eastern Railway Heavy Mechanical & Electrical Engineering Stores Directorate Headquarters Division';
    const String longConsigneeName =
        'Senior Materials Manager Diesel Locomotive Maintenance Workshop Jamalpur Eastern Railway Complex';

    final InvoiceRecord invoice = InvoiceRecord(
      id: 'inv-long',
      updatedAtUtc: 1,
      syncVersion: 1,
      originDeviceId: 'dev-1',
      companyId: 'co-1',
      invNo: 'SI/ER/26-27/0099',
      invDate: '24.12.2026',
      placeOfSupply: '10',
      receiverId: 'r-1',
      receiverSnapshotJson: jsonEncode(<String, Object?>{
        'name': longReceiverName,
        'address': '17 Netaji Subhas Road\nKolkata - 700001',
        'state_name': 'West Bengal',
        'state_code': '19',
        'gstin': '19REC00000001Z1',
      }),
      consigneeId: 'c-1',
      consigneeSnapshotJson: jsonEncode(<String, Object?>{
        'name': longConsigneeName,
        'address': 'Jamalpur Workshop Main Gate\nMunger - 811214',
        'state_name': 'Bihar',
        'state_code': '10',
        'gstin': '10CON00000001Z1',
      }),
      sellerSnapshotJson: jsonEncode(<String, Object?>{
        'name': 'SAMPLE INDUSTRIES',
        'address': 'Howrah - 711101',
        'state_name': 'West Bengal',
        'state_code': '19',
        'gstin': '19ABCDE1234F1Z5',
        'pan': 'ABCDE1234F',
        'phone': '9876543210',
        'email': 'billing@sample.example',
        'bank_name': 'SBI',
        'branch_name': 'Main',
        'account_no': '123',
        'ifsc': 'SBIN0001234',
        'micr': '700002001',
        'signatory_title': 'PARTNER',
        'declaration': 'Actual price declared.',
      }),
      grossPaise: 10000,
      fwdMode: 'FLAT',
      taxablePaise: 10000,
      taxType: 'IGST',
      gstBps: 1800,
      igstPaise: 1800,
      netPaise: 11800,
    );

    final BuiltInvoicePdf built = await PdfInvoiceBuilder.build(
      invoice: invoice,
      items: const <InvoiceItemRecord>[],
    );
    final PdfDocument parsed = PdfDocument(inputBytes: built.bytes);
    final String text = PdfTextExtractor(parsed)
        .extractText()
        .replaceAll(RegExp(r'\s+'), ' ');
    parsed.dispose();

    expect(text, contains(longReceiverName));
    expect(text, contains(longConsigneeName));
    expect(text, contains('700001'));
    expect(text, contains('811214'));
  });

  test('DscExternalPdfSigner hashes payload to 32-byte SHA-256 and delegates', () async {
    final _FakeDscProvider fakeDsc = _FakeDscProvider();
    final DscCertificate cert = DscCertificate(
      thumbprint: 'ABCDEF0123',
      subjectCommonName: 'TEST SIGNER',
      serialNumber: '01',
      spkiBase64: '',
      notAfterUtc: DateTime.utc(2027, 1, 1),
    );
    final DscExternalPdfSigner signer = DscExternalPdfSigner(
      dscProvider: fakeDsc,
      certificate: cert,
    );
    expect(signer.hashAlgorithm, DigestAlgorithm.sha256);

    final SignerResult? result = await signer.sign(
      utf8.encode('cms-signed-attrs'),
    );
    expect(result?.signedData.length, 256);
    expect(fakeDsc.lastThumbprint, 'ABCDEF0123');
    expect(fakeDsc.lastDigest?.length, 32);
    expect(
      () => signer.signSync(utf8.encode('cms-signed-attrs')),
      throwsUnsupportedError,
    );

    final String hex = await PdfSignerService.sha256Hex(utf8.encode('abc'));
    expect(
      hex,
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
  });

  test('PdfSignerService guards SIGNED invoices and missing certDer', () async {
    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.ensureInitialized();
    final SyncOutboxRepo outbox = SyncOutboxRepo(db);
    final AuditRepo audit = AuditRepo(db);
    final CompanyRepo companyRepo = CompanyRepo(db, outbox);
    final PartyRepo partyRepo = PartyRepo(db, outbox);
    final InvoiceRepo invoiceRepo = InvoiceRepo(
      db: db,
      companyRepo: companyRepo,
      partyRepo: partyRepo,
      outboxRepo: outbox,
      auditRepo: audit,
    );
    final PdfSignerService service = PdfSignerService(
      dscProvider: _FakeDscProvider(),
      invoiceRepo: invoiceRepo,
    );

    final CompanyRecord seller = await companyRepo.create(
      name: 'S',
      address: 'A',
      stateName: 'WB',
      stateCode: '19',
      gstin: '19ABCDE1234F1Z5',
      pan: 'ABCDE1234F',
      phone: '9876543210',
      email: 'a@b.co',
      bankName: 'SBI',
      branchName: 'M',
      accountNo: '1',
      ifsc: 'SBIN0001234',
      micr: '1',
      signatoryTitle: 'PARTNER',
      declaration: 'D',
      defaultEnclosures: 'E',
      invPrefix: 'S',
      currentFy: '26-27',
    );
    final PartyRecord p1 = await partyRepo.create(
      companyId: seller.id,
      role: PartyRole.both,
      name: 'P',
      address: 'A',
      stateName: 'WB',
      stateCode: '19',
      gstin: '19ABCDE1234F1Z5',
      defaultPos: '19',
    );
    final InvoiceRecord draft = await invoiceRepo.createDraft(
      companyId: seller.id,
      invDate: '24.12.2026',
      placeOfSupply: '19',
      receiverId: p1.id,
      consigneeId: p1.id,
      grossPaise: 100,
      fwdMode: 'FLAT',
      taxablePaise: 100,
      taxType: 'CGST_SGST',
      gstBps: 1800,
      cgstPaise: 9,
      sgstPaise: 9,
      netPaise: 118,
      items: const <InvoiceItemDraftInput>[],
    );

    final Directory tmp = Directory.systemTemp.createTempSync('pdf_sig_test_');
    addTearDown(() {
      if (tmp.existsSync()) {
        tmp.deleteSync(recursive: true);
      }
    });

    await expectLater(
      service.signAndCommit(
        invoice: draft,
        items: const <InvoiceItemRecord>[],
        certificate: DscCertificate(
          thumbprint: 'AA',
          subjectCommonName: 'CN',
          serialNumber: '01',
          spkiBase64: '',
          notAfterUtc: DateTime.utc(2027, 1, 1),
        ),
        outputDir: tmp,
        authMode: 'PASSWORD',
      ),
      throwsArgumentError,
    );

    final InvoiceRecord signed = await invoiceRepo.markSigned(
      invoiceId: draft.id,
      signedPdfPath: 'x.pdf',
      signedPdfSha256: 'a' * 64,
      signerCn: 'CN',
      authMode: 'PASSWORD',
    );
    await expectLater(
      service.signAndCommit(
        invoice: signed,
        items: const <InvoiceItemRecord>[],
        certificate: DscCertificate(
          thumbprint: 'AA',
          subjectCommonName: 'CN',
          serialNumber: '01',
          spkiBase64: '',
          notAfterUtc: DateTime.utc(2027, 1, 1),
          certDer: Uint8List.fromList(<int>[1, 2, 3]),
        ),
        outputDir: tmp,
        authMode: 'PASSWORD',
      ),
      throwsStateError,
    );
    await db.close();
  });
}
