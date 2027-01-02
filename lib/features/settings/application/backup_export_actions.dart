import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../data/db/data_directory_migrator.dart';
import '../../../data/models/company_record.dart';
import '../../../data/models/invoice_record.dart';
import '../../../data/repositories/invoice_repo.dart';
import '../../../services/export/backup_service.dart';
import '../../../services/export/einvoice_json_export_service.dart';
import '../../../services/export/eway_bill_json_export_service.dart';
import '../../../services/export/gstr_export_service.dart';
import '../../../services/export/nic_export_validator.dart';
import '../../invoices/presentation/nic_validation_dialog.dart';
import '../../workspace/application/workspace_providers.dart';

/// Status feedback returned by backup, restore, GSTR-1, and NIC export actions.
final class BackupActionStatus {
  /// Creates a [BackupActionStatus].
  const BackupActionStatus(this.message, {this.isError = false});

  /// User-facing status text.
  final String message;

  /// Whether [message] represents an error state.
  final bool isError;
}

/// Orchestrates encrypted `.gstbak` backup/restore, GSTR-1 XLSX, and bulk NIC
/// JSON export workflows for [BackupExportScreen].
abstract final class BackupExportActions {
  /// Exports the encrypted SQLite database as a `.gstbak` file.
  static Future<BackupActionStatus?> exportEncryptedBackup(
    String passphrase,
  ) async {
    if (passphrase.length < BackupService.minPassphraseLength) {
      return const BackupActionStatus(
        'Enter a passphrase of at least ${BackupService.minPassphraseLength} characters.',
        isError: true,
      );
    }
    try {
      final Directory support = await getApplicationSupportDirectory();
      final File dbFile = File(
        p.join(support.path, DataDirectoryMigrator.dbFileName),
      );
      if (!dbFile.existsSync()) {
        return const BackupActionStatus(
          'Database file not found yet.',
          isError: true,
        );
      }
      final encrypted = await BackupService().encryptBytes(
        sourceBytes: await dbFile.readAsBytes(),
        passphrase: passphrase,
      );
      final Uri? saved = await FilePicker.saveFile(
        fileName: 'gst_billing_backup.gstbak',
        bytes: encrypted,
        mimeType: 'application/octet-stream',
        dialogTitle: 'Export Encrypted Backup (.gstbak)',
      );
      return saved == null
          ? null
          : const BackupActionStatus('Encrypted backup exported successfully.');
    } catch (e) {
      return BackupActionStatus('Backup export failed: $e', isError: true);
    }
  }

  /// Verifies a selected `.gstbak` file and swaps it in atomically.
  ///
  /// Returns `true` via the second record element when the caller should lock
  /// the workspace to reload the restored database.
  static Future<(BackupActionStatus?, bool shouldLock)> restoreEncryptedBackup({
    required BuildContext context,
    required WidgetRef ref,
    required String passphrase,
  }) async {
    if (passphrase.length < BackupService.minPassphraseLength) {
      return (
        const BackupActionStatus(
          'Enter the backup passphrase (min ${BackupService.minPassphraseLength} characters).',
          isError: true,
        ),
        false,
      );
    }
    final PlatformFile? picked = await FilePicker.pickFile(
      dialogTitle: 'Select Encrypted Backup (.gstbak)',
      type: FileType.custom,
      allowedExtensions: const <String>['gstbak'],
    );
    if (picked == null || !context.mounted) {
      return (null, false);
    }
    final String? pickedPath = picked.path;
    if (pickedPath == null || pickedPath.isEmpty) {
      return (
        const BackupActionStatus(
          'Could not access selected backup file.',
          isError: true,
        ),
        false,
      );
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Restore Encrypted Backup?'),
        content: const Text(
          'Your current database will be backed up first inside '
          'pre_upgrade_backups/ before restoring.\n\n'
          'After verification and restore, VyaparVault will lock so you can '
          'unlock cleanly with the restored database.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Verify & Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return (null, false);
    }
    try {
      // 1. Decrypt and verify SHA-256 BEFORE touching the live database.
      final verifiedBytes = await BackupService().decryptAndVerify(
        backupBytes: await File(pickedPath).readAsBytes(),
        passphrase: passphrase,
      );
      final Directory support = await getApplicationSupportDirectory();
      final File targetDb = File(
        p.join(support.path, DataDirectoryMigrator.dbFileName),
      );
      // 2. Keep a safety copy of the current DB before replacing it.
      if (targetDb.existsSync()) {
        await DataDirectoryMigrator.backupBeforeUpgradeIfNeeded(
          dbFile: targetDb,
          appVersion: 'pre_restore_${DateTime.now().millisecondsSinceEpoch}',
          maxSnapshots: 5,
        );
      }
      // 3. Close active SQLite handle cleanly before atomic swap on Windows.
      final db = ref.read(appDatabaseProvider).value;
      if (db != null) {
        await db.close();
      }
      ref.invalidate(appDatabaseProvider);
      // 4. Write verified DB atomically and remove stale WAL/SHM sidecars.
      await targetDb.parent.create(recursive: true);
      final File tempFile = File('${targetDb.path}.restore_tmp');
      await tempFile.writeAsBytes(verifiedBytes, flush: true);
      await tempFile.rename(targetDb.path);
      for (final String sidecar in <String>[
        '${targetDb.path}-wal',
        '${targetDb.path}-shm',
      ]) {
        final File f = File(sidecar);
        if (f.existsSync()) {
          await f.delete();
        }
      }
      return (null, true);
    } on BackupIntegrityException catch (e) {
      return (BackupActionStatus(e.message, isError: true), false);
    } catch (e) {
      return (BackupActionStatus('Restore failed: $e', isError: true), false);
    }
  }

  /// Generates and saves the monthly GSTR-1 `.xlsx` workbook.
  static Future<BackupActionStatus?> exportGstrWorkbook({
    required CompanyRecord? company,
    required InvoiceRepo? invoiceRepo,
    required String monthFilter,
  }) async {
    if (company == null || invoiceRepo == null) {
      return const BackupActionStatus(
        'Select an active company first.',
        isError: true,
      );
    }
    try {
      final List<InvoiceRecord> invoices = await invoiceRepo.listByCompany(
        company.id,
      );
      final List<GstrInvoiceBundle> bundles = <GstrInvoiceBundle>[];
      final String normalizedFilter = monthFilter
          .trim()
          .replaceAll('.', '-')
          .replaceAll('/', '-');
      for (final InvoiceRecord inv in invoices) {
        final String normalizedInvDate = inv.invDate
            .replaceAll('.', '-')
            .replaceAll('/', '-');
        if (normalizedFilter.isNotEmpty &&
            !normalizedInvDate.contains(normalizedFilter)) {
          continue;
        }
        bundles.add(
          GstrInvoiceBundle(
            invoice: inv,
            items: await invoiceRepo.getItems(inv.id),
          ),
        );
      }
      final xlsxBytes = GstrExportService.buildMonthlyWorkbook(bundles);
      final String cleanMonth = monthFilter.trim().replaceAll(
        RegExp(r'[^0-9]'),
        '-',
      );
      final Uri? saved = await FilePicker.saveFile(
        fileName: 'GSTR1_${cleanMonth.isEmpty ? 'all' : cleanMonth}.xlsx',
        bytes: xlsxBytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        dialogTitle: 'Export GSTR-1 Monthly Workbook (.xlsx)',
      );
      return saved == null
          ? null
          : BackupActionStatus(
              'Exported ${bundles.length} invoice(s) to GSTR-1 XLSX.',
            );
    } catch (e) {
      return BackupActionStatus('GSTR-1 export failed: $e', isError: true);
    }
  }

  /// Validates and saves bulk NIC e-Invoice (`v1.1`) or e-Way Bill JSON.
  static Future<BackupActionStatus?> exportBulkNicJson({
    required BuildContext context,
    required CompanyRecord? company,
    required InvoiceRepo? repo,
    required String monthFilter,
    required bool isEinvoice,
  }) async {
    if (company == null || repo == null) {
      return const BackupActionStatus(
        'Select an active company first.',
        isError: true,
      );
    }
    try {
      final List<InvoiceRecord> all = await repo.listByCompany(company.id);
      final String filter = monthFilter.trim();
      final List<InvoiceRecord> filtered = filter.isEmpty
          ? all
          : all
                .where(
                  (InvoiceRecord inv) => inv.invDate
                      .replaceAll('.', '/')
                      .endsWith(filter.replaceAll('.', '/')),
                )
                .toList(growable: false);
      if (filtered.isEmpty) {
        return BackupActionStatus(
          'No invoices matched "$filter".',
          isError: true,
        );
      }
      final List<InvoiceExportBundle> bundles = <InvoiceExportBundle>[];
      for (final InvoiceRecord inv in filtered) {
        bundles.add(
          InvoiceExportBundle(
            invoice: inv,
            items: await repo.getItems(inv.id),
          ),
        );
      }
      final String jsonText = isEinvoice
          ? EinvoiceJsonExportService.buildJson(bundles)
          : EwayBillJsonExportService.buildJson(bundles);
      final NicValidationResult validation = NicExportValidator.validate(
        bundles: bundles,
        exportedJson: jsonText,
        forEwayBill: !isEinvoice,
      );
      if (!context.mounted) {
        return null;
      }
      final bool proceed = await showNicValidationDialog(
        context,
        result: validation,
      );
      if (!proceed) {
        return null;
      }
      final String safeMonth = filter.isEmpty
          ? 'all'
          : filter.replaceAll(RegExp(r'[^0-9]'), '-');
      final String fileName = isEinvoice
          ? 'einvoice_bulk_$safeMonth.json'
          : 'ewaybill_bulk_$safeMonth.json';
      final Uri? saved = await FilePicker.saveFile(
        fileName: fileName,
        bytes: utf8.encode(jsonText),
        mimeType: 'application/json',
        dialogTitle: isEinvoice
            ? 'Export Bulk e-Invoice JSON (NIC v1.1)'
            : 'Export Bulk e-Way Bill JSON (NIC)',
      );
      if (saved == null) {
        return null;
      }
      return BackupActionStatus(
        isEinvoice
            ? 'Exported ${filtered.length} invoice(s) to $fileName — upload on einvoice1.gst.gov.in.'
            : 'Exported ${filtered.length} invoice(s) to $fileName — upload on ewaybillgst.gov.in.',
      );
    } catch (e) {
      return BackupActionStatus('Bulk JSON export failed: $e', isError: true);
    }
  }
}
