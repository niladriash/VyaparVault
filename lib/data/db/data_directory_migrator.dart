import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/constants/app_brand.dart';

/// Protects user data across application upgrades and version changes.
///
/// 1. Migrates existing `gst_billing.db` (+ WAL/SHM) and `signed_pdfs/` from
///    known legacy Windows `path_provider` directories into [canonicalDir]
///    (copy-only — never deletes source files so rollback stays safe).
/// 2. Creates a rolling pre-upgrade database snapshot inside
///    `pre_upgrade_backups/` whenever the app version changes.
abstract final class DataDirectoryMigrator {
  /// Database filename stored inside the application support directory.
  static const String dbFileName = 'gst_billing.db';

  /// Copies data from the first legacy directory containing [dbFileName] if
  /// [canonicalDir] does not already contain one.
  ///
  /// Returns the migrated source directory if a copy occurred, else `null`.
  static Future<Directory?> migrateLegacyIfNeeded({
    required Directory canonicalDir,
    List<Directory>? legacyCandidates,
  }) async {
    final File targetDb = File(p.join(canonicalDir.path, dbFileName));
    if (targetDb.existsSync()) {
      return null;
    }

    final List<Directory> candidates =
        legacyCandidates ?? _defaultWindowsLegacyCandidates(canonicalDir);

    for (final Directory legacy in candidates) {
      if (legacy.path.toLowerCase() == canonicalDir.path.toLowerCase()) {
        continue;
      }
      final File legacyDb = File(p.join(legacy.path, dbFileName));
      if (!legacyDb.existsSync()) {
        continue;
      }

      await canonicalDir.create(recursive: true);
      // Copy database and any SQLite WAL/SHM sidecar files verbatim.
      for (final String name in <String>[
        dbFileName,
        '$dbFileName-wal',
        '$dbFileName-shm',
      ]) {
        final File src = File(p.join(legacy.path, name));
        if (src.existsSync()) {
          await src.copy(p.join(canonicalDir.path, name));
        }
      }

      // Copy signed PDF vault if present.
      final Directory legacySigned = Directory(
        p.join(legacy.path, 'signed_pdfs'),
      );
      if (legacySigned.existsSync()) {
        final Directory targetSigned = Directory(
          p.join(canonicalDir.path, 'signed_pdfs'),
        );
        await _copyDirectoryRecursive(legacySigned, targetSigned);
      }

      return legacy;
    }
    return null;
  }

  /// Creates a local rolling pre-upgrade copy of [dbFile] before opening if
  /// no snapshot already exists for [appVersion].
  ///
  /// Keeps at most [maxSnapshots] recent backups to avoid unbounded disk use.
  static Future<File?> backupBeforeUpgradeIfNeeded({
    required File dbFile,
    String? appVersion,
    int maxSnapshots = 3,
  }) async {
    if (!dbFile.existsSync()) {
      return null;
    }
    final String version = (appVersion ?? AppBrand.version).replaceAll(
      RegExp(r'[^0-9A-Za-z._-]'),
      '_',
    );
    final Directory backupDir = Directory(
      p.join(dbFile.parent.path, 'pre_upgrade_backups'),
    );
    await backupDir.create(recursive: true);

    final String markerPrefix = 'gst_billing_v${version}_';
    final List<File> existing = backupDir
        .listSync()
        .whereType<File>()
        .where((File f) => p.extension(f.path).toLowerCase() == '.db')
        .toList();
    final bool alreadyBackedUp = existing.any(
      (File f) => p.basename(f.path).startsWith(markerPrefix),
    );
    if (alreadyBackedUp) {
      return null;
    }

    final int ts = DateTime.now().toUtc().millisecondsSinceEpoch;
    final File snapshot = File(p.join(backupDir.path, '$markerPrefix$ts.db'));
    await dbFile.copy(snapshot.path);

    // Prune oldest snapshots beyond maxSnapshots.
    existing.add(snapshot);
    existing.sort(
      (File a, File b) => b.statSync().modified.compareTo(a.statSync().modified),
    );
    for (int i = maxSnapshots; i < existing.length; i++) {
      try {
        await existing[i].delete();
      } catch (_) {
        // Non-fatal cleanup error.
      }
    }
    return snapshot;
  }

  static List<Directory> _defaultWindowsLegacyCandidates(
    Directory canonicalDir,
  ) {
    if (!Platform.isWindows) {
      return const <Directory>[];
    }
    final String? appData = Platform.environment['APPDATA'];
    if (appData == null || appData.isEmpty) {
      return const <Directory>[];
    }
    return <Directory>[
      // v1.3.1 where Runner.rc CompanyName briefly changed from VyaparVault
      Directory(p.join(appData, 'Niladri Ash (@niladriash)', 'VyaparVault')),
      Directory(p.join(appData, 'Niladri Ash (_niladriash_)', 'VyaparVault')),
      Directory(p.join(appData, 'Niladri Ash (niladriash)', 'VyaparVault')),
      // Early pre-rebrand dev builds
      Directory(p.join(appData, 'com.example', 'gst_billing_suite')),
      Directory(p.join(appData, 'VyaparVault', 'gst_billing_suite')),
    ];
  }

  static Future<void> _copyDirectoryRecursive(
    Directory source,
    Directory destination,
  ) async {
    await destination.create(recursive: true);
    await for (final FileSystemEntity entity in source.list(recursive: false)) {
      final String targetPath = p.join(
        destination.path,
        p.basename(entity.path),
      );
      if (entity is File) {
        final File target = File(targetPath);
        if (!target.existsSync()) {
          await entity.copy(targetPath);
        }
      } else if (entity is Directory) {
        await _copyDirectoryRecursive(entity, Directory(targetPath));
      }
    }
  }
}
