import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/constants/app_brand.dart';
import '../../../core/constants/app_changelog.dart';
import '../../../services/update/update_service.dart';
import 'changelog_view.dart';

/// Card for checking, verifying, and installing GitHub Release updates.
///
/// Downloads the Windows installer, checks its SHA-256 hash against
/// `SHA256SUMS.txt`, and launches the upgrade before closing the app.
class SoftwareUpdateCard extends StatefulWidget {
  /// Creates a [SoftwareUpdateCard].
  const SoftwareUpdateCard({this.updateService, super.key});

  /// Optional override for update checks and downloads (used in tests).
  final UpdateService? updateService;

  @override
  State<SoftwareUpdateCard> createState() => _SoftwareUpdateCardState();
}

class _SoftwareUpdateCardState extends State<SoftwareUpdateCard> {
  late final UpdateService _service = widget.updateService ?? UpdateService();

  bool _checking = false;
  bool _downloading = false;
  bool _checked = false;
  double? _progress;
  ReleaseInfo? _availableRelease;
  String? _statusMessage;
  bool _isError = false;
  String _currentNotes = '';

  @override
  void initState() {
    super.initState();
    _loadCurrentNotes();
  }

  Future<void> _loadCurrentNotes() async {
    final String notes = await AppChangelog.loadForVersion(AppBrand.version);
    if (mounted && notes.isNotEmpty) {
      setState(() => _currentNotes = notes);
    }
  }

  Future<void> _checkUpdates() async {
    setState(() {
      _checking = true;
      _statusMessage = null;
      _isError = false;
    });
    try {
      final ReleaseInfo? release = await _service.checkForUpdate();
      if (!mounted) {
        return;
      }
      setState(() {
        _checked = true;
        _availableRelease = release;
        _statusMessage = release == null
            ? 'You are running the latest version (v${AppBrand.version}).'
            : 'Update ${release.tagName} is available.';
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
        _statusMessage = 'Could not check for updates: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _checking = false);
      }
    }
  }

  Future<void> _downloadAndInstall() async {
    final ReleaseInfo? release = _availableRelease;
    if (release == null || release.installerUrl == null) {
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
      final File installer = await _service.downloadAndVerifyInstaller(
        release: release,
        destinationDir: updateDir,
        onProgress: (int received, int total) {
          if (!mounted || total <= 0) {
            return;
          }
          setState(() {
            _progress = (received / total).clamp(0.0, 1.0);
          });
        },
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _progress = 1.0;
        _statusMessage = 'Checksum verified. Launching installer...';
      });
      await _service.launchInstaller(installer);
      if (!mounted) {
        return;
      }
      setState(() {
        _statusMessage =
            'Installer launched for ${release.tagName}. Closing app to complete upgrade...';
      });
      // Wait briefly for the OS shell to launch setup before releasing the
      // single-instance mutex on exit.
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (Platform.isWindows) {
        exit(0);
      }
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
    final ReleaseInfo? release = _availableRelease;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Software Updates',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Current version: v${AppBrand.version}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                FilledButton.tonalIcon(
                  onPressed: (_checking || _downloading) ? null : _checkUpdates,
                  icon: _checking
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.system_update_alt_outlined, size: 18),
                  label: Text(_checking ? 'Checking...' : 'Check for Updates'),
                ),
              ],
            ),
            if (_statusMessage != null) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                _statusMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _isError
                      ? colors.error
                      : (_checked && release == null
                            ? colors.onSurfaceVariant
                            : colors.primary),
                ),
              ),
            ],
            if (_downloading) ...<Widget>[
              const SizedBox(height: 10),
              LinearProgressIndicator(value: _progress),
            ],
            if (release != null) ...<Widget>[
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  border: Border.all(color: colors.outlineVariant),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${AppBrand.name} ${release.tagName}',
                        style: theme.textTheme.titleSmall,
                      ),
                      if (release.releaseNotes.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 8),
                        ChangelogView(
                          markdown: release.releaseNotes,
                          maxHeight: 280,
                        ),
                      ],
                      const SizedBox(height: 12),
                      if (release.installerUrl != null)
                        FilledButton.icon(
                          onPressed: _downloading ? null : _downloadAndInstall,
                          icon: const Icon(Icons.download_outlined, size: 18),
                          label: const Text('Download & Install'),
                        )
                      else
                        Text(
                          'No Windows installer asset attached to this release.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      if (release.checksumsUrl != null) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          'Verified via SHA256SUMS.txt before installation.',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            if (_currentNotes.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              ExpansionTile(
                key: const Key('current_version_changelog_tile'),
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(top: 6),
                title: Text(
                  "What's New in v${AppBrand.version}",
                  style: theme.textTheme.labelLarge,
                ),
                subtitle: Text(
                  'View changelog for your currently installed version',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                children: <Widget>[
                  ChangelogView(markdown: _currentNotes, maxHeight: 260),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
