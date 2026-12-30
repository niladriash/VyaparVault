import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/constants/app_changelog.dart';
import 'package:gst_billing_suite/core/theme/app_theme.dart';
import 'package:gst_billing_suite/data/db/app_database.dart';
import 'package:gst_billing_suite/features/settings/presentation/credits_card.dart';
import 'package:gst_billing_suite/features/settings/presentation/software_update_card.dart';
import 'package:gst_billing_suite/features/settings/presentation/user_guide_screen.dart';
import 'package:gst_billing_suite/features/workspace/application/workspace_providers.dart';
import 'package:gst_billing_suite/features/workspace/presentation/app_shell.dart';
import 'package:gst_billing_suite/services/update/update_service.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('CreditsCard renders maintainer, license, and GitHub links', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: CreditsCard()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Credits & Licenses'), findsOneWidget);
    expect(find.textContaining('Niladri Ash'), findsWidgets);
    expect(find.textContaining('niladriash'), findsWidgets);
    expect(find.text('Author'), findsOneWidget);
    expect(find.text('GitHub'), findsOneWidget);
    expect(find.text('Releases'), findsOneWidget);
    expect(find.text('Open-Source Licenses'), findsOneWidget);
  });

  testWidgets('SoftwareUpdateCard detects available update from UpdateService', (
    WidgetTester tester,
  ) async {
    final UpdateService mockService = UpdateService(
      currentVersion: '1.0.1',
      textFetcher: (_) async => jsonEncode(<String, Object?>{
        'tag_name': 'v1.1.0',
        'html_url': 'https://github.com/niladriash/VyaparVault/releases/tag/v1.1.0',
        'body': 'OTA update release notes.',
        'assets': <Map<String, Object?>>[
          <String, Object?>{
            'name': 'VyaparVault-Setup-1.1.0.exe',
            'browser_download_url':
                'https://github.com/niladriash/VyaparVault/releases/download/v1.1.0/VyaparVault-Setup-1.1.0.exe',
          },
          <String, Object?>{
            'name': 'SHA256SUMS.txt',
            'browser_download_url':
                'https://github.com/niladriash/VyaparVault/releases/download/v1.1.0/SHA256SUMS.txt',
          },
        ],
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: SoftwareUpdateCard(updateService: mockService)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check for Updates'));
    await tester.pumpAndSettle();

    expect(find.text('Update v1.1.0 is available.'), findsOneWidget);
    expect(find.text('VyaparVault v1.1.0'), findsOneWidget);
    expect(find.text('Download & Install'), findsOneWidget);
    expect(
      find.text('Verified via SHA256SUMS.txt before installation.'),
      findsOneWidget,
    );
  });

  testWidgets('AppShell auto-checks updates on open and prompts download dialog', (
    WidgetTester tester,
  ) async {
    AppShell.resetStartupUpdateGuard();
    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.ensureInitialized();
    addTearDown(db.close);

    final String longChangelog =
        '## Highlights\n'
        '- Added true WYSIWYG rich-text editor.\n'
        '- Fixed in-app update dialog loop.\n'
        '- Full changelog entry line: ${'details ' * 80}END_OF_CHANGELOG';

    final UpdateService mockService = UpdateService(
      currentVersion: '1.2.1',
      textFetcher: (_) async => jsonEncode(<String, Object?>{
        'tag_name': 'v1.3.0',
        'html_url': 'https://github.com/niladriash/VyaparVault/releases/tag/v1.3.0',
        'body': longChangelog,
        'assets': <Map<String, Object?>>[
          <String, Object?>{
            'name': 'VyaparVaultSetup_v1.3.0_x64.exe',
            'browser_download_url':
                'https://github.com/niladriash/VyaparVault/releases/download/v1.3.0/VyaparVaultSetup_v1.3.0_x64.exe',
          },
          <String, Object?>{
            'name': 'SHA256SUMS.txt',
            'browser_download_url':
                'https://github.com/niladriash/VyaparVault/releases/download/v1.3.0/SHA256SUMS.txt',
          },
        ],
      }),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWith((Ref ref) async => db),
          updateServiceProvider.overrideWithValue(mockService),
        ],
        child: MaterialApp(theme: AppTheme.light, home: const AppShell()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Update Available — v1.3.0'), findsOneWidget);
    expect(find.text('Highlights'), findsOneWidget);
    expect(find.textContaining('END_OF_CHANGELOG'), findsOneWidget);
    expect(find.text('Download & Install'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);

    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.text('Update Available — v1.3.0'), findsNothing);
  });

  test('AppChangelog extracts exact version section cleanly', () {
    const String md = '''
# Changelog

## [1.6.0] - 2026-12-31
### Highlights
- New feature A

## [1.5.0] - 2026-12-30
### Highlights
- Google Drive E2EE sync

## [1.4.0] - 2026-12-29
- Letters
''';
    final String v150 = AppChangelog.extractVersionSection(md, 'v1.5.0');
    expect(v150, contains('Google Drive E2EE sync'));
    expect(v150, isNot(contains('New feature A')));
    expect(v150, isNot(contains('Letters')));
    expect(AppChangelog.extractVersionSection(md, '9.9.9'), isEmpty);
  });

  testWidgets('UserGuideScreen renders sections, shortcuts, and replays Quick Tour', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const UserGuideScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('User Guide & Help'), findsOneWidget);
    expect(find.text('Replay Quick Tour'), findsOneWidget);
    expect(find.text('1. Companies, Parties & Products'), findsOneWidget);

    await tester.tap(find.text('Replay Quick Tour'));
    await tester.pumpAndSettle();
    expect(find.text('Step 1 of 6'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Step 2 of 6'), findsOneWidget);
    await tester.tap(find.text('Skip Tour'));
    await tester.pumpAndSettle();
    expect(find.text('Step 2 of 6'), findsNothing);
  });
}
