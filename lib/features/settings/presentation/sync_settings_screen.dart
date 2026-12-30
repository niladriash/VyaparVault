import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../data/db/app_database.dart';
import '../../../data/models/audit_and_sync_records.dart';
import '../../../data/repositories/audit_repo.dart';
import '../../../data/repositories/sync_outbox_repo.dart';
import '../../../services/sync/cloud_sync_provider.dart';
import '../../../services/sync/google_drive_sync_provider.dart';
import '../../../services/sync/local_noop_sync_provider.dart';
import '../../../services/sync/s3_sync_provider.dart';
import '../../../services/sync/sync_engine.dart';
import '../../../services/sync/webdav_sync_provider.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/presentation/google_account_dialog.dart';
import '../../workspace/application/workspace_providers.dart';

enum _SyncBackend { offline, googleDrive, webdav, s3 }

/// Zero-knowledge E2EE Cloud Sync Settings & Conflict Audit Viewer.
class SyncSettingsScreen extends ConsumerStatefulWidget {
  /// Creates a [SyncSettingsScreen].
  const SyncSettingsScreen({super.key});

  @override
  ConsumerState<SyncSettingsScreen> createState() => _SyncSettingsScreenState();
}

class _SyncSettingsScreenState extends ConsumerState<SyncSettingsScreen> {
  static const FlutterSecureStorage _secure = FlutterSecureStorage();
  static const String _keyEndpoint = 'gst_billing_sync_endpoint';
  static const String _keyBucket = 'gst_billing_sync_bucket';
  static const String _keyUser = 'gst_billing_sync_user';
  static const String _keySecret = 'gst_billing_sync_secret';
  static const String _keyBackend = 'gst_billing_sync_backend';

  final TextEditingController _endpointCtrl = TextEditingController();
  final TextEditingController _bucketCtrl = TextEditingController();
  final TextEditingController _userCtrl = TextEditingController();
  final TextEditingController _secretCtrl = TextEditingController();

  _SyncBackend _backend = _SyncBackend.offline;
  bool _busy = false;
  String? _statusMessage;
  bool _isError = false;
  List<AuditLogEntry> _conflicts = const <AuditLogEntry>[];

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _endpointCtrl.dispose();
    _bucketCtrl.dispose();
    _userCtrl.dispose();
    _secretCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final String? backendStr = await _secure.read(key: _keyBackend);
    final String? endpoint = await _secure.read(key: _keyEndpoint);
    final String? bucket = await _secure.read(key: _keyBucket);
    final String? user = await _secure.read(key: _keyUser);
    final String? secret = await _secure.read(key: _keySecret);
    if (!mounted) {
      return;
    }
    setState(() {
      _backend = switch (backendStr) {
        'googleDrive' => _SyncBackend.googleDrive,
        'webdav' => _SyncBackend.webdav,
        's3' => _SyncBackend.s3,
        _ => _SyncBackend.offline,
      };
      _endpointCtrl.text = endpoint ?? '';
      _bucketCtrl.text = bucket ?? '';
      _userCtrl.text = user ?? '';
      _secretCtrl.text = secret ?? '';
    });
    await _loadConflicts();
  }

  Future<void> _loadConflicts() async {
    final AuditRepo? audit = ref.read(auditRepoProvider);
    if (audit == null) {
      return;
    }
    final List<AuditLogEntry> all = await audit.listAll();
    if (!mounted) {
      return;
    }
    setState(() {
      _conflicts = all
          .where((AuditLogEntry e) => e.eventType.startsWith('SYNC_CONFLICT_'))
          .toList(growable: false)
          .reversed
          .toList(growable: false);
    });
  }

  Future<void> _saveSettings() async {
    await _secure.write(key: _keyBackend, value: _backend.name);
    await _secure.write(key: _keyEndpoint, value: _endpointCtrl.text.trim());
    await _secure.write(key: _keyBucket, value: _bucketCtrl.text.trim());
    await _secure.write(key: _keyUser, value: _userCtrl.text.trim());
    await _secure.write(key: _keySecret, value: _secretCtrl.text);
    _setStatus('Sync settings saved securely.');
  }

  Future<void> _syncNow() async {
    final AppDatabase? db = ref.read(appDatabaseProvider).value;
    final SyncOutboxRepo? outbox = ref.read(syncOutboxRepoProvider);
    final AuditRepo? audit = ref.read(auditRepoProvider);
    final dek = ref.read(sessionGuardProvider).activeDek;
    if (db == null || outbox == null || audit == null || dek == null) {
      _setStatus('Unlock database before syncing.', isError: true);
      return;
    }

    setState(() => _busy = true);
    try {
      final CloudSyncProvider provider = switch (_backend) {
        _SyncBackend.offline => const LocalNoopSyncProvider(),
        _SyncBackend.googleDrive => GoogleDriveSyncProvider(
          accessTokenProvider: () =>
              ref.read(googleOAuthProvider).getValidAccessToken(),
        ),
        _SyncBackend.webdav => WebDavSyncProvider(
          baseUrl: Uri.parse(_endpointCtrl.text.trim()),
          username: _userCtrl.text.trim(),
          password: _secretCtrl.text,
        ),
        _SyncBackend.s3 => S3SyncProvider(
          endpoint: Uri.parse(_endpointCtrl.text.trim()),
          bucket: _bucketCtrl.text.trim(),
          accessToken: _secretCtrl.text,
        ),
      };
      if (_backend == _SyncBackend.offline) {
        _setStatus('Sync is set to Offline Only.');
        return;
      }

      final Directory support = await getApplicationSupportDirectory();
      final SyncEngine engine = SyncEngine(
        db: db,
        outboxRepo: outbox,
        auditRepo: audit,
        provider: provider,
        blobDir: Directory(p.join(support.path, 'signed_pdfs')),
      );
      final SyncSummary summary = await engine.syncNow(masterDek: dek);
      ref.read(dataRevisionProvider.notifier).bump();
      await _loadConflicts();
      _setStatus(
        'Synced: ↑${summary.pushedDeltas} deltas, ↓${summary.pulledDeltas} deltas, '
        '↑${summary.uploadedBlobs} PDFs, ↓${summary.hydratedBlobs} PDFs '
        '(${summary.conflictsLogged} conflicts).',
      );
    } catch (e) {
      _setStatus('Sync failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _setStatus(String msg, {bool isError = false}) {
    if (!mounted) {
      return;
    }
    setState(() {
      _statusMessage = msg;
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
          'Zero-Knowledge Cloud Sync (E2EE)',
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SegmentedButton<_SyncBackend>(
                  segments: const <ButtonSegment<_SyncBackend>>[
                    ButtonSegment<_SyncBackend>(
                      value: _SyncBackend.offline,
                      label: Text('Offline'),
                    ),
                    ButtonSegment<_SyncBackend>(
                      value: _SyncBackend.googleDrive,
                      label: Text('Google Drive'),
                    ),
                    ButtonSegment<_SyncBackend>(
                      value: _SyncBackend.webdav,
                      label: Text('WebDAV'),
                    ),
                    ButtonSegment<_SyncBackend>(
                      value: _SyncBackend.s3,
                      label: Text('S3 / R2'),
                    ),
                  ],
                  selected: <_SyncBackend>{_backend},
                  onSelectionChanged: (Set<_SyncBackend> s) =>
                      setState(() => _backend = s.first),
                ),
                if (_backend == _SyncBackend.googleDrive) ...<Widget>[
                  const SizedBox(height: 14),
                  Text(
                    ref.watch(authControllerProvider).hasGoogleAccount
                        ? 'Google Drive appDataFolder linked to '
                              '${ref.watch(authControllerProvider).googleEmail}. '
                              'All synced deltas and signed PDFs are encrypted '
                              'locally with AES-256-GCM before upload.'
                        : 'Link your Google account below to sync encrypted '
                              'backups across Windows and future mobile apps '
                              '(₹0 storage — uses your own Google Drive).',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: <Widget>[
                      OutlinedButton.icon(
                        onPressed: _busy
                            ? null
                            : () async {
                                final bool ok =
                                    await ensureGoogleClientConfigured(
                                      context,
                                      ref,
                                    );
                                if (!ok || !context.mounted) return;
                                try {
                                  final String key = await ref
                                      .read(authControllerProvider.notifier)
                                      .linkOrRotateGoogleRecovery();
                                  final String email =
                                      ref
                                          .read(authControllerProvider)
                                          .googleEmail ??
                                      'Google';
                                  if (!context.mounted) return;
                                  await showRecoveryKeyOnceDialog(
                                    context,
                                    recoveryKey: key,
                                    googleEmail: email,
                                  );
                                  _setStatus('Google Drive linked ($email).');
                                } catch (e) {
                                  _setStatus(
                                    'Google link failed: $e',
                                    isError: true,
                                  );
                                }
                              },
                        icon: const Icon(Icons.login_outlined, size: 18),
                        label: Text(
                          ref.watch(authControllerProvider).hasGoogleAccount
                              ? 'Reconnect Google'
                              : 'Sign in with Google',
                        ),
                      ),
                    ],
                  ),
                ] else if (_backend != _SyncBackend.offline) ...<Widget>[
                  const SizedBox(height: 14),
                  TextField(
                    controller: _endpointCtrl,
                    decoration: const InputDecoration(
                      labelText: 'HTTPS Endpoint URL',
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_backend == _SyncBackend.s3)
                    TextField(
                      controller: _bucketCtrl,
                      decoration: const InputDecoration(labelText: 'Bucket'),
                    )
                  else
                    TextField(
                      controller: _userCtrl,
                      decoration: const InputDecoration(labelText: 'Username'),
                    ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _secretCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: _backend == _SyncBackend.s3
                          ? 'Access Token (OS keychain)'
                          : 'App Password (OS keychain)',
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 12,
                  children: <Widget>[
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _saveSettings,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('Save Settings'),
                    ),
                    FilledButton.icon(
                      onPressed: _busy ? null : _syncNow,
                      icon: const Icon(Icons.sync),
                      label: const Text('Sync Now'),
                    ),
                  ],
                ),
                if (_statusMessage != null) ...<Widget>[
                  const SizedBox(height: 12),
                  Text(
                    _statusMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _isError ? colors.error : colors.primary,
                    ),
                  ),
                ],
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
                Row(
                  children: <Widget>[
                    Text(
                      'Conflict Audit Viewer',
                      style: theme.textTheme.titleMedium,
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Refresh conflicts',
                      icon: const Icon(Icons.refresh),
                      onPressed: _loadConflicts,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_conflicts.isEmpty)
                  Text(
                    'No sync conflicts recorded.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  )
                else
                  for (final AuditLogEntry entry in _conflicts)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.warning_amber_outlined),
                      title: Text('${entry.eventType} (${entry.entityType})'),
                      subtitle: Text('${entry.entityId} • ${entry.metaJson}'),
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
