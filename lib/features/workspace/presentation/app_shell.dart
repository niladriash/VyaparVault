import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_brand.dart';
import '../../../data/models/company_record.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/presentation/google_account_dialog.dart';
import '../../companies/presentation/companies_screen.dart';
import '../../invoices/application/invoice_actions.dart';
import '../../invoices/presentation/invoices_screen.dart';
import '../../letters/presentation/letters_screen.dart';
import '../../parties/presentation/parties_screen.dart';
import '../../products/presentation/products_screen.dart';
import '../../settings/presentation/backup_export_screen.dart';
import '../../settings/presentation/security_settings_screen.dart';
import '../../settings/presentation/sync_settings_screen.dart';
import '../../settings/presentation/theme_mode_toggle.dart';
import '../../settings/presentation/update_prompt_dialog.dart';
import '../../settings/presentation/user_guide_screen.dart';
import '../../../services/update/update_service.dart';
import '../application/workspace_providers.dart';
import 'home_dashboard_screen.dart';
import 'quick_tour_dialog.dart';

/// Main unlocked desktop navigation shell with active Company switcher.
class AppShell extends ConsumerStatefulWidget {
  /// Creates an [AppShell].
  const AppShell({super.key});

  /// Resets the once-per-session startup update guard (used in tests).
  @visibleForTesting
  static void resetStartupUpdateGuard() {
    _AppShellState._startupUpdateChecked = false;
  }

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  static bool _startupUpdateChecked = false;
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _showPendingRecoveryKeyIfAny();
      await _showPendingQuickTourIfAny();
      await _checkForUpdatesOnce();
    });
  }

  Future<void> _showPendingQuickTourIfAny() async {
    if (!mounted) {
      return;
    }
    if (!ref.read(authControllerProvider).pendingQuickTour) {
      return;
    }
    ref.read(authControllerProvider.notifier).clearPendingQuickTour();
    await QuickTourDialog.show(context);
  }

  Future<void> _showPendingRecoveryKeyIfAny() async {
    if (!mounted) {
      return;
    }
    final AuthUiState auth = ref.read(authControllerProvider);
    final String? key = auth.pendingRecoveryKey;
    if (key == null || key.isEmpty) {
      return;
    }
    await showRecoveryKeyOnceDialog(
      context,
      recoveryKey: key,
      googleEmail: auth.googleEmail ?? 'Google',
    );
    if (mounted) {
      ref.read(authControllerProvider.notifier).clearPendingRecoveryKey();
    }
  }

  Future<void> _checkForUpdatesOnce() async {
    if (_startupUpdateChecked || !mounted) {
      return;
    }
    _startupUpdateChecked = true;
    final UpdateService service = ref.read(updateServiceProvider);
    try {
      final ReleaseInfo? release = await service.checkForUpdate();
      if (release != null && mounted) {
        await UpdatePromptDialog.show(
          context,
          release: release,
          updateService: service,
        );
      }
    } catch (_) {
      // Silently ignore network/offline errors on startup.
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<CompanyRecord> companies =
        ref.watch(companiesProvider).value ?? const <CompanyRecord>[];
    final CompanyRecord? activeCompany = ref.watch(activeCompanyProvider);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            setState(() => _selectedIndex = 0),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            setState(() => _selectedIndex = 1),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            setState(() => _selectedIndex = 2),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
            setState(() => _selectedIndex = 3),
        const SingleActivator(LogicalKeyboardKey.digit5, control: true): () =>
            setState(() => _selectedIndex = 4),
        const SingleActivator(LogicalKeyboardKey.digit6, control: true): () =>
            setState(() => _selectedIndex = 5),
        const SingleActivator(LogicalKeyboardKey.digit7, control: true): () =>
            setState(() => _selectedIndex = 6),
        const SingleActivator(LogicalKeyboardKey.digit8, control: true): () =>
            setState(() => _selectedIndex = 7),
        const SingleActivator(LogicalKeyboardKey.keyL, control: true): () =>
            ref.read(authControllerProvider.notifier).lock(),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () {
          if (activeCompany != null) {
            InvoiceActions.openBuilder(context, ref, activeCompany);
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Image.asset('assets/icon/app_icon.png', width: 26, height: 26),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                AppBrand.name,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          if (companies.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  key: const Key('active_company_switcher'),
                  value: activeCompany?.id,
                  icon: const Icon(Icons.arrow_drop_down),
                  items: companies
                      .map(
                        (CompanyRecord c) => DropdownMenuItem<String>(
                          value: c.id,
                          child: Text(c.name),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (String? companyId) {
                    ref
                        .read(activeCompanyIdProvider.notifier)
                        .select(companyId);
                  },
                ),
              ),
            ),
          const ThemeModeMenuButton(),
          IconButton(
            tooltip: 'User Guide & Quick Tour',
            icon: const Icon(Icons.help_outline),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const UserGuideScreen(),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Security & Appearance',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SecuritySettingsScreen(),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Lock workspace (Ctrl+L)',
            icon: const Icon(Icons.lock_outline),
            onPressed: () => ref.read(authControllerProvider.notifier).lock(),
          ),
        ],
      ),
      body: Row(
        children: <Widget>[
          FocusTraversalGroup(
            child: NavigationRail(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (int index) =>
                  setState(() => _selectedIndex = index),
              labelType: NavigationRailLabelType.all,
              destinations: const <NavigationRailDestination>[
                NavigationRailDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home),
                  label: Text('Home'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.receipt_long_outlined),
                  selectedIcon: Icon(Icons.receipt_long),
                  label: Text('Invoices'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.business_outlined),
                  selectedIcon: Icon(Icons.business),
                  label: Text('Companies'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.people_outline),
                  selectedIcon: Icon(Icons.people),
                  label: Text('Parties'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.inventory_2_outlined),
                  selectedIcon: Icon(Icons.inventory_2),
                  label: Text('Products'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.mail_outline),
                  selectedIcon: Icon(Icons.mail),
                  label: Text('Letters'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.backup_outlined),
                  selectedIcon: Icon(Icons.backup),
                  label: Text('Backup'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.cloud_sync_outlined),
                  selectedIcon: Icon(Icons.cloud_sync),
                  label: Text('Sync'),
                ),
              ],
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: FocusTraversalGroup(
              child: switch (_selectedIndex) {
                0 => HomeDashboardScreen(
                  onNavigate: (int idx) => setState(() => _selectedIndex = idx),
                ),
                1 => const InvoicesScreen(),
                2 => const CompaniesScreen(),
                3 => const PartiesScreen(),
                4 => const ProductsScreen(),
                5 => const LettersScreen(),
                6 => const BackupExportScreen(),
                7 => const SyncSettingsScreen(),
                _ => const SizedBox.shrink(),
              },
            ),
          ),
        ],
      ),
      ),
      ),
    );
  }
}
