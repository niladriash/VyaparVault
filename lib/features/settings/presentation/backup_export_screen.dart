import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../data/models/company_record.dart';
import '../../../data/models/invoice_record.dart';
import '../../../data/repositories/invoice_repo.dart';
import '../../../services/export/backup_service.dart';
import '../../../services/export/gstr_export_service.dart';
import '../../workspace/application/workspace_providers.dart';

/// Backup (`.gstbak` AES-256-GCM) and Monthly GSTR-1 (`.xlsx`) export screen.
class BackupExportScreen extends ConsumerStatefulWidget {
  /// Creates a [BackupExportScreen].
  const BackupExportScreen({super.key});

  @override
  ConsumerState<BackupExportScreen> createState() => _BackupExportScreenState();
}

class _BackupExportScreenState extends ConsumerState<BackupExportScreen> {
  final TextEditingController _passphraseCtrl = TextEditingController();
  final TextEditingController _monthCtrl = TextEditingController(
    text:
        '${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().year}',
  );
  bool _busy = false;
  String? _statusMessage;
  bool _isError = false;

  @override
  void dispose() {
    _passphraseCtrl.dispose();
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
      final File dbFile = File(p.join(support.path, 'gst_billing.db'));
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
        Text('Backup & GSTR-1 Export', style: theme.textTheme.headlineSmall),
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
                      labelText: 'Month filter (MM-YYYY, blank = all)',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _exportGstr,
                    icon: const Icon(Icons.table_view_outlined),
                    label: const Text('Export GSTR-1 XLSX'),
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
