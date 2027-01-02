import 'dart:convert';

import '../../../core/utils/date_format_utils.dart';
import '../../../data/models/invoice_record.dart';

/// Filter for NIC e-Invoice IRN status.
enum EinvoiceFilter {
  /// Includes both pending and IRN-generated invoices.
  all,

  /// Includes only invoices without a recorded IRN.
  pending,

  /// Includes only invoices with a recorded IRN.
  generated,
}

/// Supported sort orders for the invoices list.
enum InvoiceSort {
  /// Newest invoice date first.
  dateDesc('Date (Newest)'),

  /// Oldest invoice date first.
  dateAsc('Date (Oldest)'),

  /// Latest financial year first, then newest date.
  fyDesc('FY (Newest)'),

  /// Earliest financial year first, then oldest date.
  fyAsc('FY (Oldest)'),

  /// Railway division code ascending (non-railway last).
  divisionAsc('Railway Division (A–Z)'),

  /// Railway division code descending (non-railway last).
  divisionDesc('Railway Division (Z–A)'),

  /// Invoice number ascending.
  invNoAsc('Invoice No. (A–Z)'),

  /// Highest net amount first.
  amountDesc('Net Amount (High–Low)');

  const InvoiceSort(this.label);

  /// User-facing sort option label.
  final String label;
}

/// Pure snapshot decoding, filtering, and sorting utilities for invoice lists.
abstract final class InvoiceFilterLogic {
  /// Decodes a frozen party snapshot JSON safely.
  static Map<String, Object?> decodeSnapshot(String rawJson) {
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

  /// Reads a trimmed string field from a frozen party snapshot JSON.
  static String partyField(String rawJson, String key) {
    final Object? value = decodeSnapshot(rawJson)[key];
    return value is String ? value.trim() : '';
  }

  /// Returns the Financial Year string (`26-27`) for [inv], or empty string.
  static String fyOf(InvoiceRecord inv) =>
      DateFormatUtils.financialYearFromString(inv.invDate) ?? '';

  /// Returns the Railway Division code from consignee, falling back to receiver.
  static String divisionOf(InvoiceRecord inv) {
    final String consigneeDiv = partyField(
      inv.consigneeSnapshotJson,
      'railway_division',
    );
    if (consigneeDiv.isNotEmpty) {
      return consigneeDiv.toUpperCase();
    }
    return partyField(
      inv.receiverSnapshotJson,
      'railway_division',
    ).toUpperCase();
  }

  /// Returns sorted distinct Railway Division codes (`NONE` appended if present).
  static List<String> availableDivisions(List<InvoiceRecord> invoices) {
    final Set<String> divs = <String>{};
    bool hasNonRailway = false;
    for (final InvoiceRecord inv in invoices) {
      final String div = divisionOf(inv);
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

  /// Returns distinct Financial Years sorted newest-first.
  static List<String> availableFys(List<InvoiceRecord> invoices) {
    final Set<String> fys = <String>{};
    for (final InvoiceRecord inv in invoices) {
      final String fy = fyOf(inv);
      if (fy.isNotEmpty) {
        fys.add(fy);
      }
    }
    final List<String> sorted = fys.toList()
      ..sort((String a, String b) => b.compareTo(a));
    return sorted;
  }

  /// Filters and sorts [invoices] without mutating the input list.
  static List<InvoiceRecord> filterAndSort({
    required List<InvoiceRecord> invoices,
    required String searchQuery,
    required String? selectedFy,
    required String? selectedDivision,
    required InvoiceStatus? statusFilter,
    required EinvoiceFilter einvoiceFilter,
    required InvoiceSort sort,
  }) {
    final String q = searchQuery.trim().toLowerCase();
    final List<InvoiceRecord> filtered = invoices.where((InvoiceRecord inv) {
      if (statusFilter != null && inv.status != statusFilter) {
        return false;
      }
      if (einvoiceFilter == EinvoiceFilter.pending && inv.hasIrn) {
        return false;
      }
      if (einvoiceFilter == EinvoiceFilter.generated && !inv.hasIrn) {
        return false;
      }
      if (selectedFy != null && fyOf(inv) != selectedFy) {
        return false;
      }
      if (selectedDivision != null) {
        final String div = divisionOf(inv);
        if (selectedDivision == 'NONE' ? div.isNotEmpty : div != selectedDivision) {
          return false;
        }
      }
      if (q.isEmpty) {
        return true;
      }
      final String haystack = <String>[
        inv.invNo,
        inv.invDate,
        inv.taxType,
        divisionOf(inv),
        partyField(inv.receiverSnapshotJson, 'name'),
        partyField(inv.receiverSnapshotJson, 'gstin'),
        partyField(inv.consigneeSnapshotJson, 'name'),
        partyField(inv.consigneeSnapshotJson, 'gstin'),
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
      switch (sort) {
        case InvoiceSort.dateDesc:
          return compareDates(b, a);
        case InvoiceSort.dateAsc:
          return compareDates(a, b);
        case InvoiceSort.fyDesc:
          final int fyCmp = fyOf(b).compareTo(fyOf(a));
          return fyCmp != 0 ? fyCmp : compareDates(b, a);
        case InvoiceSort.fyAsc:
          final int fyCmp = fyOf(a).compareTo(fyOf(b));
          return fyCmp != 0 ? fyCmp : compareDates(a, b);
        case InvoiceSort.divisionAsc:
          final String da = divisionOf(a);
          final String db = divisionOf(b);
          if (da.isEmpty && db.isNotEmpty) {
            return 1;
          }
          if (da.isNotEmpty && db.isEmpty) {
            return -1;
          }
          final int divCmp = da.compareTo(db);
          return divCmp != 0 ? divCmp : compareDates(b, a);
        case InvoiceSort.divisionDesc:
          final String da = divisionOf(a);
          final String db = divisionOf(b);
          if (da.isEmpty && db.isNotEmpty) {
            return 1;
          }
          if (da.isNotEmpty && db.isEmpty) {
            return -1;
          }
          final int divCmp = db.compareTo(da);
          return divCmp != 0 ? divCmp : compareDates(b, a);
        case InvoiceSort.invNoAsc:
          return a.invNo.compareTo(b.invNo);
        case InvoiceSort.amountDesc:
          final int amtCmp = b.netPaise.compareTo(a.netPaise);
          return amtCmp != 0 ? amtCmp : compareDates(b, a);
      }
    });
    return filtered;
  }
}
