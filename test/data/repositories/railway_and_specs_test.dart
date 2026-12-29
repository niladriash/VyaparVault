import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/utils/validators.dart';
import 'package:gst_billing_suite/data/db/app_database.dart';
import 'package:gst_billing_suite/data/models/company_record.dart';
import 'package:gst_billing_suite/data/models/invoice_record.dart';
import 'package:gst_billing_suite/data/models/party_record.dart';
import 'package:gst_billing_suite/data/models/product_record.dart';
import 'package:gst_billing_suite/data/repositories/audit_repo.dart';
import 'package:gst_billing_suite/data/repositories/company_repo.dart';
import 'package:gst_billing_suite/data/repositories/invoice_repo.dart';
import 'package:gst_billing_suite/data/repositories/party_repo.dart';
import 'package:gst_billing_suite/data/repositories/product_repo.dart';
import 'package:gst_billing_suite/data/repositories/sync_outbox_repo.dart';

String _gstin(String prefix14) =>
    '$prefix14${Validators.computeGstinCheckDigit(prefix14)}';

void main() {
  test('Railway division formats invoice numbers as PREFIX/DIV/FY/SEQ without duplication', () async {
    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.ensureInitialized();
    addTearDown(db.close);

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

    final CompanyRecord seller = await companyRepo.create(
      name: 'Rail Supply Co',
      address: 'Howrah',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _gstin('19ABCDE1234F1Z'),
      pan: 'ABCDE1234F',
      phone: '9876543210',
      email: 'r@example.com',
      bankName: 'SBI',
      branchName: 'Howrah',
      accountNo: '123',
      ifsc: 'SBIN0001234',
      micr: '700002001',
      signatoryTitle: 'PARTNER',
      declaration: 'Decl',
      defaultEnclosures: 'PO',
      invPrefix: 'RS',
      currentFy: '26-27',
    );
    final PartyRecord erParty = await partyRepo.create(
      companyId: seller.id,
      role: PartyRole.both,
      name: 'Eastern Railway Depot',
      address: 'Kolkata',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _gstin('19RECDE1234F1Z'),
      defaultPos: '19',
      railwayDivision: 'er',
    );
    final PartyRecord serParty = await partyRepo.create(
      companyId: seller.id,
      role: PartyRole.both,
      name: 'SER Workshop',
      address: 'Kharagpur',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _gstin('19SERDE1234F1Z'),
      defaultPos: '19',
      railwayDivision: 'SER',
    );
    final PartyRecord commercialParty = await partyRepo.create(
      companyId: seller.id,
      role: PartyRole.both,
      name: 'Private Buyer',
      address: 'Kolkata',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _gstin('19PRVDE1234F1Z'),
      defaultPos: '19',
    );

    expect(erParty.railwayDivision, 'ER');
    expect(commercialParty.railwayDivision, '');

    const List<InvoiceItemDraftInput> items = <InvoiceItemDraftInput>[
      InvoiceItemDraftInput(
        description: 'Bolt',
        hsnCode: '7318',
        qtyDecimal: '1',
        unit: 'NOS',
        ratePaise: 1000,
        amountPaise: 1000,
      ),
    ];

    final InvoiceRecord invEr = await invoiceRepo.createDraft(
      companyId: seller.id,
      invDate: '30/12/2026',
      placeOfSupply: '19',
      receiverId: erParty.id,
      consigneeId: erParty.id,
      grossPaise: 1000,
      fwdMode: 'FLAT',
      taxablePaise: 1000,
      taxType: 'CGST_SGST',
      gstBps: 1800,
      cgstPaise: 90,
      sgstPaise: 90,
      netPaise: 1180,
      items: items,
    );
    final InvoiceRecord invSer = await invoiceRepo.createDraft(
      companyId: seller.id,
      invDate: '30/12/2026',
      placeOfSupply: '19',
      receiverId: serParty.id,
      consigneeId: serParty.id,
      grossPaise: 1000,
      fwdMode: 'FLAT',
      taxablePaise: 1000,
      taxType: 'CGST_SGST',
      gstBps: 1800,
      cgstPaise: 90,
      sgstPaise: 90,
      netPaise: 1180,
      items: items,
    );
    final InvoiceRecord invPlain = await invoiceRepo.createDraft(
      companyId: seller.id,
      invDate: '30/12/2026',
      placeOfSupply: '19',
      receiverId: commercialParty.id,
      consigneeId: commercialParty.id,
      grossPaise: 1000,
      fwdMode: 'FLAT',
      taxablePaise: 1000,
      taxType: 'CGST_SGST',
      gstBps: 1800,
      cgstPaise: 90,
      sgstPaise: 90,
      netPaise: 1180,
      items: items,
    );

    expect(invEr.invNo, 'RS/ER/26-27/0001');
    expect(invSer.invNo, 'RS/SER/26-27/0002');
    expect(invPlain.invNo, 'RS/26-27/0003');

    // No duplicate division segment when company prefix already ends with /ER.
    expect(
      CompanyRepo.formatInvoiceNumber(
        prefix: 'RS/ER',
        railwayDivision: 'ER',
        financialYear: '26-27',
        deviceSeriesTag: '',
        sequence: 7,
      ),
      'RS/ER/26-27/0007',
    );
  });

  test('Product specs persist, search, and render displayName as Name - (Specs)', () async {
    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.ensureInitialized();
    addTearDown(db.close);

    final SyncOutboxRepo outbox = SyncOutboxRepo(db);
    final CompanyRepo companyRepo = CompanyRepo(db, outbox);
    final ProductRepo productRepo = ProductRepo(db, outbox);

    final CompanyRecord seller = await companyRepo.create(
      name: 'Mech Works',
      address: 'Howrah',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: _gstin('19ABCDE1234F1Z'),
      pan: 'ABCDE1234F',
      phone: '9876543210',
      email: 'm@example.com',
      bankName: 'SBI',
      branchName: 'Main',
      accountNo: '123',
      ifsc: 'SBIN0001234',
      micr: '700002001',
      signatoryTitle: 'PARTNER',
      declaration: 'Decl',
      defaultEnclosures: 'PO',
      invPrefix: 'MW',
      currentFy: '26-27',
    );

    final ProductRecord altA = await productRepo.create(
      companyId: seller.id,
      shortName: 'Brake Pin',
      specs: 'DRG-101 Alt A',
      fullDescription: 'Brake Pin per DRG-101 Alt A',
      hsnCode: '8607',
      defaultUnit: 'NOS',
      defaultRatePaise: 5000,
      defaultGstBps: 1800,
    );
    final ProductRecord plain = await productRepo.create(
      companyId: seller.id,
      shortName: 'Washer',
      fullDescription: 'Plain steel washer',
      hsnCode: '7318',
      defaultUnit: 'NOS',
      defaultRatePaise: 100,
      defaultGstBps: 1800,
    );

    expect(altA.displayName, 'Brake Pin - (DRG-101 Alt A)');
    expect(plain.displayName, 'Washer');

    final List<ProductRecord> found = await productRepo.listForCompany(
      companyId: seller.id,
      search: 'Alt A',
    );
    expect(found.map((ProductRecord p) => p.id), <String>[altA.id]);
  });
}
