import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/constants/app_brand.dart';
import '../../../services/update/update_service.dart';

/// Modal prompt displayed on app open when a newer GitHub Release is detected.
///
/// Allows the user to defer (`Later`) or immediately download, SHA-256 verify,
/// and launch the Windows installer.
class UpdatePromptDialog extends StatefulWidget {
  /// Creates an [UpdatePromptDialog].
  const UpdatePromptDialog({
    required this.release,
    required this.updateService,
    super.key,
  });

  final ReleaseInfo release;
  final UpdateService updateService;

  /// Shows the update prompt dialog.
  static Future<void> show(
    BuildContext context, {
    required ReleaseInfo release,
    required UpdateService updateService,
  }) => showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) =>
        UpdatePromptDialog(release: release, updateService: updateService),
  );

  @override
  State<UpdatePromptDialog> createState() => _UpdatePromptDialogState();
}

class _UpdatePromptDialogState extends State<UpdatePromptDialog> {
  bool _downloading = false;
  double? _progress;
  String? _statusMessage;
  bool _isError = false;

  Future<void> _downloadAndInstall() async {
    final ReleaseInfo release = widget.release;
    if (release.installerUrl == null) {
      return;
    }
    setState(() {
      _downloading = true;
      _progress = null;
      _isError = false;
      _statusMessage = 'Downloading ${release.installerFileName}...';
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
              if (!mounted || total <= 0) {
                return;
              }
              setState(() => _progress = (received / total).clamp(0.0, 1.0));
            },
          );
      if (!mounted) {
        return;
      }
      setState(() {
        _progress = 1.0;
        _statusMessage = 'Checksum verified. Launching installer...';
      });
      await widget.updateService.launchInstaller(installer);
      if (!mounted) {
        return;
      }
      setState(() {
        _statusMessage = 'Installer launched. Follow setup prompts to upgrade.';
      });
    } on UpdateSecurityException catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isError = true;
        _statusMessage = e.message;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isError = true;
        _statusMessage = 'Update failed: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _downloading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final ReleaseInfo release = widget.release;

    return AlertDialog(
      title: Row(
        children: <Widget>[
          Icon(Icons.system_update_alt_outlined, color: colors.primary),
          const SizedBox(width: 10),
          Expanded(child: Text('Update Available (${release.tagName})')),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'A newer version of ${AppBrand.name} is ready '
              '(current: v${AppBrand.version}).\n'
              'All encrypted invoices, masters, and signed PDFs are preserved automatically.',
              style: theme.textTheme.bodyMedium,
            ),
            if (release.releaseNotes.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: SingleChildScrollView(
                  child: Text(
                    release.releaseNotes,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
            if (release.checksumsUrl != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                'Verified via SHA256SUMS.txt before installation.',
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
        TextButton(
          onPressed: _downloading ? null : () => Navigator.of(context).pop(),
          child: const Text('Later'),
        ),
        if (release.installerUrl != null)
          FilledButton.icon(
            onPressed: _downloading ? null : _downloadAndInstall,
            icon: const Icon(Icons.download_outlined, size: 18),
            label: const Text('Download & Install'),
          ),
      ],
    );
  }
}
