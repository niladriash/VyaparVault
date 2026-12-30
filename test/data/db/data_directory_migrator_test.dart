import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/data/db/data_directory_migrator.dart';
import 'package:path/path.dart' as p;

void main() {
  test('migrates legacy DB, WAL, and signed_pdfs without deleting source', () async {
    final Directory root = await Directory.systemTemp.createTemp('vv_mig_');
    addTearDown(() async {
      if (root.existsSync()) {
        await root.delete(recursive: true);
      }
    });

    final Directory legacy = Directory(p.join(root.path, 'legacy'));
    final Directory canonical = Directory(p.join(root.path, 'canonical'));
    await Directory(p.join(legacy.path, 'signed_pdfs')).create(recursive: true);
    await File(p.join(legacy.path, 'gst_billing.db')).writeAsString('DB_DATA');
    await File(p.join(legacy.path, 'gst_billing.db-wal')).writeAsString('WAL');
    await File(p.join(legacy.path, 'signed_pdfs', 'inv1.pdf')).writeAsString('PDF');

    final Directory? migratedFrom =
        await DataDirectoryMigrator.migrateLegacyIfNeeded(
          canonicalDir: canonical,
          legacyCandidates: <Directory>[legacy],
        );

    expect(migratedFrom?.path, legacy.path);
    expect(
      await File(p.join(canonical.path, 'gst_billing.db')).readAsString(),
      'DB_DATA',
    );
    expect(
      await File(p.join(canonical.path, 'gst_billing.db-wal')).readAsString(),
      'WAL',
    );
    expect(
      await File(
        p.join(canonical.path, 'signed_pdfs', 'inv1.pdf'),
      ).readAsString(),
      'PDF',
    );
    // Source preserved for safe rollback.
    expect(File(p.join(legacy.path, 'gst_billing.db')).existsSync(), isTrue);

    // Calling again does not overwrite canonical data.
    await File(p.join(canonical.path, 'gst_billing.db')).writeAsString('NEW');
    final Directory? second = await DataDirectoryMigrator.migrateLegacyIfNeeded(
      canonicalDir: canonical,
      legacyCandidates: <Directory>[legacy],
    );
    expect(second, isNull);
    expect(
      await File(p.join(canonical.path, 'gst_billing.db')).readAsString(),
      'NEW',
    );
  });

  test('creates one pre-upgrade snapshot per app version and prunes old ones', () async {
    final Directory root = await Directory.systemTemp.createTemp('vv_bak_');
    addTearDown(() async {
      if (root.existsSync()) {
        await root.delete(recursive: true);
      }
    });

    final File dbFile = File(p.join(root.path, 'gst_billing.db'));
    await dbFile.writeAsString('ENCRYPTED_DB_BYTES');

    final File? v1 = await DataDirectoryMigrator.backupBeforeUpgradeIfNeeded(
      dbFile: dbFile,
      appVersion: '1.3.0',
      maxSnapshots: 2,
    );
    expect(v1, isNotNull);
    expect(await v1!.readAsString(), 'ENCRYPTED_DB_BYTES');

    // Duplicate call for same version skips creating another copy.
    final File? v1Dup = await DataDirectoryMigrator.backupBeforeUpgradeIfNeeded(
      dbFile: dbFile,
      appVersion: '1.3.0',
      maxSnapshots: 2,
    );
    expect(v1Dup, isNull);

    await Future<void>.delayed(const Duration(milliseconds: 20));
    await DataDirectoryMigrator.backupBeforeUpgradeIfNeeded(
      dbFile: dbFile,
      appVersion: '1.3.1',
      maxSnapshots: 2,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await DataDirectoryMigrator.backupBeforeUpgradeIfNeeded(
      dbFile: dbFile,
      appVersion: '1.3.2',
      maxSnapshots: 2,
    );

    final Directory backupDir = Directory(
      p.join(root.path, 'pre_upgrade_backups'),
    );
    final List<File> kept = backupDir.listSync().whereType<File>().toList();
    expect(kept, hasLength(2));
  });
}
