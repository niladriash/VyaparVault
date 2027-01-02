import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/constants/app_brand.dart';
import '../../../services/update/update_service.dart';
import 'changelog_view.dart';

/// Modal prompt displayed on app open when a newer GitHub Release is detected.
///
/// Displays the **complete** release changelog, real-time MB download progress,
/// SHA-256 verification, and cleanly exits VyaparVault after launching the
/// installer so Inno Setup never loops on the single-instance mutex.
class UpdatePromptDialog extends StatefulWidget {
  /// Creates an [UpdatePromptDialog].
  const UpdatePromptDialog({
    required this.release,
    required this.updateService,
    this.onExitApp,
    super.key,
  });

  /// Release metadata and installer assets to present to the user.
  final ReleaseInfo release;

  /// Service used to download, verify, and launch the installer.
  final UpdateService updateService;

  /// Optional callback invoked right after launching the installer.
  ///
  /// Defaults to exiting the process on Windows so Inno Setup upgrades without
  /// single-instance mutex conflicts.
  final VoidCallback? onExitApp;

  /// Shows the modal prompt for [release] using [updateService].
  ///
  /// If provided, [onExitApp] overrides the default Windows process exit after
  /// launching the installer.
  static Future<void> show(
    BuildContext context, {
    required ReleaseInfo release,
    required UpdateService updateService,
    VoidCallback? onExitApp,
  }) => showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => UpdatePromptDialog(
      release: release,
      updateService: updateService,
      onExitApp: onExitApp,
    ),
  );

  @override
  State<UpdatePromptDialog> createState() => _UpdatePromptDialogState();
}

class _UpdatePromptDialogState extends State<UpdatePromptDialog> {
  bool _downloading = false;
  bool _launched = false;
  double? _progress;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _statusMessage;
  bool _isError = false;

  Future<void> _openReleasesFallback() async {
    final String url = widget.release.htmlUrl.toString();
    if (!url.startsWith('https://github.com/niladriash/VyaparVault')) {
      return;
    }
    bool opened = false;
    if (Platform.isWindows) {
      try {
        final ProcessResult res = await Process.run('rundll32', <String>[
          'url.dll,FileProtocolHandler',
          url,
        ]);
        opened = res.exitCode == 0;
      } catch (_) {
        opened = false;
      }
    }
    if (!opened) {
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted) {
        setState(() => _statusMessage = 'Release URL copied: $url');
      }
    }
  }

  String _formatProgress() {
    if (_totalBytes <= 0) {
      final double mb = _receivedBytes / (1024 * 1024);
      return 'Downloading... ${mb.toStringAsFixed(1)} MB';
    }
    final double got = _receivedBytes / (1024 * 1024);
    final double tot = _totalBytes / (1024 * 1024);
    final int pct = ((_receivedBytes / _totalBytes) * 100).clamp(0, 100).round();
    return 'Downloading... ${got.toStringAsFixed(1)} / ${tot.toStringAsFixed(1)} MB ($pct%)';
  }

  Future<void> _downloadAndInstall() async {
    final ReleaseInfo release = widget.release;
    if (release.installerUrl == null) {
      return;
    }
    setState(() {
      _downloading = true;
      _launched = false;
      _progress = null;
      _receivedBytes = 0;
      _totalBytes = 0;
      _isError = false;
      _statusMessage = 'Connecting to GitHub Releases...';
    });
    try {
      final Directory tmpDir = await getTemporaryDirectory();
      final Directory updateDir = Directory(
        p.join(tmpDir.path, 'VyaparVault_updates'),
      );
      final File installer = await widget.updateService
          .downloadAndVerifyInstaller(
            release: release,
            destinationDir: updateDir,
            onProgress: (int received, int total) {
              if (!mounted) return;
              setState(() {
                _receivedBytes = received;
                _totalBytes = total;
                _progress = total > 0 ? (received / total).clamp(0.0, 1.0) : null;
                _statusMessage = _formatProgress();
              });
            },
          );
      if (!mounted) return;
      setState(() {
        _progress = 1.0;
        _statusMessage = 'Checksum verified. Launching installer & closing app...';
      });
      await widget.updateService.launchInstaller(installer);
      if (!mounted) return;
      setState(() {
        _launched = true;
        _downloading = false;
        _statusMessage = 'Installer started. VyaparVault will close to complete the upgrade.';
      });
      // Give the Windows shell a moment to spawn setup, then release the
      // single-instance mutex so Inno Setup never shows a "still running" loop.
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (widget.onExitApp != null) {
        widget.onExitApp!();
      } else if (Platform.isWindows) {
        exit(0);
      }
    } on UpdateSecurityException catch (e) {
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isError = true;
        _statusMessage = 'Update download failed: $e';
      });
    } finally {
      if (mounted && !_launched) {
        setState(() => _downloading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final ReleaseInfo release = widget.release;

    return PopScope(
      canPop: !_downloading,
      child: AlertDialog(
        title: Row(
          children: <Widget>[
            Icon(Icons.system_update_alt_outlined, color: colors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text('Update Available — ${release.tagName}'),
                  Text(
                    'Current: v${AppBrand.version}  →  New: ${release.tagName}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'All encrypted invoices, masters, and signed PDFs are preserved automatically during upgrade.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (release.releaseNotes.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                Text("What's New", style: theme.textTheme.labelLarge),
                const SizedBox(height: 6),
                Flexible(
                  child: ChangelogView(
                    markdown: release.releaseNotes,
                    maxHeight: (MediaQuery.sizeOf(context).height * 0.48)
                        .clamp(140.0, 380.0),
                  ),
                ),
              ],
              if (release.checksumsUrl != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  'SHA-256 checksum verified automatically before setup runs.',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              if (_downloading) ...<Widget>[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: _progress),
              ],
              if (_statusMessage != null) ...<Widget>[
                const SizedBox(height: 10),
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
        actions: <Widget>[
          if (_isError)
            TextButton.icon(
              onPressed: _openReleasesFallback,
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Open Release Page'),
            ),
          TextButton(
            onPressed: (_downloading || _launched)
                ? null
                : () => Navigator.of(context).pop(),
            child: const Text('Later'),
          ),
          if (release.installerUrl != null)
            FilledButton.icon(
              onPressed: (_downloading || _launched)
                  ? null
                  : _downloadAndInstall,
              icon: const Icon(Icons.download_outlined, size: 18),
              label: Text(_isError ? 'Retry Download' : 'Download & Install'),
            ),
        ],
      ),
    );
  }
}
