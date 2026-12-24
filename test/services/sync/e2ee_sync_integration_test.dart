import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/security/crypto_service.dart';
import 'package:gst_billing_suite/data/db/app_database.dart';
import 'package:gst_billing_suite/data/models/audit_and_sync_records.dart';
import 'package:gst_billing_suite/data/models/company_record.dart';
import 'package:gst_billing_suite/data/models/invoice_record.dart';
import 'package:gst_billing_suite/data/models/party_record.dart';
import 'package:gst_billing_suite/data/repositories/audit_repo.dart';
import 'package:gst_billing_suite/data/repositories/company_repo.dart';
import 'package:gst_billing_suite/data/repositories/invoice_repo.dart';
import 'package:gst_billing_suite/data/repositories/party_repo.dart';
import 'package:gst_billing_suite/data/repositories/sync_outbox_repo.dart';
import 'package:gst_billing_suite/services/pdf/pdf_signer_service.dart';
import 'package:gst_billing_suite/services/sync/cloud_sync_provider.dart';
import 'package:gst_billing_suite/services/sync/in_memory_cloud_sync_provider.dart';
import 'package:gst_billing_suite/services/sync/s3_sync_provider.dart';
import 'package:gst_billing_suite/services/sync/sync_crypto.dart';
import 'package:gst_billing_suite/services/sync/sync_engine.dart';
import 'package:gst_billing_suite/services/sync/webdav_sync_provider.dart';
import 'package:path/path.dart' as p;

void main() {
  test('SyncCrypto derives HKDF key and keeps payloads opaque', () async {
    final CryptoService crypto = CryptoService(pbkdf2Iterations: 1000);
    final Uint8List dek = crypto.generateMasterDek();
    final Uint8List wrongDek = crypto.generateMasterDek();
    final SyncCrypto syncCrypto = SyncCrypto();

    final Uint8List key = await syncCrypto.deriveSyncKey(dek);
    final Uint8List wrongKey = await syncCrypto.deriveSyncKey(wrongDek);
    expect(key.length, 32);
    expect(
      () => syncCrypto.deriveSyncKey(Uint8List(16)),
      throwsArgumentError,
    );

    final EncryptedSyncEnvelope env = await syncCrypto.encryptDelta(
      envelopeId: 'env-1',
      payload: <String, Object?>{'secret_gstin': '19ABCDE1234F1Z5'},
      syncKey: key,
    );
    expect(
      latin1.decode(env.ciphertext),
      isNot(contains('19ABCDE1234F1Z5')),
    );
    final Map<String, Object?> plain = await syncCrypto.decryptDelta(
      envelope: env,
      syncKey: key,
    );
    expect(plain['secret_gstin'], '19ABCDE1234F1Z5');
    await expectLater(
      syncCrypto.decryptDelta(envelope: env, syncKey: wrongKey),
      throwsA(anything),
    );

    final Uint8List rawPdf = Uint8List.fromList(utf8.encode('%PDF-1.7 SECRET'));
    final Uint8List packed = await syncCrypto.encryptBlob(
      plaintext: rawPdf,
      syncKey: key,
    );
    expect(latin1.decode(packed), isNot(contains('%PDF-')));
    expect(
      await syncCrypto.decryptBlob(packedCiphertext: packed, syncKey: key),
      equals(rawPdf),
    );
    await expectLater(
      syncCrypto.decryptBlob(packedCiphertext: Uint8List(5), syncKey: key),
      throwsFormatException,
    );
  });

  test('2-device offline sync merges LWW, protects SIGNED invoices, and hydrates PDFs', () async {
    final Directory tmp = Directory.systemTemp.createTempSync('e2ee_sync_');
    addTearDown(() => tmp.deleteSync(recursive: true));

    final Uint8List masterDek = CryptoService(
      pbkdf2Iterations: 1000,
    ).generateMasterDek();
    final InMemoryCloudSyncProvider cloud = InMemoryCloudSyncProvider();

    // Device A setup.
    final AppDatabase dbA = AppDatabase.forTesting(NativeDatabase.memory());
    await dbA.ensureInitialized();
    final SyncOutboxRepo outboxA = SyncOutboxRepo(dbA);
    final AuditRepo auditA = AuditRepo(dbA);
    final CompanyRepo companyA = CompanyRepo(dbA, outboxA);
    final PartyRepo partyA = PartyRepo(dbA, outboxA);
    final InvoiceRepo invoiceA = InvoiceRepo(
      db: dbA,
      companyRepo: companyA,
      partyRepo: partyA,
      outboxRepo: outboxA,
      auditRepo: auditA,
    );
    final Directory blobsA = Directory(p.join(tmp.path, 'devA_pdfs'))
      ..createSync(recursive: true);

    // Device B setup.
    final AppDatabase dbB = AppDatabase.forTesting(NativeDatabase.memory());
    await dbB.ensureInitialized();
    final SyncOutboxRepo outboxB = SyncOutboxRepo(dbB);
    final AuditRepo auditB = AuditRepo(dbB);
    final CompanyRepo companyB = CompanyRepo(dbB, outboxB);
    final PartyRepo partyB = PartyRepo(dbB, outboxB);
    final InvoiceRepo invoiceB = InvoiceRepo(
      db: dbB,
      companyRepo: companyB,
      partyRepo: partyB,
      outboxRepo: outboxB,
      auditRepo: auditB,
    );
    final Directory blobsB = Directory(p.join(tmp.path, 'devB_pdfs'))
      ..createSync(recursive: true);

    // Device A creates master data + SIGNED invoice with real PDF bytes.
    final CompanyRecord seller = await companyA.create(
      name: 'Confidential Seller Pvt Ltd',
      address: 'Howrah',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: '19ABCDE1234F1Z5',
      pan: 'ABCDE1234F',
      phone: '9876543210',
      email: 's@example.com',
      bankName: 'SBI',
      branchName: 'Main',
      accountNo: '123',
      ifsc: 'SBIN0001234',
      micr: '700002001',
      signatoryTitle: 'PARTNER',
      declaration: 'Decl',
      defaultEnclosures: 'PO',
      invPrefix: 'CS',
      currentFy: '26-27',
    );
    final PartyRecord party = await partyA.create(
      companyId: seller.id,
      role: PartyRole.both,
      name: 'Party Version 1',
      address: 'Kolkata',
      stateName: 'West Bengal',
      stateCode: '19',
      gstin: '19REC00000001Z1',
      defaultPos: '19',
    );
    final InvoiceRecord draft = await invoiceA.createDraft(
      companyId: seller.id,
      invDate: '24.12.2026',
      placeOfSupply: '19',
      receiverId: party.id,
      consigneeId: party.id,
      grossPaise: 10000,
      fwdMode: 'FLAT',
      taxablePaise: 10000,
      taxType: 'CGST_SGST',
      gstBps: 1800,
      cgstPaise: 900,
      sgstPaise: 900,
      netPaise: 11800,
      items: const <InvoiceItemDraftInput>[],
    );

    final Uint8List pdfBytes = Uint8List.fromList(
      utf8.encode('%PDF-1.7 SIGNED-INVOICE-CONTENT'),
    );
    final String pdfSha = await PdfSignerService.sha256Hex(pdfBytes);
    final File pdfFileA = File(p.join(blobsA.path, 'CS_26-27_0001_signed.pdf'));
    await pdfFileA.writeAsBytes(pdfBytes);

    await invoiceA.markSigned(
      invoiceId: draft.id,
      signedPdfPath: pdfFileA.path,
      signedPdfSha256: pdfSha,
      signerCn: 'EMUDHRA SIGNER',
      authMode: 'PASSWORD',
    );

    final SyncEngine engineA = SyncEngine(
      db: dbA,
      outboxRepo: outboxA,
      auditRepo: auditA,
      provider: cloud,
      blobDir: blobsA,
    );
    final SyncSummary pushA = await engineA.syncNow(masterDek: masterDek);
    expect(pushA.pushedDeltas, greaterThan(0));
    expect(pushA.uploadedBlobs, 1);

    // Assert every remote envelope & blob is opaque ciphertext (zero plaintext!).
    for (final EncryptedSyncEnvelope env in cloud.storedEnvelopes) {
      final String raw = latin1.decode(env.ciphertext);
      expect(raw, isNot(contains('Confidential Seller')));
      expect(raw, isNot(contains('19ABCDE1234F1Z5')));
      expect(raw, isNot(contains('CS/26-27/0001')));
    }
    for (final Uint8List blob in cloud.storedBlobs.values) {
      expect(latin1.decode(blob), isNot(contains('%PDF-')));
      expect(latin1.decode(blob), isNot(contains('SIGNED-INVOICE-CONTENT')));
    }

    // Device B syncs -> receives company, party, SIGNED invoice, and hydrates PDF.
    final SyncEngine engineB = SyncEngine(
      db: dbB,
      outboxRepo: outboxB,
      auditRepo: auditB,
      provider: cloud,
      blobDir: blobsB,
    );
    final SyncSummary pullB = await engineB.syncNow(masterDek: masterDek);
    expect(pullB.pulledDeltas, greaterThan(0));
    expect(pullB.hydratedBlobs, 1);

    final InvoiceRecord? syncedInvB = await invoiceB.getById(draft.id);
    expect(syncedInvB?.status, InvoiceStatus.signed);
    final BlobManifestEntry? manifestB = await invoiceB.getBlobManifest(draft.id);
    expect(manifestB?.syncStatus, 'SYNCED');
    final File hydratedPdfB = File(manifestB!.localPath);
    expect(hydratedPdfB.existsSync(), isTrue);
    expect(await hydratedPdfB.readAsBytes(), equals(pdfBytes));

    // Push a conflicting remote delta trying to overwrite SIGNED invoice +
    // an older master edit for Party -> verify protection & conflict audit logs!
    final SyncCrypto sc = SyncCrypto();
    final Uint8List syncKey = await sc.deriveSyncKey(masterDek);
    await cloud.pushDelta(<EncryptedSyncEnvelope>[
      await sc.encryptDelta(
        envelopeId: 'conflict-inv',
        payload: <String, Object?>{
          'entity_type': 'invoices',
          'entity_id': draft.id,
          'op': 'UPSERT',
          'origin_device_id': 'rogue-device',
          'payload': <String, Object?>{'status': 'DRAFT', 'updated_at_utc': 9999999999999},
        },
        syncKey: syncKey,
      ),
      await sc.encryptDelta(
        envelopeId: 'conflict-party',
        payload: <String, Object?>{
          'entity_type': 'parties',
          'entity_id': party.id,
          'op': 'UPSERT',
          'origin_device_id': 'other-device',
          'payload': <String, Object?>{
            'id': party.id,
            'updated_at_utc': party.updatedAtUtc + 5000,
            'sync_version': 2,
            'origin_device_id': 'other-device',
            'company_id': seller.id,
            'role': 'BOTH',
            'name': 'Party Version 2 Remote',
            'address': 'Kolkata',
            'state_name': 'West Bengal',
            'state_code': '19',
            'gstin': '19REC00000001Z1',
            'default_pos': '19',
          },
        },
        syncKey: syncKey,
      ),
    ]);

    final SyncSummary conflictSync = await engineB.syncNow(masterDek: masterDek);
    expect(conflictSync.conflictsLogged, 2);

    // SIGNED invoice was NOT overwritten!
    expect((await invoiceB.getById(draft.id))?.status, InvoiceStatus.signed);
    // Party resolved via LWW to newer remote edit!
    expect((await partyB.getById(party.id))?.name, 'Party Version 2 Remote');

    final List<AuditLogEntry> logsB = await auditB.listAll();
    expect(
      logsB.any((e) => e.eventType == 'SYNC_CONFLICT_SIGNED_PROTECTED'),
      isTrue,
    );
    expect(logsB.any((e) => e.eventType == 'SYNC_CONFLICT_LWW'), isTrue);

    await dbA.close();
    await dbB.close();
  });

  test('WebDavSyncProvider and S3SyncProvider enforce HTTPS endpoints', () {
    expect(
      () => WebDavSyncProvider(
        baseUrl: Uri.parse('http://insecure.example/dav'),
        username: 'u',
        password: 'p',
      ),
      throwsArgumentError,
    );
    expect(
      () => S3SyncProvider(
        endpoint: Uri.parse('http://insecure.example'),
        bucket: 'b',
        accessToken: 't',
      ),
      throwsArgumentError,
    );
  });
}
