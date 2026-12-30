import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_brand.dart';
import '../../../data/models/company_record.dart';
import '../../auth/application/auth_controller.dart';
import '../../companies/presentation/companies_screen.dart';
import '../../invoices/presentation/invoices_screen.dart';
import '../../letters/presentation/letters_screen.dart';
import '../../parties/presentation/parties_screen.dart';
import '../../products/presentation/products_screen.dart';
import '../../settings/presentation/backup_export_screen.dart';
import '../../settings/presentation/security_settings_screen.dart';
import '../../settings/presentation/sync_settings_screen.dart';
import '../../settings/presentation/theme_mode_toggle.dart';
import '../../settings/presentation/update_prompt_dialog.dart';
import '../../../services/update/update_service.dart';
import '../application/workspace_providers.dart';
import 'home_dashboard_screen.dart';

/// Main unlocked desktop navigation shell with active Company switcher.
class AppShell extends ConsumerStatefulWidget {
  /// Creates an [AppShell].
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _selectedIndex = 0;
  bool _updateChecked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkForUpdatesOnce());
  }

  Future<void> _checkForUpdatesOnce() async {
    if (_updateChecked || !mounted) {
      return;
    }
    _updateChecked = true;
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

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Image.asset('assets/icon/app_icon.png', width: 26, height: 26),
            const SizedBox(width: 10),
            const Text(AppBrand.name),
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
            tooltip: 'Lock workspace',
            icon: const Icon(Icons.lock_outline),
            onPressed: () => ref.read(authControllerProvider.notifier).lock(),
          ),
        ],
      ),
      body: Row(
        children: <Widget>[
          NavigationRail(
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
          const VerticalDivider(width: 1),
          Expanded(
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
        ],
      ),
    );
  }
}
