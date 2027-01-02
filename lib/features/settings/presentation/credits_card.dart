import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_brand.dart';

/// Credits and open-source licenses card with verified GitHub links.
///
/// Falls back to copying allowlisted URLs to the clipboard when the browser
/// cannot be launched.
class CreditsCard extends StatelessWidget {
  /// Creates a [CreditsCard].
  const CreditsCard({super.key});

  /// Official public GitHub repository URL.
  static const String repoUrl = 'https://github.com/niladriash/VyaparVault';

  /// GitHub Releases page URL for manual installer downloads.
  static const String releasesUrl =
      'https://github.com/niladriash/VyaparVault/releases';

  Future<void> _openAllowlistedUrl(BuildContext context, String url) async {
    const Set<String> allowed = <String>{
      AppBrand.authorUrl,
      repoUrl,
      releasesUrl,
    };
    if (!allowed.contains(url)) {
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
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Link copied to clipboard: $url')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Credits & Licenses', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset(
                    'assets/icon/app_icon.png',
                    width: 40,
                    height: 40,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${AppBrand.name} v${AppBrand.version}',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        AppBrand.tagline,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Created & maintained by ${AppBrand.author} (${AppBrand.authorHandle}) • Apache-2.0',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '${AppBrand.copyright}. Free and open-source software '
              'licensed under the Apache License, Version 2.0.\n'
              'Built with Flutter, Riverpod, Drift, SQLite3MultipleCiphers, '
              'and Syncfusion PDF.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: () =>
                      _openAllowlistedUrl(context, AppBrand.authorUrl),
                  icon: const Icon(Icons.person_outline, size: 18),
                  label: const Text('Author'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _openAllowlistedUrl(context, repoUrl),
                  icon: const Icon(Icons.code_outlined, size: 18),
                  label: const Text('GitHub'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _openAllowlistedUrl(context, releasesUrl),
                  icon: const Icon(Icons.new_releases_outlined, size: 18),
                  label: const Text('Releases'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    showLicensePage(
                      context: context,
                      applicationName: AppBrand.name,
                      applicationVersion: AppBrand.version,
                      applicationIcon: Image.asset(
                        'assets/icon/app_icon.png',
                        width: 48,
                        height: 48,
                      ),
                      applicationLegalese:
                          '${AppBrand.copyright}\n'
                          'Licensed under the Apache License, Version 2.0',
                    );
                  },
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text('Open-Source Licenses'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
