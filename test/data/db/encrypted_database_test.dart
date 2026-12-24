import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/utils/uuid_v7.dart';
import 'package:gst_billing_suite/data/db/app_database.dart';
import 'package:path/path.dart' as p;

Uint8List _randomKey() {
  final Random rng = Random.secure();
  return Uint8List.fromList(
    List<int>.generate(32, (_) => rng.nextInt(256)),
  );
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('gst_billing_db_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('encrypts DB on disk with AES-256 and rejects wrong key on reopen', () async {
    final File dbFile = File(p.join(tempDir.path, 'encrypted.db'));
    final Uint8List validKey = _randomKey();
    final Uint8List wrongKey = _randomKey();

    final AppDatabase db = AppDatabase.encrypted(
      file: dbFile,
      masterDek: validKey,
    );
    await db.ensureInitialized();
    final String deviceId = await db.getDeviceId();
    expect(UuidV7.isValid(deviceId), isTrue);
    expect(await db.getThemeMode(), 'SYSTEM');

    await db.setThemeMode('DARK');
    expect(await db.getThemeMode(), 'DARK');
    await expectLater(db.setThemeMode('INVALID'), throwsArgumentError);
    await db.close();

    // Verify first 16 bytes do NOT contain plaintext SQLite header.
    final Uint8List rawBytes = dbFile.readAsBytesSync();
    expect(rawBytes.length, greaterThan(16));
    final String header = latin1.decode(rawBytes.sublist(0, 16));
    expect(header, isNot('SQLite format 3\u0000'));

    // Reopen with valid key succeeds and preserves state.
    final AppDatabase reopened = AppDatabase.encrypted(
      file: dbFile,
      masterDek: validKey,
    );
    await reopened.ensureInitialized();
    expect(await reopened.getDeviceId(), deviceId);
    expect(await reopened.getThemeMode(), 'DARK');
    await reopened.close();

    // Reopen with wrong key fails immediately.
    final AppDatabase badOpen = AppDatabase.encrypted(
      file: dbFile,
      masterDek: wrongKey,
    );
    await expectLater(badOpen.ensureInitialized(), throwsA(anything));
    await badOpen.close();
  });

  test('rejects invalid Master DEK lengths', () {
    final File dbFile = File(p.join(tempDir.path, 'bad_key.db'));
    expect(
      () => AppDatabase.encrypted(
        file: dbFile,
        masterDek: Uint8List(16),
      ),
      throwsArgumentError,
    );
  });

  test('executes Drift schema migration from v1 to v2 cleanly', () async {
    final File dbFile = File(p.join(tempDir.path, 'migration.db'));
    final Uint8List key = _randomKey();

    final AppDatabase v1Db = AppDatabase.encrypted(
      file: dbFile,
      masterDek: key,
      schemaVersion: 1,
    );
    await v1Db.ensureInitialized();
    final String originalDeviceId = await v1Db.getDeviceId();
    await v1Db.close();

    bool upgraded = false;
    int observedFrom = 0;
    int observedTo = 0;

    final AppDatabase v2Db = AppDatabase.encrypted(
      file: dbFile,
      masterDek: key,
      schemaVersion: 2,
      onSchemaUpgrade: (AppDatabase db, int from, int to) async {
        upgraded = true;
        observedFrom = from;
        observedTo = to;
        await db.customStatement(
          'ALTER TABLE device_meta ADD COLUMN migration_marker TEXT',
        );
      },
    );
    await v2Db.ensureInitialized();
    expect(upgraded, isTrue);
    expect(observedFrom, 1);
    expect(observedTo, 2);
    expect(await v2Db.getDeviceId(), originalDeviceId);

    final QueryRow meta = await v2Db.customSelect(
      'SELECT schema_version, migration_marker FROM device_meta LIMIT 1',
    ).getSingle();
    expect(meta.read<int>('schema_version'), 2);
    expect(meta.readNullable<String>('migration_marker'), isNull);
    await v2Db.close();
  });
}
