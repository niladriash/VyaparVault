import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/security/crypto_service.dart';
import 'package:gst_billing_suite/data/models/invoice_record.dart';
import 'package:gst_billing_suite/services/export/backup_service.dart';
import 'package:gst_billing_suite/services/export/gstr_export_service.dart';
import 'package:path/path.dart' as p;

void main() {
  group('BackupService (.gstbak)', () {
    test('round-trips encrypted backup and rejects wrong passphrase or tamper', () async {
      final Directory tmp = Directory.systemTemp.createTempSync('bak_test_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final BackupService service = BackupService(
        crypto: CryptoService(pbkdf2Iterations: 1000),
      );
      final File source = File(p.join(tmp.path, 'live.db'));
      final Uint8List originalBytes = Uint8List.fromList(
        List<int>.generate(256, (int i) => (i * 7) & 0xFF),
      );
      await source.writeAsBytes(originalBytes);

      final File backupFile = File(p.join(tmp.path, 'out.gstbak'));
      final File restored = File(p.join(tmp.path, 'restored.db'));

      await expectLater(
        service.exportBackup(
          sourceFile: source,
          destinationFile: backupFile,
          passphrase: 'short',
        ),
        throwsArgumentError,
      );

      await service.exportBackup(
        sourceFile: source,
        destinationFile: backupFile,
        passphrase: 'StrongBackupPass#2026',
      );
      final Uint8List bakBytes = await backupFile.readAsBytes();
      expect(bakBytes, isNot(equals(originalBytes)));

      // Restore with valid passphrase succeeds identically.
      await service.restoreBackup(
        backupFile: backupFile,
        destinationFile: restored,
        passphrase: 'StrongBackupPass#2026',
      );
      expect(await restored.readAsBytes(), equals(originalBytes));

      // Wrong passphrase fails pre-restore check without overwriting target.
      await expectLater(
        service.decryptAndVerify(
          backupBytes: bakBytes,
          passphrase: 'WrongBackupPass#2026',
        ),
        throwsA(isA<BackupIntegrityException>()),
      );

      // Tampered JSON container fails cleanly.
      final Map<String, Object?> env =
          jsonDecode(utf8.decode(bakBytes)) as Map<String, Object?>;
      env['sha256'] = '0' * 64;
      await expectLater(
        service.decryptAndVerify(
          backupBytes: Uint8List.fromList(utf8.encode(jsonEncode(env))),
          passphrase: 'StrongBackupPass#2026',
        ),
        throwsA(isA<BackupIntegrityException>()),
      );

      await expectLater(
        service.decryptAndVerify(
          backupBytes: Uint8List.fromList(utf8.encode('not-json')),
          passphrase: 'StrongBackupPass#2026',
        ),
        throwsA(isA<BackupIntegrityException>()),
      );
    });
  });

  group('GstrExportService', () {
    test('exports monthly B2B and HSN Summary sheets accurately', () {
      final InvoiceRecord inv = InvoiceRecord(
        id: 'inv-1',
        updatedAtUtc: 1,
        syncVersion: 1,
        originDeviceId: 'dev-1',
        companyId: 'co-1',
        invNo: 'SI/ER/26-27/0036',
        invDate: '24.12.2026',
        placeOfSupply: '10',
        receiverId: 'r-1',
        receiverSnapshotJson: jsonEncode(<String, Object?>{
          'gstin': '19REC00000001Z1',
          'name': 'Railway HQ',
        }),
        consigneeId: 'c-1',
        consigneeSnapshotJson: '{}',
        sellerSnapshotJson: '{}',
        grossPaise: 17550000,
        fwdMode: 'PER_UNIT',
        fwdRatePaise: 450,
        fwdTotalPaise: 877500,
        taxablePaise: 18427500,
        taxType: 'IGST',
        gstBps: 1800,
        igstPaise: 3316950,
        netPaise: 21744450,
      );
      final List<InvoiceItemRecord> items = <InvoiceItemRecord>[
        const InvoiceItemRecord(
          id: 'item-1',
          updatedAtUtc: 1,
          syncVersion: 1,
          originDeviceId: 'dev-1',
          invoiceId: 'inv-1',
          slNo: 1,
          description: 'Brake Block\nIRS Drawing',
          hsnCode: '8607',
          qtyDecimal: '1950',
          unit: 'NOS',
          ratePaise: 9000,
          amountPaise: 17550000,
        ),
      ];

      final Uint8List xlsx = GstrExportService.buildMonthlyWorkbook(
        <GstrInvoiceBundle>[GstrInvoiceBundle(invoice: inv, items: items)],
      );
      expect(xlsx, isNotEmpty);

      final Excel parsed = Excel.decodeBytes(xlsx);
      expect(parsed.tables.keys, containsAll(<String>['B2B', 'HSN']));

      final Sheet b2b = parsed.tables['B2B']!;
      expect(b2b.rows.length, 2); // header + 1 invoice
      expect(b2b.rows[1][0]?.value?.toString(), '19REC00000001Z1');
      expect(b2b.rows[1][2]?.value?.toString(), 'SI/ER/26-27/0036');
      expect(b2b.rows[1][4]?.value?.toString(), '217444.5');
      expect(b2b.rows[1][9]?.value?.toString(), '33169.5');

      final Sheet hsn = parsed.tables['HSN']!;
      expect(hsn.rows.length, 2); // header + 1 HSN row
      expect(hsn.rows[1][0]?.value?.toString(), '8607');
      expect(hsn.rows[1][3]?.value?.toString(), '1950');
      expect(hsn.rows[1][5]?.value?.toString(), '184275');
    });
  });
}
