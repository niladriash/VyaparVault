import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../auth/application/auth_controller.dart';
import '../../invoices/application/einvoice_mode_provider.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/backup_export_actions.dart';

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

  Future<void> _runBusy(Future<BackupActionStatus?> Function() action) async {
    setState(() => _busy = true);
    try {
      final BackupActionStatus? status = await action();
      if (status != null) {
        _setStatus(status.message, isError: status.isError);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _exportBackup() => _runBusy(
    () => BackupExportActions.exportEncryptedBackup(_passphraseCtrl.text),
  );

  Future<void> _restoreBackup() async {
    setState(() => _busy = true);
    try {
      final (BackupActionStatus? status, bool shouldLock) =
          await BackupExportActions.restoreEncryptedBackup(
            context: context,
            ref: ref,
            passphrase: _restorePassphraseCtrl.text,
          );
      if (shouldLock) {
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
      } else if (status != null) {
        _setStatus(status.message, isError: status.isError);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _exportGstr() => _runBusy(
    () => BackupExportActions.exportGstrWorkbook(
      company: ref.read(activeCompanyProvider),
      invoiceRepo: ref.read(invoiceRepoProvider),
      monthFilter: _monthCtrl.text,
    ),
  );

  Future<void> _exportBulkNicJson({required bool isEinvoice}) => _runBusy(
    () => BackupExportActions.exportBulkNicJson(
      context: context,
      company: ref.read(activeCompanyProvider),
      repo: ref.read(invoiceRepoProvider),
      monthFilter: _monthCtrl.text,
      isEinvoice: isEinvoice,
    ),
  );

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
        Text(
          'Backup, Restore & GSTR-1 Export',
          style: theme.textTheme.headlineSmall,
        ),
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
