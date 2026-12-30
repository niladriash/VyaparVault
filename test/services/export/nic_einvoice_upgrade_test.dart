import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/utils/gst_calculator.dart';
import 'package:gst_billing_suite/data/db/app_database.dart';
import 'package:gst_billing_suite/data/models/company_record.dart';
import 'package:gst_billing_suite/data/models/invoice_record.dart';
import 'package:gst_billing_suite/data/models/party_record.dart';
import 'package:gst_billing_suite/data/repositories/audit_repo.dart';
import 'package:gst_billing_suite/data/repositories/company_repo.dart';
import 'package:gst_billing_suite/data/repositories/invoice_repo.dart';
import 'package:gst_billing_suite/data/repositories/party_repo.dart';
import 'package:gst_billing_suite/data/repositories/sync_outbox_repo.dart';
import 'package:gst_billing_suite/services/export/einvoice_json_export_service.dart';
import 'package:gst_billing_suite/services/export/nic_export_validator.dart';
import 'package:gst_billing_suite/services/export/nic_json_helpers.dart';
import 'package:gst_billing_suite/services/export/nic_response_importer.dart';

void main() {
  InvoiceExportBundle makeBundle({
    String invNo = '0/-bpe/er/26-27/001234',
    String invDate = '30/12/2026',
    String sellerAddr = '12 Industrial Estate, Howrah - 711105',
    String buyerAddr = 'Fairlie Place, Kolkata',
    String shipAddr = 'Liluah Workshop, Howrah - 711204',
    String buyerGstin = '19BHKPS0121C1ZN',
    String buyerState = '19',
    String hsn = '7229',
    String unit = 'KG',
    int fwdPaise = 50000,
    int frtPaise = 100000,
    String vehicleNo = 'WB11AB1234',
    int itemCount = 1,
  }) {
    final GstCalculationResult calc = GstCalculator.calculate(
      GstCalculationInput(
        lines: List<GstLineInput>.generate(
          itemCount,
          (_) => GstLineInput(quantity: Decimal.fromInt(10), ratePaise: 10000),
        ),
        sellerStateCode: '19',
        placeOfSupplyStateCode: buyerState,
        gstBps: 1800,
        fwdMode: FwdMode.flat,
        fwdRatePaise: fwdPaise,
        frtPaise: frtPaise,
      ),
    );
    final InvoiceRecord inv = InvoiceRecord(
      id: 'inv-upgrade',
      updatedAtUtc: 1,
      syncVersion: 1,
      originDeviceId: 'dev-1',
      companyId: 'co-1',
      invNo: invNo,
      invDate: invDate,
      placeOfSupply: buyerState,
      receiverId: 'r1',
      receiverSnapshotJson: jsonEncode(<String, Object?>{
        'name': 'Buyer Corp',
        'address': buyerAddr,
        'city': 'Kolkata',
        'state_name': 'West Bengal',
        'state_code': buyerState,
        'gstin': buyerGstin,
      }),
      consigneeId: 'c1',
      consigneeSnapshotJson: jsonEncode(<String, Object?>{
        'name': 'Ship Depot',
        'address': shipAddr,
        'city': 'Howrah',
        'state_name': 'West Bengal',
        'state_code': buyerState,
        'gstin': buyerGstin,
      }),
      sellerSnapshotJson: jsonEncode(<String, Object?>{
        'name': 'Bharat Precision',
        'address': sellerAddr,
        'city': 'Howrah',
        'state_name': 'West Bengal',
        'state_code': '19',
        'gstin': '19BWDPD5821L1ZE',
      }),
      grossPaise: calc.grossPaise,
      fwdMode: 'FLAT',
      fwdRatePaise: fwdPaise,
      fwdTotalPaise: calc.fwdTotalPaise,
      frtPaise: calc.frtPaise,
      taxablePaise: calc.taxablePaise,
      taxType: buyerState == '19' ? 'CGST_SGST' : 'IGST',
      gstBps: 1800,
      cgstPaise: calc.cgstPaise,
      sgstPaise: calc.sgstPaise,
      igstPaise: calc.igstPaise,
      netPaise: calc.netPaise,
      vehicleNo: vehicleNo,
    );
    return InvoiceExportBundle(
      invoice: inv,
      items: List<InvoiceItemRecord>.generate(
        itemCount,
        (int i) => InvoiceItemRecord(
          id: 'i-$i',
          updatedAtUtc: 1,
          syncVersion: 1,
          originDeviceId: 'dev-1',
          invoiceId: 'inv-upgrade',
          slNo: i + 1,
          description: 'MIG Wire $i',
          hsnCode: hsn,
          qtyDecimal: '10',
          unit: unit,
          ratePaise: 10000,
          amountPaise: 100000,
        ),
      ),
    );
  }

  test('All 5 NIC v1.1 schema fixes work accurately', () {
    final String json = EinvoiceJsonExportService.buildJson(
      <InvoiceExportBundle>[
        makeBundle(
          invNo: '0/-bpe/er/26-27/001234',
          buyerAddr: 'Fairlie Place, Kolkata', // no PIN -> omit BuyerDtls.Pin
          unit: 'KG',
          fwdPaise: 50000,
          frtPaise: 100000,
        ),
      ],
    );
    final Map<String, Object?> doc =
        (jsonDecode(json) as List<Object?>).first as Map<String, Object?>;

    // 1. AssAmt == TotAmt on every line; FWD+FRT emitted as separate charge line.
    final List<Object?> items = doc['ItemList'] as List<Object?>;
    expect(items, hasLength(2));
    final Map<String, Object?> goods = items[0] as Map<String, Object?>;
    final Map<String, Object?> charge = items[1] as Map<String, Object?>;
    expect(goods['TotAmt'], 1000.00);
    expect(goods['AssAmt'], 1000.00);
    expect(goods['Unit'], 'KGS'); // Fix 5: KG -> KGS
    expect(charge['IsServc'], 'Y');
    expect(charge['AssAmt'], 1500.00);
    expect(charge['Unit'], 'OTH');
    // Sum of TotItemVal equals ValDtls.TotInvVal (2950.00).
    expect(
      ((goods['TotItemVal'] as num) + (charge['TotItemVal'] as num)).toStringAsFixed(2),
      '2950.00',
    );

    // 2. DocDtls.No uppercase, no leading 0/-, max 16 chars.
    final String docNo = (doc['DocDtls'] as Map<String, Object?>)['No'] as String;
    expect(NicJsonHelpers.docNoRegex.hasMatch(docNo), isTrue);
    expect(docNo.length, lessThanOrEqualTo(16));
    expect(docNo, 'BPE/ER/26-27/001');

    // 3. Optional BuyerDtls.Pin omitted (never 0); Seller/Ship valid 6-digit PINs.
    final Map<String, Object?> buyer = doc['BuyerDtls'] as Map<String, Object?>;
    expect(buyer.containsKey('Pin'), isFalse);
    expect((doc['SellerDtls'] as Map<String, Object?>)['Pin'], 711105);
    expect((doc['ShipDtls'] as Map<String, Object?>)['Pin'], 711204);

    // 4. Addr2 omitted when absent / <3 chars; no '-' fallback.
    expect(buyer.containsKey('Addr2'), isFalse);
    expect(NicJsonHelpers.normalizeUqc('UNKNOWN_UNIT'), 'OTH');
    final (String a1, String? a2) = NicJsonHelpers.splitAddr('${'A' * 100}xy');
    expect(a1.length, 100);
    expect(a2, isNull); // <3 chars omitted
  });

  test('NicExportValidator catches GSTIN, HSN, date, count, 2MB, and EWB rules', () {
    final DateTime today = DateTime(2026, 12, 30);

    // Valid invoice warns only on missing optional Buyer PIN.
    final InvoiceExportBundle ok = makeBundle(invNo: 'BPE/26-27/1');
    final NicValidationResult rOk = NicExportValidator.validate(
      bundles: <InvoiceExportBundle>[ok],
      exportedJson: '{}',
      today: today,
    );
    expect(rOk.isValid, isTrue);
    expect(rOk.warnings.join(' '), contains('Buyer PIN'));

    // GSTIN prefix mismatch, bad HSN, future date, missing Seller/Ship PIN.
    final InvoiceExportBundle bad = makeBundle(
      invNo: 'BPE/26-27/2',
      invDate: '05/01/2027',
      sellerAddr: 'No pin here',
      shipAddr: 'No pin here',
      buyerGstin: '27BHKPS0121C1ZN',
      buyerState: '19',
      hsn: '72',
    );
    final NicValidationResult rBad = NicExportValidator.validate(
      bundles: <InvoiceExportBundle>[bad],
      exportedJson: '{}',
      today: today,
    );
    expect(rBad.isValid, isFalse);
    final String errText = rBad.errors.join('\n');
    expect(errText, contains('GSTIN prefix'));
    expect(errText, contains('HSN/SAC'));
    expect(errText, contains('future'));
    expect(errText, contains('Seller PIN'));
    expect(errText, contains('Ship-To PIN'));

    // State 96 SEZ/export exception bypasses GSTIN prefix match.
    final InvoiceExportBundle sez = makeBundle(
      invNo: 'EXP/26-27/1',
      buyerGstin: '99EXPORT00001Z1',
      buyerState: '96',
    );
    final NicValidationResult rSez = NicExportValidator.validate(
      bundles: <InvoiceExportBundle>[sez],
      exportedJson: '{}',
      today: today,
    );
    expect(rSez.errors.any((String e) => e.contains('GSTIN prefix')), isFalse);

    // >1000 items & >2MB JSON rejected.
    final InvoiceExportBundle huge = makeBundle(invNo: 'HUGE/1', itemCount: 1001);
    final NicValidationResult rHuge = NicExportValidator.validate(
      bundles: <InvoiceExportBundle>[huge],
      exportedJson: 'x' * (NicExportValidator.maxJsonBytes + 1),
      today: today,
    );
    expect(rHuge.errors.join('\n'), contains('1000'));
    expect(rHuge.errors.join('\n'), contains('2 MB'));

    // EWB rules: non-INV rejected, Road needs Vehicle No, Rail needs Doc No+Date,
    // TransId-only = Part-A allowed, same PIN >100km & >4000km rejected.
    final NicValidationResult ewbCrn = NicExportValidator.validate(
      bundles: <InvoiceExportBundle>[ok],
      exportedJson: '{}',
      forEwayBill: true,
      ewbContext: const EwayTransportContext(docType: 'CRN'),
      today: today,
    );
    expect(ewbCrn.errors.join('\n'), contains('Invoices (INV) only'));

    final NicValidationResult ewbPartA = NicExportValidator.validate(
      bundles: <InvoiceExportBundle>[makeBundle(invNo: 'PA/1', vehicleNo: '')],
      exportedJson: '{}',
      forEwayBill: true,
      ewbContext: const EwayTransportContext(
        transId: '19ABCDE1234F1Z5',
        transDistance: 50,
      ),
      today: today,
    );
    expect(ewbPartA.isValid, isTrue);

    final NicValidationResult ewbRail = NicExportValidator.validate(
      bundles: <InvoiceExportBundle>[ok],
      exportedJson: '{}',
      forEwayBill: true,
      ewbContext: const EwayTransportContext(transMode: 2, transDistance: 4500),
      today: today,
    );
    expect(ewbRail.errors.join('\n'), contains('Transport Doc No.'));
    expect(ewbRail.errors.join('\n'), contains('4000 km'));

    final InvoiceExportBundle samePin = makeBundle(
      invNo: 'SP/1',
      sellerAddr: 'Road A, Howrah - 711105',
      shipAddr: 'Road B, Howrah - 711105',
    );
    final NicValidationResult ewbSamePin = NicExportValidator.validate(
      bundles: <InvoiceExportBundle>[samePin],
      exportedJson: '{}',
      forEwayBill: true,
      ewbContext: const EwayTransportContext(
        vehicleNo: 'WB11AB1234',
        transDistance: 150,
      ),
      today: today,
    );
    expect(ewbSamePin.errors.join('\n'), contains('0–100 km'));
  });

  test(
    'NicResponseImporter parses SampleJson and persists onto SIGNED invoice without tripping immutability trigger',
    () async {
      final String sampleResponse = jsonEncode(<Map<String, Object?>>[
        <String, Object?>{
          'AckNo': 182624882667734,
          'AckDt': '2026-12-26 14:35:20',
          'Irn':
              '8ff079126f10355bc352a3fb1f89145b839410f46fec660158a33dc1545bdf46',
          'SignedQRCode': 'SAMPLE_SIGNED_QR_JWT',
          'EwbNo': 331009988776,
          'EwbDt': '2026-12-26 14:36:00',
          'EwbValidTill': '2026-12-27 23:59:00',
          'DocDtls': <String, Object?>{'No': 'SI/26-27/0001'},
        },
      ]);

      final List<NicSignedResponse> parsed =
          NicResponseImporter.parseResponses(sampleResponse);
      expect(parsed, hasLength(1));
      expect(parsed.first.ackNo, '182624882667734');
      expect(parsed.first.ackDate, '26/12/2026');
      expect(parsed.first.ewbNo, '331009988776');
      expect(parsed.first.ewbValidTill, '27/12/2026');
      expect(parsed.first.docNo, 'SI/26-27/0001');

      // Real SQLite DB with immutability triggers active.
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

      final CompanyRecord co = await companyRepo.create(
        name: 'Sample Industries',
        address: 'Howrah - 711105',
        stateName: 'West Bengal',
        stateCode: '19',
        gstin: '19ABCDE1234F1Z5',
        pan: 'ABCDE1234F',
        phone: '9876543210',
        email: 'billing@sample.example',
        bankName: 'SBI',
        branchName: 'Howrah Main',
        accountNo: '123456789012',
        ifsc: 'SBIN0001234',
        micr: '700002001',
        signatoryTitle: 'PROPRIETOR',
        declaration: 'Declared true.',
        defaultEnclosures: 'Challan',
        invPrefix: 'SI',
        currentFy: '26-27',
      );
      final PartyRecord party = await partyRepo.create(
        companyId: co.id,
        role: PartyRole.both,
        name: 'Buyer Ltd',
        address: 'Kolkata - 700001',
        stateName: 'West Bengal',
        stateCode: '19',
        gstin: '19BHKPS0121C1ZN',
        defaultPos: '19',
      );
      final InvoiceRecord draft = await invoiceRepo.createDraft(
        companyId: co.id,
        explicitInvNo: 'SI/26-27/0001',
        invDate: '26/12/2026',
        placeOfSupply: '19',
        receiverId: party.id,
        consigneeId: party.id,
        grossPaise: 100000,
        fwdMode: 'FLAT',
        taxablePaise: 100000,
        taxType: 'CGST_SGST',
        gstBps: 1800,
        cgstPaise: 9000,
        sgstPaise: 9000,
        netPaise: 118000,
        items: const <InvoiceItemDraftInput>[
          InvoiceItemDraftInput(
            description: 'Steel Rod',
            hsnCode: '7214',
            qtyDecimal: '10',
            unit: 'KGS',
            ratePaise: 10000,
            amountPaise: 100000,
          ),
        ],
      );
      await invoiceRepo.markSigned(
        invoiceId: draft.id,
        signedPdfPath: 'signed.pdf',
        signedPdfSha256: 'a' * 64,
        signerCn: 'CN=Test',
        authMode: 'PASSWORD',
      );

      // Importing NIC response onto SIGNED invoice succeeds via overlay table.
      final InvoiceRecord updated = await invoiceRepo.upsertEinvoiceMeta(
        invoiceId: draft.id,
        irn: parsed.first.irn,
        ackNo: parsed.first.ackNo,
        ackDate: parsed.first.ackDate,
        signedQrCode: parsed.first.signedQrCode,
        ewbNo: parsed.first.ewbNo,
        ewbDt: parsed.first.ewbDt,
        ewbValidTill: parsed.first.ewbValidTill,
      );
      expect(updated.status, InvoiceStatus.signed);
      expect(updated.hasIrn, isTrue);
      expect(updated.irn, parsed.first.irn);
      expect(updated.ewbNo, '331009988776');
      expect(updated.ewbValidTill, '27/12/2026');

      await db.close();
    },
  );
}
