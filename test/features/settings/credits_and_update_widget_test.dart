import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/theme/app_theme.dart';
import 'package:gst_billing_suite/features/settings/presentation/credits_card.dart';
import 'package:gst_billing_suite/features/settings/presentation/software_update_card.dart';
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
    expect(find.textContaining('niladriash'), findsWidgets);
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
}
