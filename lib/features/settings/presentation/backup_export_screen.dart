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
import '../../auth/application/auth_controller.dart';
import '../../invoices/application/einvoice_mode_provider.dart';
import '../../invoices/presentation/nic_validation_dialog.dart';
import '../../workspace/application/workspace_providers.dart';

/// Backup (`.gstbak` AES-256-GCM export & restore) and Monthly GSTR-1
/// (`.xlsx`) export screen.
class BackupExportScreen extends ConsumerStatefulWidget {
  /// Creates a [BackupExportScreen].
  const BackupExportScreen({super.key});

  @override
  ConsumerState<BackupExportScreen> createState() => _BackupExportScreenState();
}

class _BackupExportScreenState extends ConsumerState<BackupExportScreen> {
  final TextEditingController _passphraseCtrl = TextEditingController();
  final TextEditingController _restorePassphraseCtrl = TextEditingController();
  final TextEditingController _monthCtrl = TextEditingController(
    text:
        '${DateTime.now().month.toString().padLeft(2, '0')}/${DateTime.now().year}',
  );
  bool _busy = false;
  String? _statusMessage;
  bool _isError = false;

  @override
  void dispose() {
    _passphraseCtrl.dispose();
    _restorePassphraseCtrl.dispose();
    _monthCtrl.dispose();
    super.dispose();
  }

  Future<void> _exportBackup() async {
    final String passphrase = _passphraseCtrl.text;
    if (passphrase.length < BackupService.minPassphraseLength) {
      _setStatus(
        'Enter a passphrase of at least ${BackupService.minPassphraseLength} characters.',
        isError: true,
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final Directory support = await getApplicationSupportDirectory();
      final File dbFile = File(
        p.join(support.path, DataDirectoryMigrator.dbFileName),
      );
      if (!dbFile.existsSync()) {
        _setStatus('Database file not found yet.', isError: true);
        return;
      }
      final BackupService service = BackupService();
      final encrypted = await service.encryptBytes(
        sourceBytes: await dbFile.readAsBytes(),
        passphrase: passphrase,
      );
      final Uri? saved = await FilePicker.saveFile(
        fileName: 'gst_billing_backup.gstbak',
        bytes: encrypted,
        mimeType: 'application/octet-stream',
        dialogTitle: 'Export Encrypted Backup (.gstbak)',
      );
      if (saved != null) {
        _setStatus('Encrypted backup exported successfully.');
      }
    } catch (e) {
      _setStatus('Backup export failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _restoreBackup() async {
    final String passphrase = _restorePassphraseCtrl.text;
    if (passphrase.length < BackupService.minPassphraseLength) {
      _setStatus(
        'Enter the backup passphrase (min ${BackupService.minPassphraseLength} characters).',
        isError: true,
      );
      return;
    }

    final PlatformFile? picked = await FilePicker.pickFile(
      dialogTitle: 'Select Encrypted Backup (.gstbak)',
      type: FileType.custom,
      allowedExtensions: const <String>['gstbak'],
    );
    if (picked == null || !mounted) {
      return;
    }
    final String? pickedPath = picked.path;
    if (pickedPath == null || pickedPath.isEmpty) {
      _setStatus('Could not access selected backup file.', isError: true);
      return;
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
    if (confirmed != true || !mounted) {
      return;
    }

    setState(() => _busy = true);
    try {
      final BackupService service = BackupService();
      // 1. Decrypt and verify SHA-256 BEFORE touching the live database.
      final verifiedBytes = await service.decryptAndVerify(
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

      _restorePassphraseCtrl.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Backup verified & restored. Unlock workspace to load restored data.',
            ),
          ),
        );
        ref.read(authControllerProvider.notifier).lock();
      }
    } on BackupIntegrityException catch (e) {
      _setStatus(e.message, isError: true);
    } catch (e) {
      _setStatus('Restore failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _exportGstr() async {
    final CompanyRecord? company = ref.read(activeCompanyProvider);
    final InvoiceRepo? invoiceRepo = ref.read(invoiceRepoProvider);
    if (company == null || invoiceRepo == null) {
      _setStatus('Select an active company first.', isError: true);
      return;
    }
    final String monthFilter = _monthCtrl.text.trim();
    setState(() => _busy = true);
    try {
      final List<InvoiceRecord> invoices = await invoiceRepo.listByCompany(
        company.id,
      );
      final List<GstrInvoiceBundle> bundles = <GstrInvoiceBundle>[];
      final String normalizedFilter = monthFilter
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
        final List<InvoiceItemRecord> items = await invoiceRepo.getItems(
          inv.id,
        );
        bundles.add(GstrInvoiceBundle(invoice: inv, items: items));
      }
      final xlsxBytes = GstrExportService.buildMonthlyWorkbook(bundles);
      final String cleanMonth = monthFilter.replaceAll(RegExp(r'[^0-9]'), '-');
      final Uri? saved = await FilePicker.saveFile(
        fileName: 'GSTR1_${cleanMonth.isEmpty ? 'all' : cleanMonth}.xlsx',
        bytes: xlsxBytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        dialogTitle: 'Export GSTR-1 Monthly Workbook (.xlsx)',
      );
      if (saved != null) {
        _setStatus('Exported ${bundles.length} invoice(s) to GSTR-1 XLSX.');
      }
    } catch (e) {
      _setStatus('GSTR-1 export failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _exportBulkNicJson({required bool isEinvoice}) async {
    final CompanyRecord? company = ref.read(activeCompanyProvider);
    final InvoiceRepo? repo = ref.read(invoiceRepoProvider);
    if (company == null || repo == null) {
      _setStatus('Select an active company first.', isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final List<InvoiceRecord> all = await repo.listByCompany(company.id);
      final String filter = _monthCtrl.text.trim();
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
        _setStatus('No invoices matched "$filter".', isError: true);
        return;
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
      if (!mounted) {
        return;
      }
      final bool proceed = await showNicValidationDialog(
        context,
        result: validation,
      );
      if (!proceed) {
        return;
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
      if (saved != null) {
        _setStatus(
          isEinvoice
              ? 'Exported ${filtered.length} invoice(s) to $fileName — upload on einvoice1.gst.gov.in.'
              : 'Exported ${filtered.length} invoice(s) to $fileName — upload on ewaybillgst.gov.in.',
        );
      }
    } catch (e) {
      _setStatus('Bulk JSON export failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _setStatus(String message, {bool isError = false}) {
    if (!mounted) {
      return;
    }
    setState(() {
      _statusMessage = message;
      _isError = isError;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: <Widget>[
        Text('Backup, Restore & GSTR-1 Export', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Encrypted Backup (.gstbak)',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'Protects your encrypted database with AES-256-GCM and your '
                  'backup passphrase.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passphraseCtrl,
                  obscureText: true,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: 'Backup Passphrase (min 10 chars)',
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _exportBackup,
                    icon: const Icon(Icons.backup_outlined),
                    label: const Text('Export Encrypted Backup'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Restore from Backup (.gstbak)',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'Verifies AES-256-GCM authentication and SHA-256 checksum '
                  'before swapping the database. Automatically keeps a safety '
                  'copy of your current database in pre_upgrade_backups/.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _restorePassphraseCtrl,
                  obscureText: true,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: 'Backup Passphrase to Restore',
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    onPressed: _busy ? null : _restoreBackup,
                    icon: const Icon(Icons.restore_outlined),
                    label: const Text('Select & Restore Backup'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'GSTR-1 Monthly Export (.xlsx)',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: 240,
                  child: TextField(
                    controller: _monthCtrl,
                    enabled: !_busy,
                    decoration: const InputDecoration(
                      labelText: 'Month filter (MM/YYYY, blank = all)',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: <Widget>[
                      FilledButton.icon(
                        onPressed: _busy ? null : _exportGstr,
                        icon: const Icon(Icons.table_view_outlined),
                        label: const Text('Export GSTR-1 XLSX'),
                      ),
                      if (ref.watch(einvoiceModeProvider))
                        FilledButton.tonalIcon(
                          onPressed: _busy
                              ? null
                              : () => _exportBulkNicJson(isEinvoice: true),
                          icon: const Icon(Icons.qr_code_2_outlined),
                          label: const Text('Export e-Invoice JSON'),
                        ),
                      FilledButton.tonalIcon(
                        onPressed: _busy
                            ? null
                            : () => _exportBulkNicJson(isEinvoice: false),
                        icon: const Icon(Icons.local_shipping_outlined),
                        label: const Text('Export e-Way Bill JSON'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_statusMessage != null) ...<Widget>[
          const SizedBox(height: 16),
          Text(
            _statusMessage!,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: _isError ? colors.error : colors.primary,
            ),
          ),
        ],
      ],
    );
  }
}
