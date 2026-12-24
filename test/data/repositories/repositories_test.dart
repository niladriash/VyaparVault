import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/utils/uuid_v7.dart';
import 'package:gst_billing_suite/data/db/app_database.dart';
import 'package:gst_billing_suite/data/models/audit_and_sync_records.dart';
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

void main() {
  late AppDatabase db;
  late SyncOutboxRepo outboxRepo;
  late AuditRepo auditRepo;
  late CompanyRepo companyRepo;
  late PartyRepo partyRepo;
  late ProductRepo productRepo;
  late InvoiceRepo invoiceRepo;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.ensureInitialized();
    outboxRepo = SyncOutboxRepo(db);
    auditRepo = AuditRepo(db);
    companyRepo = CompanyRepo(db, outboxRepo);
    partyRepo = PartyRepo(db, outboxRepo);
    productRepo = ProductRepo(db, outboxRepo);
    invoiceRepo = InvoiceRepo(
      db: db,
      companyRepo: companyRepo,
      partyRepo: partyRepo,
      outboxRepo: outboxRepo,
      auditRepo: auditRepo,
    );
  });

  tearDown(() async {
    await db.close();
  });

  Future<CompanyRecord> seedCompany({
    String name = 'Test Seller Co',
    String invPrefix = 'TS/ER',
    String deviceTag = 'W1',
  }) => companyRepo.create(
    name: name,
    address: '1 Industrial Road, Howrah',
    stateName: 'West Bengal',
    stateCode: '19',
    gstin: '19ABCDE1234F1Z5',
    pan: 'ABCDE1234F',
    phone: '9876543210',
    email: 'seller@example.com',
    bankName: 'State Bank',
    branchName: 'Howrah',
    accountNo: '000012345678',
    ifsc: 'SBIN0001234',
    micr: '700002001',
    signatoryTitle: 'PARTNER',
    declaration: 'Actual price declared.',
    defaultEnclosures: 'P O & G.C.',
    invPrefix: invPrefix,
    deviceSeriesTag: deviceTag,
    currentFy: '26-27',
  );

  test('Company CRUD, atomic FY numbering, and outbox sync capture', () async {
    final CompanyRecord c1 = await seedCompany();
    expect(UuidV7.isValid(c1.id), isTrue);
    expect(await companyRepo.listActive(), hasLength(1));

    final String n1 = await companyRepo.allocateNextInvoiceNumber(
      companyId: c1.id,
      financialYear: '26-27',
    );
    final String n2 = await companyRepo.allocateNextInvoiceNumber(
      companyId: c1.id,
      financialYear: '26-27',
    );
    final String n3 = await companyRepo.allocateNextInvoiceNumber(
      companyId: c1.id,
      financialYear: '27-28',
    );
    expect(n1, 'TS/ER/26-27/W1-0001');
    expect(n2, 'TS/ER/26-27/W1-0002');
    expect(n3, 'TS/ER/27-28/W1-0001');

    final CompanyRecord fetched = (await companyRepo.getById(c1.id))!;
    final CompanyRecord updated = await companyRepo.update(
      CompanyRecord(
        id: fetched.id,
        updatedAtUtc: fetched.updatedAtUtc,
        syncVersion: fetched.syncVersion,
        originDeviceId: fetched.originDeviceId,
        name: 'Updated Seller Co',
        address: fetched.address,
        stateName: fetched.stateName,
        stateCode: fetched.stateCode,
        gstin: fetched.gstin,
        pan: fetched.pan,
        phone: fetched.phone,
        email: fetched.email,
        bankName: fetched.bankName,
        branchName: fetched.branchName,
        accountNo: fetched.accountNo,
        ifsc: fetched.ifsc,
        micr: fetched.micr,
        signatoryTitle: fetched.signatoryTitle,
        declaration: fetched.declaration,
        defaultEnclosures: fetched.defaultEnclosures,
        invPrefix: fetched.invPrefix,
        deviceSeriesTag: '',
        nextSeq: fetched.nextSeq,
        currentFy: fetched.currentFy,
      ),
    );
    expect(updated.name, 'Updated Seller Co');
    expect(updated.syncVersion, fetched.syncVersion + 1);

    await companyRepo.softDelete(c1.id);
    expect(await companyRepo.listActive(), isEmpty);
    expect(await companyRepo.getById(c1.id, includeDeleted: true), isNotNull);

    final List<SyncOutboxEntry> pending = await outboxRepo.listPending();
    expect(pending.last.op, SyncOp.delete);
    await outboxRepo.markSynced(
      pending.map((SyncOutboxEntry e) => e.id).toList(),
    );
    expect(await outboxRepo.listPending(), isEmpty);
  });

  test('Party and Product CRUD isolate companies and share NULL rows', () async {
    final CompanyRecord c1 = await seedCompany(name: 'Alpha Co');
    final CompanyRecord c2 = await seedCompany(name: 'Beta Co', invPrefix: 'BT');

    final PartyRecord sharedReceiver = await partyRepo.create(
      role: PartyRole.receiver,
      name: 'Shared Railway HQ',
      address: 'Kolkata',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: '19ZZZZZ9999Z1Z1',
      defaultPos: '19',
    );
    final PartyRecord c1Consignee = await partyRepo.create(
      companyId: c1.id,
      role: PartyRole.consignee,
      name: 'Alpha Workshop',
      address: 'Patna',
      stateName: 'Bihar',
      stateCode: '10',
      gstin: '10AAAAA0000A1Z1',
      defaultPos: '10',
      defaultReceiverId: sharedReceiver.id,
    );
    await partyRepo.create(
      companyId: c2.id,
      role: PartyRole.both,
      name: 'Beta Depot',
      address: 'Mumbai',
      stateName: 'Maharashtra',
      stateCode: '27',
      gstin: '27BBBBB0000B1Z1',
      defaultPos: '27',
    );

    final List<PartyRecord> c1Parties = await partyRepo.listForCompany(
      companyId: c1.id,
      role: PartyRole.consignee,
    );
    expect(c1Parties.map((PartyRecord p) => p.name), <String>['Alpha Workshop']);
    expect(c1Parties.first.defaultReceiverId, sharedReceiver.id);

    final List<PartyRecord> search = await partyRepo.listForCompany(
      companyId: c1.id,
      search: 'railway',
    );
    expect(search, hasLength(1));

    await partyRepo.update(
      PartyRecord(
        id: c1Consignee.id,
        updatedAtUtc: c1Consignee.updatedAtUtc,
        syncVersion: c1Consignee.syncVersion,
        originDeviceId: c1Consignee.originDeviceId,
        companyId: c1Consignee.companyId,
        role: c1Consignee.role,
        name: 'Alpha Workshop Updated',
        address: c1Consignee.address,
        stateName: c1Consignee.stateName,
        stateCode: c1Consignee.stateCode,
        gstin: c1Consignee.gstin,
        defaultPos: c1Consignee.defaultPos,
        defaultReceiverId: c1Consignee.defaultReceiverId,
      ),
    );
    expect(
      (await partyRepo.getById(c1Consignee.id))?.name,
      'Alpha Workshop Updated',
    );
    await partyRepo.softDelete(c1Consignee.id);
    expect(await partyRepo.getById(c1Consignee.id), isNull);

    final ProductRecord sharedProd = await productRepo.create(
      shortName: 'Brake Block',
      fullDescription: 'IRS Drawing Spec',
      hsnCode: '8607',
      defaultUnit: 'NOS',
      defaultRatePaise: 9000,
      defaultGstBps: 1800,
      defaultFwdPaise: 450,
    );
    await productRepo.create(
      companyId: c2.id,
      shortName: 'Beta Only Bolt',
      fullDescription: 'M12 Bolt',
      hsnCode: '7318',
      defaultUnit: 'NOS',
      defaultRatePaise: 1500,
      defaultGstBps: 1800,
    );

    final List<ProductRecord> c1Prods = await productRepo.listForCompany(
      companyId: c1.id,
      search: 'brake',
    );
    expect(c1Prods, hasLength(1));
    await productRepo.update(
      ProductRecord(
        id: sharedProd.id,
        updatedAtUtc: sharedProd.updatedAtUtc,
        syncVersion: sharedProd.syncVersion,
        originDeviceId: sharedProd.originDeviceId,
        shortName: 'Brake Block V2',
        fullDescription: sharedProd.fullDescription,
        hsnCode: sharedProd.hsnCode,
        defaultUnit: sharedProd.defaultUnit,
        defaultRatePaise: 9500,
        defaultGstBps: sharedProd.defaultGstBps,
      ),
    );
    expect((await productRepo.getById(sharedProd.id))?.defaultRatePaise, 9500);
    await productRepo.softDelete(sharedProd.id);
    expect(await productRepo.getById(sharedProd.id), isNull);
  });

  test('Invoice snapshots survive master edits and SIGNED rows are immutable', () async {
    final CompanyRecord seller = await seedCompany(name: 'Original Seller');
    final PartyRecord receiver = await partyRepo.create(
      companyId: seller.id,
      role: PartyRole.receiver,
      name: 'Original Receiver',
      address: 'Addr 1',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: '19REC00000001Z1',
      defaultPos: '19',
    );
    final PartyRecord consignee = await partyRepo.create(
      companyId: seller.id,
      role: PartyRole.consignee,
      name: 'Original Consignee',
      address: 'Addr 2',
      stateName: 'Bihar',
      stateCode: '10',
      gstin: '10CON00000001Z1',
      defaultPos: '10',
    );

    final InvoiceRecord draft = await invoiceRepo.createDraft(
      companyId: seller.id,
      invDate: '24.12.2026',
      placeOfSupply: '10',
      receiverId: receiver.id,
      consigneeId: consignee.id,
      grossPaise: 17550000,
      fwdMode: 'PER_UNIT',
      fwdRatePaise: 450,
      fwdTotalPaise: 877500,
      taxablePaise: 18427500,
      taxType: 'IGST',
      gstBps: 1800,
      igstPaise: 3316950,
      netPaise: 21744450,
      items: const <InvoiceItemDraftInput>[
        InvoiceItemDraftInput(
          orderNoDate: 'PO-1',
          description: 'Item A',
          hsnCode: '8607',
          qtyDecimal: '1950',
          unit: 'NOS',
          ratePaise: 9000,
          amountPaise: 17550000,
        ),
      ],
    );

    // Mutate master records after draft creation.
    await companyRepo.update(
      CompanyRecord(
        id: seller.id,
        updatedAtUtc: seller.updatedAtUtc,
        syncVersion: seller.syncVersion,
        originDeviceId: seller.originDeviceId,
        name: 'Renamed Seller',
        address: seller.address,
        stateName: seller.stateName,
        stateCode: seller.stateCode,
        gstin: seller.gstin,
        pan: seller.pan,
        phone: seller.phone,
        email: seller.email,
        bankName: seller.bankName,
        branchName: seller.branchName,
        accountNo: seller.accountNo,
        ifsc: seller.ifsc,
        micr: seller.micr,
        signatoryTitle: seller.signatoryTitle,
        declaration: seller.declaration,
        defaultEnclosures: seller.defaultEnclosures,
        invPrefix: seller.invPrefix,
        nextSeq: 2,
        currentFy: seller.currentFy,
      ),
    );
    await partyRepo.update(
      PartyRecord(
        id: receiver.id,
        updatedAtUtc: receiver.updatedAtUtc,
        syncVersion: receiver.syncVersion,
        originDeviceId: receiver.originDeviceId,
        companyId: receiver.companyId,
        role: receiver.role,
        name: 'Renamed Receiver',
        address: receiver.address,
        stateName: receiver.stateName,
        stateCode: receiver.stateCode,
        gstin: receiver.gstin,
        defaultPos: receiver.defaultPos,
      ),
    );

    final InvoiceRecord reloaded = (await invoiceRepo.getById(draft.id))!;
    final Map<String, Object?> sellerSnap =
        jsonDecode(reloaded.sellerSnapshotJson) as Map<String, Object?>;
    final Map<String, Object?> receiverSnap =
        jsonDecode(reloaded.receiverSnapshotJson) as Map<String, Object?>;
    expect(sellerSnap['name'], 'Original Seller');
    expect(receiverSnap['name'], 'Original Receiver');

    // Update draft while still mutable.
    final InvoiceRecord updatedDraft = await invoiceRepo.updateDraft(
      draft: InvoiceRecord(
        id: reloaded.id,
        updatedAtUtc: reloaded.updatedAtUtc,
        syncVersion: reloaded.syncVersion,
        originDeviceId: reloaded.originDeviceId,
        companyId: reloaded.companyId,
        invNo: reloaded.invNo,
        invDate: reloaded.invDate,
        placeOfSupply: reloaded.placeOfSupply,
        receiverId: reloaded.receiverId,
        receiverSnapshotJson: reloaded.receiverSnapshotJson,
        consigneeId: reloaded.consigneeId,
        consigneeSnapshotJson: reloaded.consigneeSnapshotJson,
        sellerSnapshotJson: reloaded.sellerSnapshotJson,
        grossPaise: reloaded.grossPaise,
        fwdMode: reloaded.fwdMode,
        fwdRatePaise: reloaded.fwdRatePaise,
        fwdTotalPaise: reloaded.fwdTotalPaise,
        taxablePaise: reloaded.taxablePaise,
        taxType: reloaded.taxType,
        gstBps: reloaded.gstBps,
        igstPaise: reloaded.igstPaise,
        netPaise: reloaded.netPaise,
        packingNote: 'Wooden Box',
      ),
      items: const <InvoiceItemDraftInput>[
        InvoiceItemDraftInput(
          orderNoDate: 'PO-1',
          description: 'Item A Updated',
          hsnCode: '8607',
          qtyDecimal: '1950',
          unit: 'NOS',
          ratePaise: 9000,
          amountPaise: 17550000,
        ),
      ],
    );
    expect(updatedDraft.packingNote, 'Wooden Box');
    expect(await invoiceRepo.listByCompany(seller.id), hasLength(1));

    // Sign invoice atomically.
    final InvoiceRecord signed = await invoiceRepo.markSigned(
      invoiceId: draft.id,
      signedPdfPath: 'signed/TS_ER_26-27_W1-0001.pdf',
      signedPdfSha256: 'a' * 64,
      signerCn: 'TEST SIGNER',
      authMode: 'PASSWORD',
    );
    expect(signed.status, InvoiceStatus.signed);
    final BlobManifestEntry? blob = await invoiceRepo.getBlobManifest(draft.id);
    expect(blob?.fileSha256, 'a' * 64);
    expect(blob?.syncStatus, 'LOCAL_ONLY');

    // Repo guards reject mutations on SIGNED invoice.
    await expectLater(
      invoiceRepo.updateDraft(draft: signed, items: const []),
      throwsStateError,
    );
    await expectLater(
      invoiceRepo.softDeleteDraft(signed.id),
      throwsStateError,
    );
    await expectLater(
      invoiceRepo.markSigned(
        invoiceId: signed.id,
        signedPdfPath: 'x.pdf',
        signedPdfSha256: 'b' * 64,
        signerCn: 'OTHER',
        authMode: 'PASSWORD',
      ),
      throwsStateError,
    );

    // SQLite triggers abort direct UPDATE/DELETE on SIGNED invoice and items.
    await expectLater(
      db.customUpdate(
        'UPDATE invoices SET packing_note = ? WHERE id = ?',
        variables: <Variable<Object>>[
          Variable.withString('Tampered'),
          Variable.withString(signed.id),
        ],
      ),
      throwsA(
        predicate<Object>(
          (Object e) => e.toString().contains('Signed invoice immutable'),
        ),
      ),
    );
    await expectLater(
      db.customUpdate(
        'DELETE FROM invoices WHERE id = ?',
        variables: <Variable<Object>>[Variable.withString(signed.id)],
      ),
      throwsA(
        predicate<Object>(
          (Object e) => e.toString().contains('Signed invoice immutable'),
        ),
      ),
    );
    await expectLater(
      db.customUpdate(
        'UPDATE invoice_items SET description = ? WHERE invoice_id = ?',
        variables: <Variable<Object>>[
          Variable.withString('Tampered'),
          Variable.withString(signed.id),
        ],
      ),
      throwsA(
        predicate<Object>(
          (Object e) => e.toString().contains('Signed invoice items immutable'),
        ),
      ),
    );
    await expectLater(
      db.customUpdate(
        'DELETE FROM invoice_items WHERE invoice_id = ?',
        variables: <Variable<Object>>[Variable.withString(signed.id)],
      ),
      throwsA(
        predicate<Object>(
          (Object e) => e.toString().contains('Signed invoice items immutable'),
        ),
      ),
    );
    await expectLater(
      db.customInsert(
        'INSERT INTO invoice_items ('
        'id, updated_at_utc, sync_version, origin_device_id, invoice_id, '
        'sl_no, description, hsn_code, qty_decimal, unit, rate_paise, amount_paise'
        ') VALUES (?, 1, 1, ?, ?, 2, ?, ?, ?, ?, 1, 1)',
        variables: <Variable<Object>>[
          Variable.withString(UuidV7.generate()),
          Variable.withString('dev'),
          Variable.withString(signed.id),
          Variable.withString('Injected'),
          Variable.withString('8607'),
          Variable.withString('1'),
          Variable.withString('NOS'),
        ],
      ),
      throwsA(
        predicate<Object>(
          (Object e) => e.toString().contains('Signed invoice items immutable'),
        ),
      ),
    );

    // Draft soft-delete still works.
    final InvoiceRecord draft2 = await invoiceRepo.createDraft(
      companyId: seller.id,
      invDate: '24.12.2026',
      placeOfSupply: '10',
      receiverId: receiver.id,
      consigneeId: consignee.id,
      grossPaise: 100,
      fwdMode: 'FLAT',
      taxablePaise: 100,
      taxType: 'IGST',
      gstBps: 1800,
      igstPaise: 18,
      netPaise: 118,
      items: const <InvoiceItemDraftInput>[],
    );
    await invoiceRepo.softDeleteDraft(draft2.id);
    expect(await invoiceRepo.getById(draft2.id), isNull);
  });

  test('AuditRepo hash chain is append-only and detects tampering', () async {
    await auditRepo.append(
      eventType: 'LOGIN_SUCCESS',
      authMode: 'PASSWORD',
      entityType: 'auth_config',
      entityId: '1',
    );
    await auditRepo.append(
      eventType: 'EXPORT_BACKUP',
      authMode: 'PASSWORD',
      entityType: 'backup',
      entityId: 'bk-1',
      meta: <String, Object?>{'size': 1234},
    );

    final AuditChainVerification valid = await auditRepo.verifyChain();
    expect(valid.isValid, isTrue);
    expect(valid.checkedCount, 2);

    // Triggers reject direct modification/deletion on audit_logs.
    await expectLater(
      db.customUpdate(
        'UPDATE audit_logs SET event_type = ? WHERE id = 1',
        variables: <Variable<Object>>[Variable.withString('TAMPERED')],
      ),
      throwsA(
        predicate<Object>(
          (Object e) => e.toString().contains('Audit log append-only'),
        ),
      ),
    );
    await expectLater(
      db.customUpdate('DELETE FROM audit_logs WHERE id = 1'),
      throwsA(
        predicate<Object>(
          (Object e) => e.toString().contains('Audit log append-only'),
        ),
      ),
    );

    // Simulate offline tampering after bypassing trigger.
    await db.customStatement('DROP TRIGGER trg_audit_logs_immutable_update');
    await db.customUpdate(
      'UPDATE audit_logs SET meta_json = ? WHERE id = 2',
      variables: <Variable<Object>>[Variable.withString('{"size":9999}')],
    );
    final AuditChainVerification tampered = await auditRepo.verifyChain();
    expect(tampered.isValid, isFalse);
    expect(tampered.brokenAtId, 2);
  });
}
