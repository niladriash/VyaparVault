import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/app.dart';
import 'package:gst_billing_suite/core/security/auth_config_store.dart';
import 'package:gst_billing_suite/core/security/crypto_service.dart';
import 'package:gst_billing_suite/core/theme/theme_mode_provider.dart';
import 'package:gst_billing_suite/features/auth/application/auth_controller.dart';
import 'package:gst_billing_suite/features/workspace/application/workspace_providers.dart';
import 'package:gst_billing_suite/services/dsc/unsupported_dsc_provider.dart';
import 'package:gst_billing_suite/services/sync/local_noop_sync_provider.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('First-run setup unlocks workspace and theme toggle persists', (
    WidgetTester tester,
  ) async {
    String? persistedTheme;
    final InMemoryAuthConfigStore store = InMemoryAuthConfigStore();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authConfigStoreProvider.overrideWithValue(store),
          appDatabaseProvider.overrideWith((Ref ref) async => null),
          cryptoServiceProvider.overrideWithValue(
            CryptoService(pbkdf2Iterations: 1000),
          ),
          themeModePersistenceProvider.overrideWithValue(
            (String mode) async => persistedTheme = mode,
          ),
        ],
        child: const GstBillingApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Welcome to VyaparVault'), findsOneWidget);
    expect(find.text('Guest (Offline)'), findsOneWidget);
    expect(find.text('Google (Encrypted)'), findsOneWidget);
    final MaterialApp app = tester.widget<MaterialApp>(
      find.byType(MaterialApp),
    );
    expect(app.themeMode, ThemeMode.system);
    expect(app.theme?.useMaterial3, isTrue);
    expect(app.darkTheme?.useMaterial3, isTrue);

    // Complete first-run setup.
    final Finder fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'StrongPass#2026');
    await tester.enterText(fields.at(1), 'StrongPass#2026');
    await tester.tap(find.text('Continue as Guest (Offline)'));
    await tester.pumpAndSettle();

    // First-run Quick Tour launches automatically after setup; dismiss it.
    expect(find.text('Step 1 of 6'), findsOneWidget);
    await tester.tap(find.text('Skip Tour'));
    await tester.pumpAndSettle();

    expect(find.text('Welcome to VyaparVault'), findsOneWidget);
    expect(find.text('Quick Setup Checklist'), findsOneWidget);

    // Open Security & Appearance and toggle Dark theme.
    await tester.tap(find.byTooltip('Security & Appearance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(persistedTheme, 'DARK');

    // Lock workspace and verify Login screen appears.
    await tester.tap(find.text('Lock Now'));
    await tester.pumpAndSettle();
    expect(find.text('Unlock Workspace'), findsOneWidget);
  });

  test('ThemeModeNotifier defaults to system, hydrates, and persists', () async {
    String? saved;
    final ProviderContainer container = ProviderContainer(
      overrides: [
        themeModePersistenceProvider.overrideWithValue(
          (String mode) async => saved = mode,
        ),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(themeModeProvider), ThemeMode.system);
    await container.read(themeModeProvider.notifier).setThemeMode(ThemeMode.dark);
    expect(container.read(themeModeProvider), ThemeMode.dark);
    expect(saved, 'DARK');

    container.read(themeModeProvider.notifier).hydrateFromDb('LIGHT');
    expect(container.read(themeModeProvider), ThemeMode.light);
    expect(themeModeToDbValue(ThemeMode.system), 'SYSTEM');
    expect(themeModeFromDbValue('UNKNOWN'), ThemeMode.system);
  });

  test('UnsupportedDscProvider reports unsupported and rejects signing', () async {
    const UnsupportedDscProvider provider = UnsupportedDscProvider();
    expect(provider.isSupported, isFalse);
    expect(await provider.listCertificates(), isEmpty);
    await expectLater(
      provider.signDigest(thumbprint: 'stub', digest: Uint8List(32)),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('LocalNoopSyncProvider handles offline no-op operations', () async {
    const LocalNoopSyncProvider provider = LocalNoopSyncProvider();
    expect(await provider.pullDelta(sinceCursor: 0), isEmpty);
    await provider.pushDelta(const []);
    await provider.uploadEncryptedBlob('key', Uint8List(0));
    await expectLater(
      provider.downloadEncryptedBlob('key'),
      throwsA(isA<UnsupportedError>()),
    );
  });
}
