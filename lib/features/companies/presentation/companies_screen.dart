import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/models/company_record.dart';
import '../../../data/repositories/company_repo.dart';
import '../../workspace/application/workspace_providers.dart';
import 'company_form_dialog.dart';

/// Multi-company master management screen.
class CompaniesScreen extends ConsumerWidget {
  /// Creates a [CompaniesScreen].
  const CompaniesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<CompanyRecord>> companiesAsync = ref.watch(
      companiesProvider,
    );
    final CompanyRecord? active = ref.watch(activeCompanyProvider);
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text('Companies', style: theme.textTheme.headlineSmall),
              const Spacer(),
              FilledButton.icon(
                onPressed: () => showDialog<CompanyRecord>(
                  context: context,
                  builder: (_) => const CompanyFormDialog(),
                ),
                icon: const Icon(Icons.add),
                label: const Text('Add Company'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: companiesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object err, _) =>
                  Center(child: Text('Failed to load companies: $err')),
              data: (List<CompanyRecord> companies) {
                if (companies.isEmpty) {
                  return const Center(
                    child: Text('No companies yet. Add your first company.'),
                  );
                }
                return ListView.separated(
                  itemCount: companies.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (BuildContext context, int index) {
                    final CompanyRecord company = companies[index];
                    final bool isActive = active?.id == company.id;
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          Icons.business_outlined,
                          color: isActive ? colors.primary : colors.outline,
                        ),
                        title: Row(
                          children: <Widget>[
                            Flexible(child: Text(company.name)),
                            if (isActive) ...<Widget>[
                              const SizedBox(width: 8),
                              Chip(
                                label: const Text('Active'),
                                visualDensity: VisualDensity.compact,
                                backgroundColor: colors.primaryContainer,
                              ),
                            ],
                          ],
                        ),
                        subtitle: Text(
                          'GSTIN: ${company.gstin} • FY ${company.currentFy} • '
                          'Prefix: ${company.invPrefix}',
                        ),
                        trailing: Wrap(
                          spacing: 4,
                          children: <Widget>[
                            if (!isActive)
                              TextButton(
                                onPressed: () => ref
                                    .read(activeCompanyIdProvider.notifier)
                                    .select(company.id),
                                child: const Text('Set Active'),
                              ),
                            if (company.gstin.trim().isNotEmpty)
                              IconButton(
                                tooltip: 'Copy GSTIN',
                                icon: const Icon(Icons.copy_outlined),
                                onPressed: () async {
                                  final String gstin = company.gstin.trim();
                                  await Clipboard.setData(
                                    ClipboardData(text: gstin),
                                  );
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Copied GSTIN $gstin'),
                                        duration: const Duration(seconds: 2),
                                      ),
                                    );
                                  }
                                },
                              ),
                            IconButton(
                              tooltip: 'Edit company',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => showDialog<CompanyRecord>(
                                context: context,
                                builder: (_) =>
                                    CompanyFormDialog(existing: company),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Delete company',
                              icon: Icon(
                                Icons.delete_outline,
                                color: colors.error,
                              ),
                              onPressed: () => _confirmDelete(
                                context,
                                ref,
                                company,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    CompanyRecord company,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Remove Company?'),
        content: Text('Soft-delete "${company.name}" from active companies?'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    final CompanyRepo? repo = ref.read(companyRepoProvider);
    if (repo != null) {
      await repo.softDelete(company.id);
      // Purge the matching SMTP secret from secure storage along with the row.
      await ref.read(smtpSecretStoreProvider).deletePassword(company.id);
      ref.read(dataRevisionProvider.notifier).bump();
    }
  }
}
