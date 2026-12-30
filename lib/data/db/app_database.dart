import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../../core/utils/uuid_v7.dart';
import 'tables.dart';
import 'triggers.dart';

/// Signature for optional custom schema upgrade hooks used in migrations/tests.
typedef SchemaUpgradeHook = Future<void> Function(
  AppDatabase db,
  int from,
  int to,
);

/// Encrypted, sync-ready SQLite database managed via Drift.
///
/// Uses SQLite3MultipleCiphers configured for AES-256 (`sqlcipher` v4 scheme:
/// AES-256-CBC + HMAC-SHA512) keyed by a raw 256-bit Master DEK.
class AppDatabase extends GeneratedDatabase {
  /// Creates an [AppDatabase] backed by [executor].
  ///
  /// Use [AppDatabase.encrypted] for production on-disk databases and
  /// [AppDatabase.forTesting] in unit tests.
  AppDatabase(
    super.executor, {
    this._schemaVersion = currentSchemaVersion,
    this._onSchemaUpgrade,
  });

  /// Opens (or creates) an AES-256 encrypted SQLite database at [file].
  ///
  /// [masterDek] must be exactly 32 bytes (256 bits). Throws [ArgumentError]
  /// on invalid key length and fails immediately during initialization if an
  /// existing database cannot be decrypted with [masterDek].
  factory AppDatabase.encrypted({
    required File file,
    required Uint8List masterDek,
    int schemaVersion = currentSchemaVersion,
    SchemaUpgradeHook? onSchemaUpgrade,
    bool logStatements = false,
  }) {
    if (masterDek.length != 32) {
      throw ArgumentError.value(
        masterDek.length,
        'masterDek',
        'Master DEK must be exactly 32 bytes (256 bits).',
      );
    }

    final String keyHex = _bytesToHex(masterDek);
    final NativeDatabase executor = NativeDatabase(
      file,
      logStatements: logStatements,
      setup: (sqlite.Database rawDb) {
        // Select authenticated AES-256-CBC + HMAC-SHA512 scheme before key.
        rawDb
          ..execute("PRAGMA cipher = 'sqlcipher';")
          ..execute('PRAGMA cipher_compatibility = 4;')
          ..execute("PRAGMA key = \"x'$keyHex'\";")
          ..execute('PRAGMA foreign_keys = ON;')
          ..execute('PRAGMA journal_mode = WAL;')
          // Verify decryption immediately so wrong keys fail at open time.
          ..select('SELECT count(*) FROM sqlite_master;');
      },
    );

    return AppDatabase(
      executor,
      schemaVersion: schemaVersion,
      onSchemaUpgrade: onSchemaUpgrade,
    );
  }

  /// Creates an isolated database wrapper over [executor] for unit tests.
  factory AppDatabase.forTesting(
    QueryExecutor executor, {
    int schemaVersion = currentSchemaVersion,
    SchemaUpgradeHook? onSchemaUpgrade,
  }) => AppDatabase(
    executor,
    schemaVersion: schemaVersion,
    onSchemaUpgrade: onSchemaUpgrade,
  );

  /// Current production database schema version.
  static const int currentSchemaVersion = 2;

  static final RegExp _hex64Pattern = RegExp(r'^[0-9a-f]{64}$');

  final int _schemaVersion;
  final SchemaUpgradeHook? _onSchemaUpgrade;

  String? _cachedDeviceId;

  @override
  int get schemaVersion => _schemaVersion;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      const <TableInfo<Table, Object?>>[];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await _applySchema();
      await _ensureDeviceMetaRow();
    },
    onUpgrade: (Migrator m, int from, int to) async {
      await _applySchema();
      if (_onSchemaUpgrade != null) {
        await _onSchemaUpgrade(this, from, to);
      }
      await customUpdate(
        'UPDATE device_meta SET schema_version = ?',
        variables: <Variable<Object>>[Variable.withInt(to)],
      );
    },
    beforeOpen: (OpeningDetails details) async {
      await customStatement('PRAGMA foreign_keys = ON;');
      await _ensureColumnExists(
        table: DbTables.parties,
        column: 'railway_division',
        definition: "TEXT NOT NULL DEFAULT ''",
      );
      await _ensureColumnExists(
        table: DbTables.products,
        column: 'specs',
        definition: "TEXT NOT NULL DEFAULT ''",
      );
      for (final String col in const <String>[
        'payment_terms',
        'reference_no_date',
        'dispatched_through',
        'destination',
        'delivery_terms',
        'irn',
        'ack_no',
        'ack_date',
        'signed_qr_code',
      ]) {
        await _ensureColumnExists(
          table: DbTables.invoices,
          column: col,
          definition: "TEXT NOT NULL DEFAULT ''",
        );
      }
      await _ensureColumnExists(
        table: DbTables.invoiceItems,
        column: 'gst_bps',
        definition: 'INTEGER',
      );
      await customStatement('''
CREATE TABLE IF NOT EXISTS invoice_einvoice_meta (
  invoice_id TEXT PRIMARY KEY NOT NULL REFERENCES invoices(id) ON DELETE CASCADE,
  irn TEXT NOT NULL DEFAULT '',
  ack_no TEXT NOT NULL DEFAULT '',
  ack_date TEXT NOT NULL DEFAULT '',
  signed_qr_code TEXT NOT NULL DEFAULT '',
  ewb_no TEXT NOT NULL DEFAULT '',
  ewb_dt TEXT NOT NULL DEFAULT '',
  ewb_valid_till TEXT NOT NULL DEFAULT '',
  updated_at_utc INTEGER NOT NULL
)''');
      await _ensureDeviceMetaRow();
    },
  );

  /// Forces immediate database open, encryption check, and migration run.
  Future<void> ensureInitialized() async {
    await customSelect('SELECT 1 AS ok').getSingle();
  }

  /// Returns the persistent local `device_id` stored in `device_meta`.
  Future<String> getDeviceId() async {
    final String? cached = _cachedDeviceId;
    if (cached != null) {
      return cached;
    }
    final QueryRow row = await customSelect(
      'SELECT device_id FROM device_meta LIMIT 1',
    ).getSingle();
    final String id = row.read<String>('device_id');
    _cachedDeviceId = id;
    return id;
  }

  /// Reads the persisted UI `theme_mode` (`SYSTEM`, `LIGHT`, `DARK`).
  Future<String> getThemeMode() async {
    final QueryRow row = await customSelect(
      'SELECT theme_mode FROM device_meta LIMIT 1',
    ).getSingle();
    return row.read<String>('theme_mode');
  }

  /// Updates the persisted UI `theme_mode` (`SYSTEM`, `LIGHT`, `DARK`).
  Future<void> setThemeMode(String mode) async {
    if (mode != 'SYSTEM' && mode != 'LIGHT' && mode != 'DARK') {
      throw ArgumentError.value(mode, 'mode', 'Unsupported theme mode.');
    }
    await customUpdate(
      'UPDATE device_meta SET theme_mode = ?',
      variables: <Variable<Object>>[Variable.withString(mode)],
    );
  }

  /// Returns the current epoch timestamp in milliseconds (UTC).
  int nowUtcMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

  Future<void> _applySchema() async {
    for (final String stmt in DbTables.createStatements) {
      await customStatement(stmt);
    }
    for (final String trigger in DbTriggers.createStatements) {
      await customStatement(trigger);
    }
  }

  Future<void> _ensureColumnExists({
    required String table,
    required String column,
    required String definition,
  }) async {
    // Allowlist table/column identifiers so PRAGMA/ALTER stay safe.
    final bool allowed =
        (table == DbTables.parties && column == 'railway_division') ||
        (table == DbTables.products && column == 'specs') ||
        (table == DbTables.invoices &&
            const <String>{
              'payment_terms',
              'reference_no_date',
              'dispatched_through',
              'destination',
              'delivery_terms',
              'irn',
              'ack_no',
              'ack_date',
              'signed_qr_code',
            }.contains(column)) ||
        (table == DbTables.invoiceItems && column == 'gst_bps');
    if (!allowed) {
      throw ArgumentError('Unsupported migration column: $table.$column');
    }
    final List<QueryRow> cols = await customSelect(
      'PRAGMA table_info($table)',
    ).get();
    final bool exists = cols.any(
      (QueryRow r) => r.read<String>('name') == column,
    );
    if (!exists) {
      await customStatement('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  Future<void> _ensureDeviceMetaRow() async {
    final List<QueryRow> rows = await customSelect(
      'SELECT device_id FROM device_meta LIMIT 1',
    ).get();
    if (rows.isNotEmpty) {
      _cachedDeviceId = rows.first.read<String>('device_id');
      return;
    }
    final String deviceId = UuidV7.generate();
    await customInsert(
      'INSERT INTO device_meta (device_id, schema_version, last_sync_cursor, theme_mode) VALUES (?, ?, 0, ?)',
      variables: <Variable<Object>>[
        Variable.withString(deviceId),
        Variable.withInt(_schemaVersion),
        Variable.withString('SYSTEM'),
      ],
    );
    _cachedDeviceId = deviceId;
  }

  static String _bytesToHex(Uint8List bytes) {
    final StringBuffer out = StringBuffer();
    for (final int b in bytes) {
      out.write(b.toRadixString(16).padLeft(2, '0'));
    }
    final String hex = out.toString();
    if (!_hex64Pattern.hasMatch(hex)) {
      throw StateError('Invalid hex key derivation output.');
    }
    return hex;
  }
}
