import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/utils/date_format_utils.dart';
import '../../../core/utils/indian_currency.dart';
import '../../../core/utils/validators.dart';
import '../../../data/models/company_record.dart';
import '../../../data/models/invoice_record.dart';
import '../../../data/models/party_record.dart';
import '../../../data/models/product_record.dart';
import '../../../data/repositories/invoice_repo.dart';
import '../../../services/dispatch/email_service.dart';
import '../../../services/dispatch/share_provider.dart';
import '../../../services/dispatch/whatsapp_service.dart';
import '../../../services/dispatch/windows_share_provider.dart';
import '../../../services/dsc/dsc_provider.dart';
import '../../../services/export/einvoice_json_export_service.dart';
import '../../../services/export/eway_bill_json_export_service.dart';
import '../../../services/export/nic_export_validator.dart';
import '../../../services/export/nic_json_helpers.dart';
import '../../../services/export/nic_response_importer.dart';
import '../../../services/pdf/pdf_export_service.dart';
import '../../../services/pdf/pdf_invoice_builder.dart';
import '../../../services/pdf/pdf_signer_service.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/einvoice_mode_provider.dart';
import '../application/invoice_copies_provider.dart';
import '../application/invoice_round_off_provider.dart';
import '../application/invoice_watermark_provider.dart';
import 'invoice_builder_screen.dart';
import 'invoice_preview_screen.dart';
import 'nic_validation_dialog.dart';

/// Filter for NIC e-Invoice IRN status.
enum _EinvoiceFilter { all, pending, generated }

/// Supported sort orders for the invoices list.
enum _InvoiceSort {
  dateDesc('Date (Newest)'),
  dateAsc('Date (Oldest)'),
  fyDesc('FY (Newest)'),
  fyAsc('FY (Oldest)'),
  divisionAsc('Railway Division (A–Z)'),
  divisionDesc('Railway Division (Z–A)'),
  invNoAsc('Invoice No. (A–Z)'),
  amountDesc('Net Amount (High–Low)');

  const _InvoiceSort(this.label);
  final String label;
}

/// Lists invoices for the active company with search, Financial Year filter,
/// status chips, sorting, Preview, Edit/View, optional DSC Sign, and Delete
/// Draft actions.
class InvoicesScreen extends ConsumerStatefulWidget {
  /// Creates an [InvoicesScreen].
  const InvoicesScreen({super.key});

  @override
  ConsumerState<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends ConsumerState<InvoicesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String? _selectedFy;
  String? _selectedDivision;
  InvoiceStatus? _statusFilter;
  _EinvoiceFilter _einvoiceFilter = _EinvoiceFilter.all;
  _InvoiceSort _sort = _InvoiceSort.dateDesc;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  static Map<String, Object?> _decodeSnapshot(String rawJson) {
    try {
      final Object? decoded = jsonDecode(rawJson);
      if (decoded is Map<String, Object?>) {
        return decoded;
      }
    } catch (_) {
      // Ignore malformed snapshots during display/search.
    }
    return const <String, Object?>{};
  }

  static String _partyField(String rawJson, String key) {
    final Object? value = _decodeSnapshot(rawJson)[key];
    return value is String ? value.trim() : '';
  }

  static String _fyOf(InvoiceRecord inv) =>
      DateFormatUtils.financialYearFromString(inv.invDate) ?? '';

  static String _divisionOf(InvoiceRecord inv) {
    final String consigneeDiv = _partyField(
      inv.consigneeSnapshotJson,
      'railway_division',
    );
    if (consigneeDiv.isNotEmpty) {
      return consigneeDiv.toUpperCase();
    }
    return _partyField(
      inv.receiverSnapshotJson,
      'railway_division',
    ).toUpperCase();
  }

  List<String> _availableDivisions(List<InvoiceRecord> invoices) {
    final Set<String> divs = <String>{};
    bool hasNonRailway = false;
    for (final InvoiceRecord inv in invoices) {
      final String div = _divisionOf(inv);
      if (div.isEmpty) {
        hasNonRailway = true;
      } else {
        divs.add(div);
      }
    }
    final List<String> sorted = divs.toList()..sort();
    if (hasNonRailway) {
      sorted.add('NONE');
    }
    return sorted;
  }

  List<String> _availableFys(List<InvoiceRecord> invoices) {
    final Set<String> fys = <String>{};
    for (final InvoiceRecord inv in invoices) {
      final String fy = _fyOf(inv);
      if (fy.isNotEmpty) {
        fys.add(fy);
      }
    }
    final List<String> sorted = fys.toList()
      ..sort((String a, String b) => b.compareTo(a));
    return sorted;
  }

  List<InvoiceRecord> _filterAndSort(List<InvoiceRecord> invoices) {
    final String q = _searchQuery.trim().toLowerCase();
    final List<InvoiceRecord> filtered = invoices.where((InvoiceRecord inv) {
      if (_statusFilter != null && inv.status != _statusFilter) {
        return false;
      }
      if (_einvoiceFilter == _EinvoiceFilter.pending && inv.hasIrn) {
        return false;
      }
      if (_einvoiceFilter == _EinvoiceFilter.generated && !inv.hasIrn) {
        return false;
      }
      if (_selectedFy != null && _fyOf(inv) != _selectedFy) {
        return false;
      }
      if (_selectedDivision != null) {
        final String div = _divisionOf(inv);
        if (_selectedDivision == 'NONE' ? div.isNotEmpty : div != _selectedDivision) {
          return false;
        }
      }
      if (q.isEmpty) {
        return true;
      }
      final String receiverName = _partyField(inv.receiverSnapshotJson, 'name');
      final String receiverGstin = _partyField(
        inv.receiverSnapshotJson,
        'gstin',
      );
      final String consigneeName = _partyField(
        inv.consigneeSnapshotJson,
        'name',
      );
      final String consigneeGstin = _partyField(
        inv.consigneeSnapshotJson,
        'gstin',
      );
      final String division = _divisionOf(inv);
      final String haystack = <String>[
        inv.invNo,
        inv.invDate,
        inv.taxType,
        division,
        receiverName,
        receiverGstin,
        consigneeName,
        consigneeGstin,
      ].join(' ').toLowerCase();
      return haystack.contains(q);
    }).toList();

    int compareDates(InvoiceRecord a, InvoiceRecord b) {
      final DateTime? da = DateFormatUtils.tryParseDate(a.invDate);
      final DateTime? db = DateFormatUtils.tryParseDate(b.invDate);
      if (da != null && db != null) {
        final int cmp = da.compareTo(db);
        if (cmp != 0) {
          return cmp;
        }
      } else if (da != null) {
        return 1;
      } else if (db != null) {
        return -1;
      }
      final int updatedCmp = a.updatedAtUtc.compareTo(b.updatedAtUtc);
      return updatedCmp != 0 ? updatedCmp : a.invNo.compareTo(b.invNo);
    }

    filtered.sort((InvoiceRecord a, InvoiceRecord b) {
      switch (_sort) {
        case _InvoiceSort.dateDesc:
          return compareDates(b, a);
        case _InvoiceSort.dateAsc:
          return compareDates(a, b);
        case _InvoiceSort.fyDesc:
          final int fyCmp = _fyOf(b).compareTo(_fyOf(a));
          return fyCmp != 0 ? fyCmp : compareDates(b, a);
        case _InvoiceSort.fyAsc:
          final int fyCmp = _fyOf(a).compareTo(_fyOf(b));
          return fyCmp != 0 ? fyCmp : compareDates(a, b);
        case _InvoiceSort.divisionAsc:
          final String da = _divisionOf(a);
          final String db = _divisionOf(b);
          if (da.isEmpty && db.isNotEmpty) {
            return 1;
          }
          if (da.isNotEmpty && db.isEmpty) {
            return -1;
          }
          final int divCmp = da.compareTo(db);
          return divCmp != 0 ? divCmp : compareDates(b, a);
        case _InvoiceSort.divisionDesc:
          final String da = _divisionOf(a);
          final String db = _divisionOf(b);
          if (da.isEmpty && db.isNotEmpty) {
            return 1;
          }
          if (da.isNotEmpty && db.isEmpty) {
            return -1;
          }
          final int divCmp = db.compareTo(da);
          return divCmp != 0 ? divCmp : compareDates(b, a);
        case _InvoiceSort.invNoAsc:
          return a.invNo.compareTo(b.invNo);
        case _InvoiceSort.amountDesc:
          final int amtCmp = b.netPaise.compareTo(a.netPaise);
          return amtCmp != 0 ? amtCmp : compareDates(b, a);
      }
    });
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final CompanyRecord? company = ref.watch(activeCompanyProvider);
    final bool einvoiceEnabled = ref.watch(einvoiceModeProvider);
    final AsyncValue<List<InvoiceRecord>> invoicesAsync = ref.watch(
      activeInvoicesProvider,
    );
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    if (company == null) {
      return const Center(
        child: Text('Add a company first to create GST invoices.'),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text('Invoices', style: theme.textTheme.headlineSmall),
              const SizedBox(width: 12),
              if (einvoiceEnabled)
                OutlinedButton.icon(
                  key: const Key('import_nic_json_btn'),
                  onPressed: () => _importNicResponse(context, ref, company),
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: const Text('Import Signed JSON'),
                ),
              FilledButton.icon(
                onPressed: () => _openBuilder(context, ref, company),
                icon: const Icon(Icons.add),
                label: const Text('New Invoice'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: invoicesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object err, _) =>
                  Center(child: Text('Failed to load invoices: $err')),
              data: (List<InvoiceRecord> allInvoices) {
                if (allInvoices.isEmpty) {
                  return const Center(child: Text('No invoices yet.'));
                }
                final List<String> fys = _availableFys(allInvoices);
                final String? effectiveFy =
                    (_selectedFy != null && fys.contains(_selectedFy))
                    ? _selectedFy
                    : null;
                final List<String> divisions = _availableDivisions(allInvoices);
                final String? effectiveDivision =
                    (_selectedDivision != null &&
                        divisions.contains(_selectedDivision))
                    ? _selectedDivision
                    : null;
                final List<InvoiceRecord> invoices = _filterAndSort(
                  allInvoices,
                );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        SizedBox(
                          width: 280,
                          child: TextField(
                            key: const Key('invoice_search_field'),
                            controller: _searchCtrl,
                            onChanged: (String v) =>
                                setState(() => _searchQuery = v),
                            decoration: InputDecoration(
                              hintText: 'Search invoice no., party, GSTIN...',
                              prefixIcon: const Icon(Icons.search, size: 18),
                              suffixIcon: _searchQuery.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Clear search',
                                      icon: const Icon(Icons.close, size: 16),
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        setState(() => _searchQuery = '');
                                      },
                                    ),
                              isDense: true,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 140,
                          child: DropdownButtonFormField<String?>(
                            key: const Key('invoice_fy_filter'),
                            isExpanded: true,
                            initialValue: effectiveFy,
                            decoration: const InputDecoration(
                              labelText: 'Financial Year',
                              isDense: true,
                            ),
                            items: <DropdownMenuItem<String?>>[
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('All FY'),
                              ),
                              ...fys.map(
                                (String fy) => DropdownMenuItem<String?>(
                                  value: fy,
                                  child: Text('FY $fy'),
                                ),
                              ),
                            ],
                            onChanged: (String? value) =>
                                setState(() => _selectedFy = value),
                          ),
                        ),
                        SizedBox(
                          width: 170,
                          child: DropdownButtonFormField<String?>(
                            key: const Key('invoice_division_filter'),
                            isExpanded: true,
                            initialValue: effectiveDivision,
                            decoration: const InputDecoration(
                              labelText: 'Railway Division',
                              isDense: true,
                            ),
                            items: <DropdownMenuItem<String?>>[
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('All Divisions'),
                              ),
                              ...divisions.map(
                                (String div) => DropdownMenuItem<String?>(
                                  value: div,
                                  child: Text(
                                    div == 'NONE' ? 'Non-Railway' : div,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (String? value) =>
                                setState(() => _selectedDivision = value),
                          ),
                        ),
                        SizedBox(
                          width: 195,
                          child: DropdownButtonFormField<_InvoiceSort>(
                            key: const Key('invoice_sort_dropdown'),
                            isExpanded: true,
                            initialValue: _sort,
                            decoration: const InputDecoration(
                              labelText: 'Sort By',
                              isDense: true,
                            ),
                            items: _InvoiceSort.values
                                .map(
                                  (_InvoiceSort s) =>
                                      DropdownMenuItem<_InvoiceSort>(
                                        value: s,
                                        child: Text(
                                          s.label,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                )
                                .toList(growable: false),
                            onChanged: (_InvoiceSort? value) {
                              if (value != null) {
                                setState(() => _sort = value);
                              }
                            },
                          ),
                        ),
                        ChoiceChip(
                          label: const Text('All'),
                          selected: _statusFilter == null,
                          onSelected: (_) =>
                              setState(() => _statusFilter = null),
                        ),
                        ChoiceChip(
                          label: const Text('Draft'),
                          selected: _statusFilter == InvoiceStatus.draft,
                          onSelected: (_) => setState(
                            () => _statusFilter = InvoiceStatus.draft,
                          ),
                        ),
                        ChoiceChip(
                          label: const Text('Signed'),
                          selected: _statusFilter == InvoiceStatus.signed,
                          onSelected: (_) => setState(
                            () => _statusFilter = InvoiceStatus.signed,
                          ),
                        ),
                        if (einvoiceEnabled) ...<Widget>[
                          ChoiceChip(
                            key: const Key('einvoice_pending_chip'),
                            label: const Text('IRN Pending'),
                            selected: _einvoiceFilter == _EinvoiceFilter.pending,
                            onSelected: (_) => setState(
                              () => _einvoiceFilter =
                                  _einvoiceFilter == _EinvoiceFilter.pending
                                  ? _EinvoiceFilter.all
                                  : _EinvoiceFilter.pending,
                            ),
                          ),
                          ChoiceChip(
                            key: const Key('einvoice_generated_chip'),
                            label: const Text('IRN Generated'),
                            selected:
                                _einvoiceFilter == _EinvoiceFilter.generated,
                            onSelected: (_) => setState(
                              () => _einvoiceFilter =
                                  _einvoiceFilter == _EinvoiceFilter.generated
                                  ? _EinvoiceFilter.all
                                  : _EinvoiceFilter.generated,
                            ),
                          ),
                        ],
                        SizedBox(
                          width: 220,
                          child: SwitchListTile(
                            key: const Key('invoice_watermark_toggle'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: ref.watch(invoiceWatermarkProvider),
                            onChanged: (bool v) => ref
                                .read(invoiceWatermarkProvider.notifier)
                                .setEnabled(v),
                            title: const Text('Company Watermark'),
                          ),
                        ),
                        SizedBox(
                          width: 220,
                          child: SwitchListTile(
                            key: const Key('invoice_copies_toggle'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value:
                                ref.watch(invoiceCopyModeProvider) ==
                                InvoiceCopyMode.triplicate,
                            onChanged: (bool v) => ref
                                .read(invoiceCopyModeProvider.notifier)
                                .setTriplicate(v),
                            title: const Text('All 3 Copies'),
                          ),
                        ),
                        SizedBox(
                          width: 220,
                          child: SwitchListTile(
                            key: const Key('invoice_round_off_toggle'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: ref.watch(invoiceRoundOffProvider),
                            onChanged: (bool v) => ref
                                .read(invoiceRoundOffProvider.notifier)
                                .setEnabled(v),
                            title: const Text('Round-Off to ₹1'),
                          ),
                        ),
                        SizedBox(
                          width: 220,
                          child: SwitchListTile(
                            key: const Key('einvoice_mode_toggle'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: einvoiceEnabled,
                            onChanged: (bool v) {
                              ref
                                  .read(einvoiceModeProvider.notifier)
                                  .setEnabled(v);
                              if (!v &&
                                  _einvoiceFilter != _EinvoiceFilter.all) {
                                setState(
                                  () => _einvoiceFilter = _EinvoiceFilter.all,
                                );
                              }
                            },
                            title: const Text('e-Invoice (>₹5 Cr)'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (invoices.isNotEmpty)
                      Builder(
                        builder: (BuildContext context) {
                          int sumNet = 0;
                          int sumTax = 0;
                          for (final InvoiceRecord inv in invoices) {
                            sumNet += inv.netPaise;
                            sumTax +=
                                inv.igstPaise + inv.cgstPaise + inv.sgstPaise;
                          }
                          final bool hasFilter =
                              _searchQuery.trim().isNotEmpty ||
                              _selectedFy != null ||
                              _selectedDivision != null ||
                              _statusFilter != null ||
                              _einvoiceFilter != _EinvoiceFilter.all;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    '${invoices.length} invoice${invoices.length == 1 ? '' : 's'}  •  '
                                    'Net: ₹ ${IndianCurrency.formatPaise(sumNet)}  •  '
                                    'GST: ₹ ${IndianCurrency.formatPaise(sumTax)}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (hasFilter)
                                  TextButton.icon(
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() {
                                        _searchQuery = '';
                                        _selectedFy = null;
                                        _selectedDivision = null;
                                        _statusFilter = null;
                                        _einvoiceFilter = _EinvoiceFilter.all;
                                      });
                                    },
                                    icon: const Icon(
                                      Icons.filter_alt_off_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Clear Filters'),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    Expanded(
                      child: invoices.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const Text('No invoices match your filters.'),
                                  const SizedBox(height: 8),
                                  OutlinedButton.icon(
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() {
                                        _searchQuery = '';
                                        _selectedFy = null;
                                        _selectedDivision = null;
                                        _statusFilter = null;
                                        _einvoiceFilter = _EinvoiceFilter.all;
                                      });
                                    },
                                    icon: const Icon(
                                      Icons.filter_alt_off_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Clear Filters'),
                                  ),
                                ],
                              ),
                            )
                          : ListView.separated(
                              itemCount: invoices.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (BuildContext context, int index) {
                                final InvoiceRecord inv = invoices[index];
                                final bool isSigned =
                                    inv.status == InvoiceStatus.signed;
                                final String receiverName = _partyField(
                                  inv.receiverSnapshotJson,
                                  'name',
                                );
                                final String fy = _fyOf(inv);
                                final String div = _divisionOf(inv);
                                final String subtitle = <String>[
                                  if (receiverName.isNotEmpty) receiverName,
                                  if (div.isNotEmpty) div,
                                  DateFormatUtils.displayDdMmYyyy(inv.invDate),
                                  if (fy.isNotEmpty) 'FY $fy',
                                  inv.taxType,
                                  'Net: Rs. ${IndianCurrency.formatPaise(inv.netPaise)}',
                                ].join(' • ');

                                return Card(
                                  child: ListTile(
                                    leading: Icon(
                                      isSigned
                                          ? Icons.verified_outlined
                                          : Icons.edit_document,
                                      color: isSigned
                                          ? colors.primary
                                          : colors.outline,
                                    ),
                                    title: Wrap(
                                      spacing: 8,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: <Widget>[
                                        Text(inv.invNo),
                                        Chip(
                                          label: Text(inv.status.dbValue),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        if (inv.hasIrn)
                                          Chip(
                                            avatar: Icon(
                                              Icons.qr_code_2_outlined,
                                              size: 14,
                                              color: colors.primary,
                                            ),
                                            label: const Text('IRN'),
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                      ],
                                    ),
                                    subtitle: Text(
                                      subtitle,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: Wrap(
                                      spacing: 4,
                                      children: <Widget>[
                                        IconButton(
                                          tooltip: isSigned
                                              ? 'Download PDF'
                                              : 'Download PDF (Unsigned)',
                                          icon: const Icon(
                                            Icons.download_outlined,
                                          ),
                                          onPressed: () =>
                                              _downloadPdf(context, ref, inv),
                                        ),
                                        IconButton(
                                          tooltip: 'Email Invoice',
                                          icon: const Icon(
                                            Icons.email_outlined,
                                          ),
                                          onPressed: () => _emailInvoice(
                                            context,
                                            ref,
                                            company,
                                            inv,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Share on WhatsApp',
                                          icon: const Icon(Icons.chat_outlined),
                                          onPressed: () => _shareWhatsApp(
                                            context,
                                            ref,
                                            company,
                                            inv,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Preview PDF',
                                          icon: const Icon(
                                            Icons.picture_as_pdf_outlined,
                                          ),
                                          onPressed: () =>
                                              _preview(context, ref, inv),
                                        ),
                                        if (!isSigned)
                                          IconButton(
                                            tooltip:
                                                'Sign with eMudhra DSC (Optional)',
                                            icon: const Icon(
                                              Icons.draw_outlined,
                                            ),
                                            onPressed: () =>
                                                _signInvoice(context, ref, inv),
                                          ),
                                        IconButton(
                                          tooltip: 'Duplicate as new draft',
                                          icon: const Icon(Icons.copy_outlined),
                                          onPressed: () => _openBuilder(
                                            context,
                                            ref,
                                            company,
                                            duplicateFrom: inv,
                                          ),
                                        ),
                                        PopupMenuButton<String>(
                                          tooltip:
                                              'Export NIC JSON (e-Invoice / e-Way Bill)',
                                          icon: const Icon(
                                            Icons.data_object_outlined,
                                          ),
                                          onSelected: (String choice) =>
                                              _exportNicJson(
                                                context,
                                                ref,
                                                inv,
                                                choice,
                                              ),
                                          itemBuilder: (_) =>
                                              <PopupMenuEntry<String>>[
                                                if (einvoiceEnabled)
                                                  const PopupMenuItem<String>(
                                                    value: 'einvoice',
                                                    child: Text(
                                                      'Export e-Invoice JSON (NIC v1.1)',
                                                    ),
                                                  ),
                                                const PopupMenuItem<String>(
                                                  value: 'eway',
                                                  child: Text(
                                                    'Export e-Way Bill JSON (NIC)',
                                                  ),
                                                ),
                                                if (einvoiceEnabled)
                                                  const PopupMenuItem<String>(
                                                    value: 'import_nic',
                                                    child: Text(
                                                      'Import NIC Signed JSON',
                                                    ),
                                                  ),
                                              ],
                                        ),
                                        IconButton(
                                          tooltip: isSigned
                                              ? 'View invoice'
                                              : 'Edit draft',
                                          icon: Icon(
                                            isSigned
                                                ? Icons.visibility_outlined
                                                : Icons.edit_outlined,
                                          ),
                                          onPressed: () => _openBuilder(
                                            context,
                                            ref,
                                            company,
                                            existing: inv,
                                          ),
                                        ),
                                        if (!isSigned)
                                          IconButton(
                                            tooltip: 'Delete draft',
                                            icon: Icon(
                                              Icons.delete_outline,
                                              color: colors.error,
                                            ),
                                            onPressed: () =>
                                                _confirmAndDeleteDraft(
                                                  context,
                                                  ref,
                                                  inv,
                                                ),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openBuilder(
    BuildContext context,
    WidgetRef ref,
    CompanyRecord company, {
    InvoiceRecord? existing,
    InvoiceRecord? duplicateFrom,
  }) async {
    final List<PartyRecord> parties = await ref.read(
      activePartiesProvider.future,
    );
    final List<ProductRecord> products = await ref.read(
      activeProductsProvider.future,
    );
    final InvoiceRepo? invoiceRepo = ref.read(invoiceRepoProvider);
    final InvoiceRecord? source = existing ?? duplicateFrom;
    final List<InvoiceItemRecord> items =
        (source == null || invoiceRepo == null)
        ? const <InvoiceItemRecord>[]
        : await invoiceRepo.getItems(source.id);

    if (!context.mounted) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<InvoiceRecord>(
        builder: (_) => InvoiceBuilderScreen(
          company: company,
          parties: parties,
          products: products,
          existing: existing,
          existingItems: existing == null
              ? const <InvoiceItemRecord>[]
              : items,
          duplicateFrom: duplicateFrom,
          duplicateFromItems: duplicateFrom == null
              ? const <InvoiceItemRecord>[]
              : items,
        ),
      ),
    );
  }

  Future<File> _materializeInvoicePdf(
    WidgetRef ref,
    InvoiceRecord invoice,
  ) async {
    if (invoice.status == InvoiceStatus.signed &&
        invoice.signedPdfPath != null &&
        invoice.signedPdfPath!.isNotEmpty) {
      final File existing = File(invoice.signedPdfPath!);
      if (existing.existsSync()) {
        return existing;
      }
    }
    final InvoiceRepo repo = ref.read(invoiceRepoProvider)!;
    final List<InvoiceItemRecord> items = await repo.getItems(invoice.id);
    final BuiltInvoicePdf built = await PdfInvoiceBuilder.build(
      invoice: invoice,
      items: items,
      includeWatermark: ref.read(invoiceWatermarkProvider),
      copyLabels: ref.read(invoiceCopyModeProvider).labels,
      roundOffToRupee: ref.read(invoiceRoundOffProvider),
    );
    final Directory tmpDir = await getTemporaryDirectory();
    final String safeStem = Validators.sanitizeInvoiceFilename(invoice.invNo);
    final File outFile = File(p.join(tmpDir.path, '$safeStem.pdf'));
    await outFile.writeAsBytes(built.bytes, flush: true);
    return outFile;
  }

  Future<void> _emailInvoice(
    BuildContext context,
    WidgetRef ref,
    CompanyRecord company,
    InvoiceRecord invoice,
  ) async {
    final List<PartyRecord> parties = await ref.read(
      activePartiesProvider.future,
    );
    final String defaultEmail =
        parties
            .where((PartyRecord p) => p.id == invoice.receiverId)
            .map((PartyRecord p) => p.email)
            .firstOrNull ??
        '';
    if (!context.mounted) {
      return;
    }
    final String? recipient = await _promptInput(
      context,
      title: 'Email Invoice ${invoice.invNo}',
      label: 'Recipient Email',
      initialValue: defaultEmail,
    );
    if (recipient == null || recipient.trim().isEmpty) {
      return;
    }
    try {
      final File pdfFile = await _materializeInvoicePdf(ref, invoice);
      final EmailService service = EmailService(
        secretStore: ref.read(smtpSecretStoreProvider),
      );
      await service.sendInvoiceEmail(
        company: company,
        invoice: invoice,
        recipientEmail: recipient,
        pdfFile: pdfFile,
      );
      if (context.mounted) {
        _snack(context, 'Invoice sent to $recipient.');
      }
    } catch (e) {
      if (context.mounted) {
        _snack(context, 'Email dispatch failed: $e');
      }
    }
  }

  Future<void> _shareWhatsApp(
    BuildContext context,
    WidgetRef ref,
    CompanyRecord company,
    InvoiceRecord invoice,
  ) async {
    if (!Platform.isWindows) {
      _snack(context, 'WhatsApp desktop sharing is currently Windows-only.');
      return;
    }
    final List<PartyRecord> parties = await ref.read(
      activePartiesProvider.future,
    );
    final String defaultPhone =
        parties
            .where((PartyRecord p) => p.id == invoice.receiverId)
            .map((PartyRecord p) => p.phone)
            .firstOrNull ??
        '';
    if (!context.mounted) {
      return;
    }
    final String? phone = await _promptInput(
      context,
      title: 'Share ${invoice.invNo} on WhatsApp',
      label: 'Recipient Mobile (10-digit Indian number)',
      initialValue: defaultPhone,
    );
    if (phone == null || phone.trim().isEmpty) {
      return;
    }
    final File pdfFile = await _materializeInvoicePdf(ref, invoice);
    final WhatsAppService wa = WhatsAppService(
      shareProvider: WindowsShareProvider(),
    );
    final ShareResult result = await wa.shareInvoice(
      company: company,
      invoice: invoice,
      pdfPath: pdfFile.path,
      recipientPhone: phone,
    );
    if (context.mounted && result.message != null) {
      _snack(context, result.message!);
    }
  }

  static Future<String?> _promptInput(
    BuildContext context, {
    required String title,
    required String label,
    required String initialValue,
  }) async {
    final TextEditingController ctrl = TextEditingController(
      text: initialValue,
    );
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          decoration: InputDecoration(labelText: label),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return result;
  }

  Future<void> _downloadPdf(
    BuildContext context,
    WidgetRef ref,
    InvoiceRecord invoice,
  ) async {
    final InvoiceRepo? repo = ref.read(invoiceRepoProvider);
    if (repo == null) {
      return;
    }
    final List<InvoiceItemRecord> items = await repo.getItems(invoice.id);
    final PdfExportResult? exported = await PdfExportService()
        .downloadInvoicePdf(
          invoice: invoice,
          items: items,
          includeWatermark: ref.read(invoiceWatermarkProvider),
          copyLabels: ref.read(invoiceCopyModeProvider).labels,
          roundOffToRupee: ref.read(invoiceRoundOffProvider),
        );
    if (exported != null && context.mounted) {
      _snack(
        context,
        exported.isDigitallySigned
            ? 'Signed PDF saved: ${exported.fileName}'
            : 'Unsigned PDF saved: ${exported.fileName}',
      );
    }
  }

  Future<void> _preview(
    BuildContext context,
    WidgetRef ref,
    InvoiceRecord invoice,
  ) async {
    final InvoiceRepo? repo = ref.read(invoiceRepoProvider);
    if (repo == null) {
      return;
    }
    final List<InvoiceItemRecord> items = await repo.getItems(invoice.id);
    final BuiltInvoicePdf built = await PdfInvoiceBuilder.build(
      invoice: invoice,
      items: items,
      includeWatermark: ref.read(invoiceWatermarkProvider),
      copyLabels: ref.read(invoiceCopyModeProvider).labels,
      roundOffToRupee: ref.read(invoiceRoundOffProvider),
    );
    if (!context.mounted) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InvoicePreviewScreen(
          title: 'Preview ${invoice.invNo}',
          pdfBytes: built.bytes,
          fileName: '${Validators.sanitizeInvoiceFilename(invoice.invNo)}.pdf',
        ),
      ),
    );
  }

  Future<void> _signInvoice(
    BuildContext context,
    WidgetRef ref,
    InvoiceRecord invoice,
  ) async {
    final DscProvider dsc = ref.read(dscProviderProvider);
    final InvoiceRepo? repo = ref.read(invoiceRepoProvider);
    if (repo == null) {
      return;
    }
    if (!dsc.isSupported) {
      _snack(context, 'Hardware DSC signing is not available on this platform.');
      return;
    }
    final List<DscCertificate> certs = await dsc.listCertificates();
    if (!context.mounted) {
      return;
    }
    if (certs.isEmpty) {
      _snack(context, 'No valid signing certificate found. Insert USB token.');
      return;
    }
    final DscCertificate? selected = await showDialog<DscCertificate>(
      context: context,
      builder: (BuildContext ctx) => SimpleDialog(
        title: const Text('Select eMudhra Certificate'),
        children: certs
            .map(
              (DscCertificate c) => SimpleDialogOption(
                onPressed: () => Navigator.of(ctx).pop(c),
                child: Text(c.subjectCommonName),
              ),
            )
            .toList(growable: false),
      ),
    );
    if (selected == null) {
      return;
    }
    final List<InvoiceItemRecord> items = await repo.getItems(invoice.id);
    final Directory supportDir = await getApplicationSupportDirectory();
    final Directory signedDir = Directory(
      p.join(supportDir.path, 'signed_pdfs'),
    );
    final PdfSignerService signer = PdfSignerService(
      dscProvider: dsc,
      invoiceRepo: repo,
    );
    await signer.signAndCommit(
      invoice: invoice,
      items: items,
      certificate: selected,
      outputDir: signedDir,
      authMode: 'PASSWORD',
      includeWatermark: ref.read(invoiceWatermarkProvider),
      copyLabels: ref.read(invoiceCopyModeProvider).labels,
      roundOffToRupee: ref.read(invoiceRoundOffProvider),
    );
    ref.read(dataRevisionProvider.notifier).bump();
    if (context.mounted) {
      _snack(context, 'Invoice ${invoice.invNo} signed and locked.');
    }
  }

  Future<void> _confirmAndDeleteDraft(
    BuildContext context,
    WidgetRef ref,
    InvoiceRecord invoice,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Delete Draft Invoice?'),
        content: Text(
          'Draft ${invoice.invNo} will be removed. Signed invoices are never affected.',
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
    final InvoiceRepo? repo = ref.read(invoiceRepoProvider);
    if (repo != null) {
      await repo.softDeleteDraft(invoice.id);
      ref.read(dataRevisionProvider.notifier).bump();
      if (context.mounted) {
        _snack(context, 'Draft ${invoice.invNo} deleted.');
      }
    }
  }

  Future<void> _exportNicJson(
    BuildContext context,
    WidgetRef ref,
    InvoiceRecord invoice,
    String choice,
  ) async {
    if (choice == 'import_nic') {
      final CompanyRecord? company = ref.read(activeCompanyProvider);
      if (company != null) {
        await _importNicResponse(
          context,
          ref,
          company,
          targetInvoice: invoice,
        );
      }
      return;
    }
    final InvoiceRepo? repo = ref.read(invoiceRepoProvider);
    if (repo == null) {
      return;
    }
    try {
      final List<InvoiceItemRecord> items = await repo.getItems(invoice.id);
      final List<InvoiceExportBundle> bundles = <InvoiceExportBundle>[
        InvoiceExportBundle(invoice: invoice, items: items),
      ];
      final bool isEinv = choice == 'einvoice';
      final String jsonText = isEinv
          ? EinvoiceJsonExportService.buildJson(bundles)
          : EwayBillJsonExportService.buildJson(bundles);
      final NicValidationResult validation = NicExportValidator.validate(
        bundles: bundles,
        exportedJson: jsonText,
        forEwayBill: !isEinv,
      );
      if (!context.mounted) {
        return;
      }
      final bool proceed = await showNicValidationDialog(
        context,
        result: validation,
      );
      if (!proceed || !context.mounted) {
        return;
      }
      final String stem = Validators.sanitizeInvoiceFilename(invoice.invNo);
      final String fileName = isEinv
          ? '${stem}_einvoice.json'
          : '${stem}_ewaybill.json';
      final Uri? saved = await FilePicker.saveFile(
        fileName: fileName,
        bytes: utf8.encode(jsonText),
        mimeType: 'application/json',
        dialogTitle: isEinv
            ? 'Export NIC e-Invoice JSON (v1.1)'
            : 'Export NIC e-Way Bill JSON',
      );
      if (saved != null && context.mounted) {
        _snack(
          context,
          isEinv
              ? 'Saved $fileName (upload at einvoice1.gst.gov.in).'
              : 'Saved $fileName (upload at ewaybillgst.gov.in).',
        );
      }
    } catch (e) {
      if (context.mounted) {
        _snack(context, 'JSON export failed: $e');
      }
    }
  }

  Future<void> _importNicResponse(
    BuildContext context,
    WidgetRef ref,
    CompanyRecord company, {
    InvoiceRecord? targetInvoice,
  }) async {
    final InvoiceRepo? repo = ref.read(invoiceRepoProvider);
    if (repo == null) {
      return;
    }
    try {
      final PlatformFile? file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const <String>['json'],
        dialogTitle: 'Select NIC Portal Signed JSON Response',
      );
      if (file == null || file.path == null || file.path!.isEmpty) {
        return;
      }
      final String raw = await File(file.path!).readAsString();
      final List<NicSignedResponse> responses =
          NicResponseImporter.parseResponses(raw);
      if (responses.isEmpty) {
        if (context.mounted) {
          _snack(context, 'No IRN or e-Way Bill records found in JSON file.');
        }
        return;
      }
      final List<InvoiceRecord> allInvoices = await repo.listByCompany(
        company.id,
      );
      int matched = 0;
      for (final NicSignedResponse r in responses) {
        InvoiceRecord? inv = targetInvoice;
        if (inv == null && r.docNo.isNotEmpty) {
          final String normTarget = NicJsonHelpers.normalizeDocNo(r.docNo);
          for (final InvoiceRecord candidate in allInvoices) {
            if (candidate.invNo.trim().toUpperCase() == r.docNo.toUpperCase() ||
                NicJsonHelpers.normalizeDocNo(candidate.invNo) == normTarget) {
              inv = candidate;
              break;
            }
          }
        }
        if (inv != null) {
          await repo.upsertEinvoiceMeta(
            invoiceId: inv.id,
            irn: r.irn,
            ackNo: r.ackNo,
            ackDate: r.ackDate,
            signedQrCode: r.signedQrCode,
            ewbNo: r.ewbNo,
            ewbDt: r.ewbDt,
            ewbValidTill: r.ewbValidTill,
          );
          matched++;
        }
      }
      ref.read(dataRevisionProvider.notifier).bump();
      if (context.mounted) {
        _snack(
          context,
          matched > 0
              ? 'Imported NIC signed metadata for $matched invoice(s).'
              : 'Parsed ${responses.length} record(s), but no matching invoice no. found.',
        );
      }
    } catch (e) {
      if (context.mounted) {
        _snack(context, 'Import failed: $e');
      }
    }
  }

  static void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
