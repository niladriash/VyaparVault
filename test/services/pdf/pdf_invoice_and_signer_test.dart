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
    // appears only in the header, Bank "A/c Holder", and "For ..." signatory (3 occurrences).
    expect(
      RegExp('SAMPLE INDUSTRIES').allMatches(text).length,
      3,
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

  test(
    'PdfInvoiceBuilder honors includeWatermark toggle (smaller PDF without image)',
    () async {
      final String sellerJson = jsonEncode(<String, Object?>{
        'name': 'WATERMARK CHECK LTD',
        'address': '10 Test Road',
        'state_name': 'West Bengal',
        'state_code': '19',
        'gstin': '19ABCDE1234F1Z5',
      });
      final InvoiceRecord inv = InvoiceRecord(
        id: 'inv-wm',
        updatedAtUtc: 1,
        syncVersion: 1,
        originDeviceId: 'dev-1',
        companyId: 'co-1',
        invNo: 'WM/26-27/0001',
        invDate: '30/12/2026',
        challanNo: 'CH-1',
        challanDate: '30/12/2026',
        vehicleNo: '',
        supplyDt: '30/12/2026',
        placeOfSupply: '19',
        receiverId: 'r1',
        receiverSnapshotJson: jsonEncode(<String, Object?>{
          'name': 'Buyer',
          'state_name': 'West Bengal',
          'state_code': '19',
          'gstin': '19ABCDE1234F1Z5',
        }),
        consigneeId: 'c1',
        consigneeSnapshotJson: jsonEncode(<String, Object?>{
          'name': 'Consignee',
          'state_name': 'West Bengal',
          'state_code': '19',
          'gstin': '19ABCDE1234F1Z5',
        }),
        sellerSnapshotJson: sellerJson,
        grossPaise: 10000,
        fwdMode: 'FLAT',
        fwdRatePaise: 0,
        fwdTotalPaise: 0,
        frtPaise: 0,
        taxablePaise: 10000,
        taxType: 'CGST_SGST',
        gstBps: 1800,
        cgstPaise: 900,
        sgstPaise: 900,
        igstPaise: 0,
        netPaise: 11800,
        packingNote: '',
        enclosures: '',
        status: InvoiceStatus.draft,
      );
      final List<InvoiceItemRecord> items = <InvoiceItemRecord>[
        const InvoiceItemRecord(
          id: 'item-wm',
          updatedAtUtc: 1,
          syncVersion: 1,
          originDeviceId: 'dev-1',
          invoiceId: 'inv-wm',
          slNo: 1,
          orderNoDate: '',
          description: 'Sample Item',
          hsnCode: '8607',
          qtyDecimal: '1',
          unit: 'NOS',
          ratePaise: 10000,
          amountPaise: 10000,
        ),
      ];

      final BuiltInvoicePdf withWm = await PdfInvoiceBuilder.build(
        invoice: inv,
        items: items,
        includeWatermark: true,
      );
      final BuiltInvoicePdf withoutWm = await PdfInvoiceBuilder.build(
        invoice: inv,
        items: items,
        includeWatermark: false,
      );

      final String withRaw = latin1.decode(withWm.bytes);
      final String withoutRaw = latin1.decode(withoutWm.bytes);
      expect(withRaw.contains('/Subtype /Image'), isTrue);
      expect(withoutRaw.contains('/Subtype /Image'), isFalse);
      expect(withoutWm.bytes.length, lessThan(withWm.bytes.length));
    },
  );

  test(
    'PdfInvoiceBuilder Group 1: E.&O.E., tax words, Total Qty, A/c Holder, UTGST, and 3-copy mode',
    () async {
      final InvoiceRecord utInv = InvoiceRecord(
        id: 'inv-g1',
        updatedAtUtc: 1,
        syncVersion: 1,
        originDeviceId: 'dev-1',
        companyId: 'co-1',
        invNo: 'G1/26-27/0001',
        invDate: '30/12/2026',
        challanNo: 'CH-1',
        challanDate: '30/12/2026',
        vehicleNo: '',
        supplyDt: '30/12/2026',
        placeOfSupply: '04', // Chandigarh (UT without legislature -> UTGST)
        receiverId: 'r1',
        receiverSnapshotJson: jsonEncode(<String, Object?>{
          'name': 'UT Buyer',
          'state_name': 'Chandigarh',
          'state_code': '04',
          'gstin': '04ABCDE1234F1Z5',
        }),
        consigneeId: 'c1',
        consigneeSnapshotJson: jsonEncode(<String, Object?>{
          'name': 'UT Consignee',
          'state_name': 'Chandigarh',
          'state_code': '04',
          'gstin': '04ABCDE1234F1Z5',
        }),
        sellerSnapshotJson: jsonEncode(<String, Object?>{
          'name': 'ACME STEELS',
          'address': 'Plot 1',
          'state_name': 'Chandigarh',
          'state_code': '04',
          'gstin': '04ABCDE1234F1Z5',
          'bank_name': 'SBI',
          'account_no': '123456',
          'ifsc': 'SBIN0001234',
        }),
        grossPaise: 2160000,
        fwdMode: 'FLAT',
        fwdRatePaise: 0,
        fwdTotalPaise: 0,
        frtPaise: 0,
        taxablePaise: 2160000,
        taxType: 'CGST_SGST',
        gstBps: 1800,
        cgstPaise: 194400,
        sgstPaise: 194400,
        igstPaise: 0,
        netPaise: 2548800,
        packingNote: '',
        enclosures: '',
        status: InvoiceStatus.draft,
      );
      final List<InvoiceItemRecord> uniformItems = <InvoiceItemRecord>[
        const InvoiceItemRecord(
          id: 'i1',
          updatedAtUtc: 1,
          syncVersion: 1,
          originDeviceId: 'dev-1',
          invoiceId: 'inv-g1',
          slNo: 1,
          description: 'MIG Wire 1.2mm',
          hsnCode: '7229',
          qtyDecimal: '125',
          unit: 'KGS',
          ratePaise: 9600,
          amountPaise: 1200000,
        ),
        const InvoiceItemRecord(
          id: 'i2',
          updatedAtUtc: 1,
          syncVersion: 1,
          originDeviceId: 'dev-1',
          invoiceId: 'inv-g1',
          slNo: 2,
          description: 'MIG Wire 0.8mm',
          hsnCode: '7229',
          qtyDecimal: '100',
          unit: 'KGS',
          ratePaise: 9600,
          amountPaise: 960000,
        ),
      ];

      final BuiltInvoicePdf built3 = await PdfInvoiceBuilder.build(
        invoice: utInv,
        items: uniformItems,
        includeWatermark: false,
        copyLabels: PdfInvoiceBuilder.triplicateCopyLabels,
      );
      final PdfDocument doc = PdfDocument(inputBytes: built3.bytes);
      expect(doc.pages.count, 3);
      final String text = PdfTextExtractor(doc).extractText();
      doc.dispose();

      expect(text, contains('ORIGINAL FOR RECIPIENT'));
      expect(text, contains('DUPLICATE FOR TRANSPORTER'));
      expect(text, contains('TRIPLICATE FOR SUPPLIER'));
      expect(text, contains('Page 1 of 3'));
      expect(text, contains('Page 3 of 3'));
      expect(text, contains('E. & O.E.'));
      expect(text, contains('Tax Amount (in words)'));
      expect(text, contains('Three Thousand Eight Hundred Eighty Eight'));
      expect(text, contains('Total Qty'));
      expect(text, contains('225 KGS'));
      expect(text, contains('A/c Holder'));
      expect(text, contains('ACME STEELS'));
      expect(text, contains('UTGST 9%'));
    },
  );

  test(
    'PdfInvoiceBuilder Group 2: HSN/SAC tax summary table & optional Round-Off to ₹1',
    () async {
      final InvoiceRecord inv = InvoiceRecord(
        id: 'inv-g2',
        updatedAtUtc: 1,
        syncVersion: 1,
        originDeviceId: 'dev-1',
        companyId: 'co-1',
        invNo: 'G2/26-27/0002',
        invDate: '30/12/2026',
        challanNo: 'CH-2',
        challanDate: '30/12/2026',
        vehicleNo: 'WB11CD5678',
        supplyDt: '30/12/2026',
        placeOfSupply: '19',
        receiverId: 'r1',
        receiverSnapshotJson: jsonEncode(<String, Object?>{
          'name': 'Demo Buyer',
          'state_name': 'West Bengal',
          'state_code': '19',
          'gstin': '19ABCDE1234F1Z5',
        }),
        consigneeId: 'c1',
        consigneeSnapshotJson: jsonEncode(<String, Object?>{
          'name': 'Demo Consignee',
          'state_name': 'West Bengal',
          'state_code': '19',
          'gstin': '19ABCDE1234F1Z5',
        }),
        sellerSnapshotJson: jsonEncode(<String, Object?>{
          'name': 'ACME STEELS',
          'address': 'Plot 1',
          'state_name': 'West Bengal',
          'state_code': '19',
          'gstin': '19ABCDE1234F1Z5',
        }),
        grossPaise: 30000,
        fwdMode: 'FLAT',
        fwdRatePaise: 0,
        fwdTotalPaise: 0,
        frtPaise: 0,
        taxablePaise: 30000,
        taxType: 'CGST_SGST',
        gstBps: 1800,
        cgstPaise: 2700,
        sgstPaise: 2700,
        igstPaise: 0,
        netPaise: 35460, // rem 60 >= 50 -> Round Off +0.40 -> 355.00
        packingNote: '',
        enclosures: '',
        status: InvoiceStatus.draft,
      );
      final List<InvoiceItemRecord> multiHsnItems = <InvoiceItemRecord>[
        const InvoiceItemRecord(
          id: 'i1',
          updatedAtUtc: 1,
          syncVersion: 1,
          originDeviceId: 'dev-1',
          invoiceId: 'inv-g2',
          slNo: 1,
          description: 'MIG Wire',
          hsnCode: '7229',
          qtyDecimal: '1',
          unit: 'KGS',
          ratePaise: 10000,
          amountPaise: 10000,
        ),
        const InvoiceItemRecord(
          id: 'i2',
          updatedAtUtc: 1,
          syncVersion: 1,
          originDeviceId: 'dev-1',
          invoiceId: 'inv-g2',
          slNo: 2,
          description: 'Tail Lamp Bracket',
          hsnCode: '8607',
          qtyDecimal: '2',
          unit: 'NOS',
          ratePaise: 10000,
          amountPaise: 20000,
        ),
      ];

      final BuiltInvoicePdf built = await PdfInvoiceBuilder.build(
        invoice: inv,
        items: multiHsnItems,
        includeWatermark: false,
        roundOffToRupee: true,
      );
      final PdfDocument doc = PdfDocument(inputBytes: built.bytes);
      final String text = PdfTextExtractor(doc).extractText();
      doc.dispose();

      expect(text, contains('HSN/SAC'));
      expect(text, contains('7229'));
      expect(text, contains('8607'));
      expect(text, contains('Total Tax'));
      expect(text, contains('Round Off'));
      expect(text, contains('+0.40'));
      expect(text, contains('355.00'));
      expect(text, contains('Three Hundred Fifty Five Only'));
    },
  );

  test(
    'PdfInvoiceBuilder Group 3: Trade/Dispatch fields & mixed per-line GST (12% + 18%)',
    () async {
      final InvoiceRecord inv = InvoiceRecord(
        id: 'inv-g3',
        updatedAtUtc: 1,
        syncVersion: 1,
        originDeviceId: 'dev-1',
        companyId: 'co-1',
        invNo: 'G3/26-27/0003',
        invDate: '30/12/2026',
        challanNo: 'CH-3',
        challanDate: '30/12/2026',
        vehicleNo: 'WB11XY9876',
        supplyDt: '30/12/2026',
        placeOfSupply: '19',
        receiverId: 'r1',
        receiverSnapshotJson: jsonEncode(<String, Object?>{
          'name': 'Demo Buyer',
          'state_name': 'West Bengal',
          'state_code': '19',
          'gstin': '19ABCDE1234F1Z5',
        }),
        consigneeId: 'c1',
        consigneeSnapshotJson: jsonEncode(<String, Object?>{
          'name': 'Demo Consignee',
          'state_name': 'West Bengal',
          'state_code': '19',
          'gstin': '19ABCDE1234F1Z5',
        }),
        sellerSnapshotJson: jsonEncode(<String, Object?>{
          'name': 'ACME STEELS',
          'address': 'Plot 1',
          'state_name': 'West Bengal',
          'state_code': '19',
          'gstin': '19ABCDE1234F1Z5',
        }),
        grossPaise: 300000,
        fwdMode: 'FLAT',
        fwdRatePaise: 0,
        fwdTotalPaise: 0,
        frtPaise: 0,
        taxablePaise: 300000,
        taxType: 'CGST_SGST',
        gstBps: 1800,
        cgstPaise: 24000, // 60.00 + 180.00
        sgstPaise: 24000, // 60.00 + 180.00
        igstPaise: 0,
        netPaise: 348000,
        packingNote: '',
        enclosures: '',
        paymentTerms: '30 Days Credit / NEFT',
        referenceNoDate: 'REF-99 / 28/12/2026',
        dispatchedThrough: 'VRL Logistics',
        destination: 'Howrah',
        deliveryTerms: 'F.O.R. Destination',
        status: InvoiceStatus.draft,
      );
      final List<InvoiceItemRecord> items = <InvoiceItemRecord>[
        const InvoiceItemRecord(
          id: 'g3-1',
          updatedAtUtc: 1,
          syncVersion: 1,
          originDeviceId: 'dev-1',
          invoiceId: 'inv-g3',
          slNo: 1,
          description: 'Gasket Sheet',
          hsnCode: '6815',
          qtyDecimal: '10',
          unit: 'NOS',
          ratePaise: 10000,
          amountPaise: 100000,
          gstBps: 1200, // 12%
        ),
        const InvoiceItemRecord(
          id: 'g3-2',
          updatedAtUtc: 1,
          syncVersion: 1,
          originDeviceId: 'dev-1',
          invoiceId: 'inv-g3',
          slNo: 2,
          description: 'Tail Lamp Bracket',
          hsnCode: '8607',
          qtyDecimal: '10',
          unit: 'NOS',
          ratePaise: 20000,
          amountPaise: 200000,
          gstBps: 1800, // 18%
        ),
      ];

      final BuiltInvoicePdf built = await PdfInvoiceBuilder.build(
        invoice: inv,
        items: items,
        includeWatermark: false,
      );
      final PdfDocument doc = PdfDocument(inputBytes: built.bytes);
      final String text = PdfTextExtractor(doc).extractText();
      doc.dispose();

      expect(text, contains('30 Days Credit / NEFT'));
      expect(text, contains('REF-99 / 28/12/2026'));
      expect(text, contains('VRL Logistics'));
      expect(text, contains('Howrah'));
      expect(text, contains('F.O.R. Destination'));
      expect(text, contains('6%'));
      expect(text, contains('60.00'));
      expect(text, contains('9%'));
      expect(text, contains('180.00'));
      expect(text, contains('480.00'));
    },
  );

  test(
    'PdfInvoiceBuilder Group 4: optional e-Invoice strip (IRN, Ack, vector QR) hidden when blank',
    () async {
      final InvoiceRecord base = InvoiceRecord(
        id: 'inv-g4',
        updatedAtUtc: 1,
        syncVersion: 1,
        originDeviceId: 'dev-1',
        companyId: 'co-1',
        invNo: 'G4/26-27/0004',
        invDate: '30/12/2026',
        challanNo: 'CH-4',
        challanDate: '30/12/2026',
        placeOfSupply: '19',
        receiverId: 'r1',
        receiverSnapshotJson: jsonEncode(<String, Object?>{
          'name': 'Demo Buyer',
          'state_name': 'West Bengal',
          'state_code': '19',
          'gstin': '19ABCDE1234F1Z5',
        }),
        consigneeId: 'c1',
        consigneeSnapshotJson: jsonEncode(<String, Object?>{
          'name': 'Demo Consignee',
          'state_name': 'West Bengal',
          'state_code': '19',
          'gstin': '19ABCDE1234F1Z5',
        }),
        sellerSnapshotJson: jsonEncode(<String, Object?>{
          'name': 'ACME STEELS',
          'address': 'Plot 1',
          'state_name': 'West Bengal',
          'state_code': '19',
          'gstin': '19ABCDE1234F1Z5',
        }),
        grossPaise: 100000,
        fwdMode: 'FLAT',
        taxablePaise: 100000,
        taxType: 'CGST_SGST',
        gstBps: 1800,
        cgstPaise: 9000,
        sgstPaise: 9000,
        netPaise: 118000,
        status: InvoiceStatus.draft,
      );
      final List<InvoiceItemRecord> items = <InvoiceItemRecord>[
        const InvoiceItemRecord(
          id: 'g4-1',
          updatedAtUtc: 1,
          syncVersion: 1,
          originDeviceId: 'dev-1',
          invoiceId: 'inv-g4',
          slNo: 1,
          description: 'Steel Plate',
          hsnCode: '7208',
          qtyDecimal: '10',
          unit: 'KGS',
          ratePaise: 10000,
          amountPaise: 100000,
        ),
      ];

      // Without e-Invoice fields: strip MUST stay completely hidden.
      final BuiltInvoicePdf withoutEInv = await PdfInvoiceBuilder.build(
        invoice: base,
        items: items,
        includeWatermark: false,
      );
      final PdfDocument docWithout = PdfDocument(inputBytes: withoutEInv.bytes);
      final String textWithout = PdfTextExtractor(docWithout).extractText();
      docWithout.dispose();
      expect(textWithout, isNot(contains('e-INVOICE')));
      expect(textWithout, isNot(contains('IRN:')));
      // Empty PO hides PO NO. and PO DATE columns.
      expect(textWithout, isNot(contains('PO NO.')));
      expect(textWithout, isNot(contains('PO DATE')));

      // With e-Invoice fields: strip & vector QR render cleanly.
      final InvoiceRecord withFields = InvoiceRecord(
        id: base.id,
        updatedAtUtc: base.updatedAtUtc,
        syncVersion: base.syncVersion,
        originDeviceId: base.originDeviceId,
        companyId: base.companyId,
        invNo: base.invNo,
        invDate: base.invDate,
        challanNo: base.challanNo,
        challanDate: base.challanDate,
        placeOfSupply: base.placeOfSupply,
        receiverId: base.receiverId,
        receiverSnapshotJson: base.receiverSnapshotJson,
        consigneeId: base.consigneeId,
        consigneeSnapshotJson: base.consigneeSnapshotJson,
        sellerSnapshotJson: base.sellerSnapshotJson,
        grossPaise: base.grossPaise,
        fwdMode: base.fwdMode,
        taxablePaise: base.taxablePaise,
        taxType: base.taxType,
        gstBps: base.gstBps,
        cgstPaise: base.cgstPaise,
        sgstPaise: base.sgstPaise,
        netPaise: base.netPaise,
        irn: '8ff079126f10355bc352a3fb1f89145b839410f46fec660158a33dc1545bdf46',
        ackNo: '182624882667734',
        ackDate: '26/12/2026',
        signedQrCode: 'https://einvoice1.gst.gov.in/verify?irn=8ff079126f10355bc352',
      );
      final BuiltInvoicePdf withEInv = await PdfInvoiceBuilder.build(
        invoice: withFields,
        items: items,
        includeWatermark: false,
      );
      final PdfDocument docWith = PdfDocument(inputBytes: withEInv.bytes);
      final String textWith = PdfTextExtractor(docWith).extractText();
      docWith.dispose();
      expect(textWith, contains('e-INVOICE'));
      expect(textWith, contains('8ff079126f10355bc352a3fb1f89145b839410f46fec660158'));
      expect(textWith, contains('182624882667734'));
      expect(textWith, contains('26/12/2026'));
      // Vector QR draws dark rectangles without embedding a raster image.
      expect(withEInv.bytes.length, greaterThan(withoutEInv.bytes.length));

      // Single PO NO. hides PO DATE; multiline description formats as "Name - (Specs)".
      final BuiltInvoicePdf poOnly = await PdfInvoiceBuilder.build(
        invoice: base,
        items: const <InvoiceItemRecord>[
          InvoiceItemRecord(
            id: 'pd-1',
            updatedAtUtc: 1,
            syncVersion: 1,
            originDeviceId: 'dev-1',
            invoiceId: 'inv-g4',
            slNo: 1,
            orderNoDate: 'PO-9988',
            description: 'Brake Block\nIRS Drawing A',
            hsnCode: '8607',
            qtyDecimal: '5',
            unit: 'NOS',
            ratePaise: 10000,
            amountPaise: 50000,
          ),
        ],
        includeWatermark: false,
      );
      final PdfDocument docPoOnly = PdfDocument(inputBytes: poOnly.bytes);
      final String textPoOnly = PdfTextExtractor(docPoOnly).extractText();
      docPoOnly.dispose();
      expect(textPoOnly, contains('PO NO.'));
      expect(textPoOnly, contains('PO-9988'));
      expect(textPoOnly, isNot(contains('PO DATE')));
      expect(textPoOnly, contains('Brake Block - (IRS Drawing A)'));
    },
  );
}
