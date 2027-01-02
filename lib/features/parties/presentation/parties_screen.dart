import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/models/company_record.dart';
import '../../../data/models/party_record.dart';
import '../../../data/repositories/party_repo.dart';
import '../../workspace/application/workspace_providers.dart';
import 'party_form_dialog.dart';

/// Party master screen with role filtering, instant search, and linked
/// default-receiver hints for consignees.
class PartiesScreen extends ConsumerStatefulWidget {
  /// Creates a [PartiesScreen].
  const PartiesScreen({super.key});

  @override
  ConsumerState<PartiesScreen> createState() => _PartiesScreenState();
}

class _PartiesScreenState extends ConsumerState<PartiesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  PartyRole? _roleFilter;
  String _search = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final CompanyRecord? activeCompany = ref.watch(activeCompanyProvider);
    final AsyncValue<List<PartyRecord>> partiesAsync = ref.watch(
      activePartiesProvider,
    );
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    if (activeCompany == null) {
      return const Center(
        child: Text('Add a company first to manage Receivers & Consignees.'),
      );
    }

    final List<PartyRecord> allParties =
        partiesAsync.value ?? const <PartyRecord>[];
    final List<PartyRecord> receiverCandidates = allParties
        .where((PartyRecord p) => p.role != PartyRole.consignee)
        .toList(growable: false);
    final Map<String, String> partyNamesById = <String, String>{
      for (final PartyRecord p in allParties) p.id: p.name,
    };

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text('Parties', style: theme.textTheme.headlineSmall),
              const Spacer(),
              FilledButton.icon(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => PartyFormDialog(
                    activeCompany: activeCompany,
                    receiverCandidates: receiverCandidates,
                  ),
                ),
                icon: const Icon(Icons.person_add_outlined),
                label: const Text('Add Party'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              ChoiceChip(
                label: const Text('All'),
                selected: _roleFilter == null,
                onSelected: (_) => setState(() => _roleFilter = null),
              ),
              ChoiceChip(
                label: const Text('Receiver'),
                selected: _roleFilter == PartyRole.receiver,
                onSelected: (_) =>
                    setState(() => _roleFilter = PartyRole.receiver),
              ),
              ChoiceChip(
                label: const Text('Consignee'),
                selected: _roleFilter == PartyRole.consignee,
                onSelected: (_) =>
                    setState(() => _roleFilter = PartyRole.consignee),
              ),
              ChoiceChip(
                label: const Text('Both'),
                selected: _roleFilter == PartyRole.both,
                onSelected: (_) => setState(() => _roleFilter = PartyRole.both),
              ),
              SizedBox(
                width: 280,
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Search name or GSTIN...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _search.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _search = '');
                            },
                          ),
                  ),
                  onChanged: (String v) => setState(() => _search = v),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: partiesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object err, _) =>
                  Center(child: Text('Failed to load parties: $err')),
              data: (List<PartyRecord> parties) {
                final String q = _search.trim().toLowerCase();
                final List<PartyRecord> filtered = parties
                    .where((PartyRecord p) {
                      // Parties marked "both" match Receiver and Consignee tabs.
                      final bool roleMatch =
                          _roleFilter == null ||
                          p.role == _roleFilter ||
                          p.role == PartyRole.both;
                      final bool searchMatch =
                          q.isEmpty ||
                          p.name.toLowerCase().contains(q) ||
                          p.gstin.toLowerCase().contains(q);
                      return roleMatch && searchMatch;
                    })
                    .toList(growable: false);

                if (filtered.isEmpty) {
                  final bool hasFilter =
                      _roleFilter != null || _search.trim().isNotEmpty;
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Text('No matching parties.'),
                        if (hasFilter) ...<Widget>[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {
                                _roleFilter = null;
                                _search = '';
                              });
                            },
                            icon: const Icon(
                              Icons.filter_alt_off_outlined,
                              size: 16,
                            ),
                            label: const Text('Clear Filters'),
                          ),
                        ],
                      ],
                    ),
                  );
                }

                return ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (BuildContext context, int index) {
                    final PartyRecord party = filtered[index];
                    final String? linkedReceiver = party.defaultReceiverId == null
                        ? null
                        : partyNamesById[party.defaultReceiverId!];
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          Icons.location_city_outlined,
                          color: colors.primary,
                        ),
                        title: Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text(party.name),
                            Chip(
                              label: Text(party.role.dbValue),
                              visualDensity: VisualDensity.compact,
                            ),
                            if (party.railwayDivision.isNotEmpty)
                              Chip(
                                label: Text(party.railwayDivision),
                                visualDensity: VisualDensity.compact,
                              ),
                            if (party.companyId == null)
                              const Chip(
                                label: Text('Shared'),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                        subtitle: Text(
                          '${party.stateCode} ${party.stateName} • '
                          'GSTIN: ${party.gstin}'
                          '${linkedReceiver != null ? ' • Default Receiver: $linkedReceiver' : ''}',
                        ),
                        trailing: Wrap(
                          spacing: 4,
                          children: <Widget>[
                            if (party.gstin.trim().isNotEmpty)
                              IconButton(
                                tooltip: 'Copy GSTIN',
                                icon: const Icon(Icons.copy_outlined),
                                onPressed: () async {
                                  final String gstin = party.gstin.trim();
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
                              tooltip: 'Edit party',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => showDialog<bool>(
                                context: context,
                                builder: (_) => PartyFormDialog(
                                  activeCompany: activeCompany,
                                  receiverCandidates: receiverCandidates,
                                  existing: party,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Delete party',
                              icon: Icon(
                                Icons.delete_outline,
                                color: colors.error,
                              ),
                              onPressed: () =>
                                  _confirmAndDelete(context, ref, party),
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

  Future<void> _confirmAndDelete(
    BuildContext context,
    WidgetRef ref,
    PartyRecord party,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Delete Party?'),
        content: Text(
          'Remove "${party.name}" from the party master? '
          'Existing invoices keep their frozen snapshot.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    final PartyRepo? repo = ref.read(partyRepoProvider);
    if (repo != null) {
      await repo.softDelete(party.id);
      ref.read(dataRevisionProvider.notifier).bump();
    }
  }
}
