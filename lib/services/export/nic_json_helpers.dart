import 'dart:convert';

import 'package:decimal/decimal.dart';

import '../../core/utils/date_format_utils.dart';
import '../../data/models/invoice_record.dart';

/// Shared exact-decimal helpers and NIC master-code normalizers for
/// `EINVOICE_SCHEMA.xlsx` (`Version: "1.1"`) and e-Way Bill (`1.0.0621`).
/// Zero `double`/`float` arithmetic.
abstract final class NicJsonHelpers {
  static final RegExp _pinRegex = RegExp(r'\b([1-9]\d{5})\b');

  /// Official NIC `DocDtls.No` regex (cannot start with `0`, `/`, or `-`).
  static final RegExp docNoRegex = RegExp(r'^([A-Z1-9]{1}[A-Z0-9/-]{0,15})$');

  /// Official NIC GST UQC master code mapping (subset of most common units
  /// with aliases; unknown units map safely to `'OTH'`).
  static const Map<String, String> uqcAliases = <String, String>{
    'BAG': 'BAG',
    'BAGS': 'BAG',
    'BAL': 'BAL',
    'BALE': 'BAL',
    'BDL': 'BDL',
    'BUNDLE': 'BDL',
    'BKL': 'BKL',
    'BOU': 'BOU',
    'BOX': 'BOX',
    'BOXES': 'BOX',
    'BTL': 'BTL',
    'BOTTLE': 'BTL',
    'BUN': 'BUN',
    'CAN': 'CAN',
    'CBM': 'CBM',
    'CCM': 'CCM',
    'CMS': 'CMS',
    'CM': 'CMS',
    'CTN': 'CTN',
    'CARTON': 'CTN',
    'DOZ': 'DOZ',
    'DOZEN': 'DOZ',
    'DRM': 'DRM',
    'DRUM': 'DRM',
    'GGK': 'GGK',
    'GMS': 'GMS',
    'GM': 'GMS',
    'GRAM': 'GMS',
    'GRAMS': 'GMS',
    'GRS': 'GRS',
    'GYD': 'GYD',
    'KGS': 'KGS',
    'KG': 'KGS',
    'KILO': 'KGS',
    'KILOGRAM': 'KGS',
    'KLR': 'KLR',
    'KME': 'KME',
    'LTR': 'LTR',
    'L': 'LTR',
    'LITRE': 'LTR',
    'LITER': 'LTR',
    'MLT': 'MLT',
    'ML': 'MLT',
    'MTR': 'MTR',
    'M': 'MTR',
    'METER': 'MTR',
    'METRE': 'MTR',
    'MTS': 'MTS',
    'MT': 'MTS',
    'TON': 'MTS',
    'TONNE': 'MTS',
    'NOS': 'NOS',
    'NO': 'NOS',
    'NUM': 'NOS',
    'NUMBER': 'NOS',
    'NUMBERS': 'NOS',
    'OTH': 'OTH',
    'PAC': 'PAC',
    'PACK': 'PAC',
    'PKT': 'PAC',
    'PCS': 'PCS',
    'PC': 'PCS',
    'PIECE': 'PCS',
    'PIECES': 'PCS',
    'PRS': 'PRS',
    'PAIR': 'PRS',
    'PAIRS': 'PRS',
    'QTL': 'QTL',
    'ROL': 'ROL',
    'ROLL': 'ROL',
    'SET': 'SET',
    'SETS': 'SET',
    'SQF': 'SQF',
    'SQM': 'SQM',
    'SQY': 'SQY',
    'TBS': 'TBS',
    'TGM': 'TGM',
    'THD': 'THD',
    'TON_ALT': 'TON',
    'TUB': 'TUB',
    'UGS': 'UGS',
    'UNT': 'UNT',
    'UNIT': 'UNT',
    'UNITS': 'UNT',
    'YDS': 'YDS',
  };

  /// Normalizes a unit label to a valid 3-char NIC UQC master code (fallback `OTH`).
  static String normalizeUqc(String rawUnit) {
    final String key = rawUnit.trim().toUpperCase().replaceAll(
      RegExp(r'[^A-Z]'),
      '',
    );
    return uqcAliases[key] ?? 'OTH';
  }

  /// Normalizes `DocDtls.No` to uppercase, stripping illegal characters and
  /// leading `0`/`/`/`-`, capped at 16 chars per NIC regex
  /// `^([A-Z1-9]{1}[A-Z0-9/-]{0,15})$`.
  static String normalizeDocNo(String rawDocNo) {
    String cleaned = rawDocNo.trim().toUpperCase().replaceAll(
      RegExp(r'[^A-Z0-9/-]'),
      '',
    );
    cleaned = cleaned.replaceFirst(RegExp(r'^[0/-]+'), '');
    if (cleaned.length > 16) {
      cleaned = cleaned.substring(0, 16);
    }
    return cleaned;
  }

  /// Wraps an exact decimal string (e.g., `'1234.50'`) so [encodeExactJson]
  /// emits a raw JSON numeric literal without ever passing through `double`.
  static ExactJsonNumber paiseNumber(int paise) {
    final bool neg = paise < 0;
    final int absVal = paise.abs();
    final int rupees = absVal ~/ 100;
    final int rem = absVal % 100;
    final String sign = neg ? '-' : '';
    return ExactJsonNumber(
      '$sign$rupees.${rem.toString().padLeft(2, '0')}',
    );
  }

  /// Wraps a [Decimal] quantity string as a raw JSON numeric literal.
  static ExactJsonNumber decimalNumber(String rawDecimal) {
    final Decimal parsed = Decimal.tryParse(rawDecimal.trim()) ?? Decimal.zero;
    return ExactJsonNumber(parsed.toString());
  }

  /// Wraps basis-points GST rate (e.g., `1800` -> `18`, `1250` -> `12.5`).
  static ExactJsonNumber gstRateNumber(int gstBps) {
    final int whole = gstBps ~/ 100;
    final int frac = gstBps % 100;
    if (frac == 0) {
      return ExactJsonNumber('$whole');
    }
    final String fracStr = frac
        .toString()
        .padLeft(2, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return ExactJsonNumber('$whole.$fracStr');
  }

  /// Encodes JSON maps/lists while preserving [ExactJsonNumber] literals
  /// verbatim (zero `double` rounding drift).
  static String encodeExactJson(Object? value, {int indent = 2}) {
    final StringBuffer out = StringBuffer();
    _writeJson(out, value, indent: indent, depth: 0);
    return out.toString();
  }

  static void _writeJson(
    StringBuffer out,
    Object? value, {
    required int indent,
    required int depth,
  }) {
    if (value is ExactJsonNumber) {
      out.write(value.literal);
      return;
    }
    if (value == null || value is bool || value is int || value is String) {
      out.write(jsonEncode(value));
      return;
    }
    if (value is List<Object?>) {
      if (value.isEmpty) {
        out.write('[]');
        return;
      }
      out.write('[\n');
      for (int i = 0; i < value.length; i++) {
        out.write(' ' * (indent * (depth + 1)));
        _writeJson(out, value[i], indent: indent, depth: depth + 1);
        if (i < value.length - 1) {
          out.write(',');
        }
        out.write('\n');
      }
      out.write(' ' * (indent * depth));
      out.write(']');
      return;
    }
    if (value is Map<String, Object?>) {
      if (value.isEmpty) {
        out.write('{}');
        return;
      }
      out.write('{\n');
      final List<MapEntry<String, Object?>> entries = value.entries.toList();
      for (int i = 0; i < entries.length; i++) {
        out.write(' ' * (indent * (depth + 1)));
        out.write(jsonEncode(entries[i].key));
        out.write(': ');
        _writeJson(out, entries[i].value, indent: indent, depth: depth + 1);
        if (i < entries.length - 1) {
          out.write(',');
        }
        out.write('\n');
      }
      out.write(' ' * (indent * depth));
      out.write('}');
      return;
    }
    out.write(jsonEncode(value.toString()));
  }

  /// Safely decodes frozen party/seller JSON snapshot.
  static Map<String, Object?> decodeSnapshot(String rawJson) {
    try {
      final Object? decoded = jsonDecode(rawJson);
      if (decoded is Map<String, Object?>) {
        return decoded;
      }
    } catch (_) {
      // Ignore malformed snapshots cleanly.
    }
    return const <String, Object?>{};
  }

  /// Reads a trimmed string field from a snapshot map.
  static String snapStr(Map<String, Object?> map, String key) {
    final Object? v = map[key];
    return v is String ? v.trim() : '';
  }

  /// Extracts a valid 6-digit Indian PIN code (`100000..999999`), or returns
  /// `null` if missing/invalid (never emits invalid `0`!).
  static int? extractValidPin(Map<String, Object?> snap) {
    final String rawPin = snapStr(snap, 'pincode');
    if (RegExp(r'^[1-9]\d{5}$').hasMatch(rawPin)) {
      final int v = int.parse(rawPin);
      if (v >= 100000 && v <= 999999) {
        return v;
      }
    }
    final RegExpMatch? match = _pinRegex.firstMatch(snapStr(snap, 'address'));
    if (match == null) {
      return null;
    }
    final int v = int.parse(match.group(1)!);
    return (v >= 100000 && v <= 999999) ? v : null;
  }

  /// Splits an address into NIC `Addr1` (max 100 chars) and optional `Addr2`
  /// (never uses invalid `'-'` fallback; `Addr2` is omitted if `< 3` chars).
  static (String addr1, String? addr2) splitAddr(String address) {
    final String clean = address
        .replaceAll('\r', ' ')
        .replaceAll('\n', ', ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.length <= 100) {
      return (clean, null);
    }
    final String addr1 = clean.substring(0, 100).trim();
    final String rest = clean.substring(100).trim();
    final String cappedRest = rest.length > 100 ? rest.substring(0, 100) : rest;
    return (addr1, cappedRest.length >= 3 ? cappedRest : null);
  }

  /// Extracts a clean location string (prefers `city`, then `state_name`,
  /// never emits invalid `'-'`).
  static String extractLocation(Map<String, Object?> snap) {
    final String city = snapStr(snap, 'city');
    if (city.length >= 3) {
      return cap(city, 50);
    }
    final String state = snapStr(snap, 'state_name');
    if (state.length >= 3) {
      return cap(state, 50);
    }
    return city.isNotEmpty ? cap(city, 50) : cap(state, 50);
  }

  /// Normalizes date string to `DD/MM/YYYY` required by NIC portals.
  static String nicDate(String rawDate) =>
      DateFormatUtils.displayDdMmYyyy(rawDate);

  /// Truncates a string to NIC schema max length.
  static String cap(String text, int maxLen) =>
      text.length <= maxLen ? text : text.substring(0, maxLen);

  /// Computes per-line taxes strictly on each line's own `amountPaise` (`TotAmt =
  /// AssAmt = Qty × UnitPrice`). When `FWD + FRT > 0`, returns the extra
  /// taxable charge amount so callers emit a separate compliant charge line
  /// (fixing the `AssAmt` vs `TotAmt` mismatch bug in NIC v1.1).
  static ({List<NicLineTax> lines, int chargePaise, NicLineTax? chargeLine})
  allocateLineTaxesWithCharge({
    required InvoiceRecord invoice,
    required List<InvoiceItemRecord> items,
  }) {
    if (items.isEmpty) {
      return (
        lines: const <NicLineTax>[],
        chargePaise: 0,
        chargeLine: null,
      );
    }
    final int chargePaise = invoice.fwdTotalPaise + invoice.frtPaise;
    final int n = items.length;
    final List<int> baseWeights = items
        .map((InvoiceItemRecord it) => it.amountPaise)
        .toList(growable: false);

    // Every goods line keeps AssAmt == TotAmt == item.amountPaise.
    final int effectiveCharge =
        (chargePaise > 0 && invoice.grossPaise + chargePaise == invoice.taxablePaise)
        ? chargePaise
        : 0;

    final List<int> taxWeights = <int>[
      for (int i = 0; i < n; i++)
        baseWeights[i] * (items[i].gstBps ?? invoice.gstBps),
      if (effectiveCharge > 0) effectiveCharge * invoice.gstBps,
    ];

    final List<int> cgstShares = _allocate(invoice.cgstPaise, taxWeights);
    final List<int> sgstShares = _allocate(invoice.sgstPaise, taxWeights);
    final List<int> igstShares = _allocate(invoice.igstPaise, taxWeights);

    final List<NicLineTax> goodsLines = List<NicLineTax>.generate(
      n,
      (int i) => NicLineTax(
        item: items[i],
        gstBps: items[i].gstBps ?? invoice.gstBps,
        taxablePaise: items[i].amountPaise,
        cgstPaise: cgstShares[i],
        sgstPaise: sgstShares[i],
        igstPaise: igstShares[i],
      ),
    );

    NicLineTax? chargeLine;
    if (effectiveCharge > 0) {
      final int ci = n;
      final InvoiceItemRecord synthItem = InvoiceItemRecord(
        id: 'charge_${invoice.id}',
        updatedAtUtc: invoice.updatedAtUtc,
        syncVersion: invoice.syncVersion,
        originDeviceId: invoice.originDeviceId,
        invoiceId: invoice.id,
        slNo: n + 1,
        description: invoice.fwdTotalPaise > 0 && invoice.frtPaise > 0
            ? 'Forwarding & Freight Charges'
            : (invoice.fwdTotalPaise > 0
                  ? 'Forwarding Charges'
                  : 'Freight Charges'),
        hsnCode: '996511', // SAC for Goods Transport / Forwarding Services
        qtyDecimal: '1',
        unit: 'OTH',
        ratePaise: effectiveCharge,
        amountPaise: effectiveCharge,
        gstBps: invoice.gstBps,
      );
      chargeLine = NicLineTax(
        item: synthItem,
        gstBps: invoice.gstBps,
        taxablePaise: effectiveCharge,
        cgstPaise: cgstShares[ci],
        sgstPaise: sgstShares[ci],
        igstPaise: igstShares[ci],
        isService: true,
      );
    }

    return (
      lines: goodsLines,
      chargePaise: effectiveCharge,
      chargeLine: chargeLine,
    );
  }

  /// Convenience wrapper returning all lines (goods + optional charge line)
  /// with exact integer-paise taxes.
  static List<NicLineTax> allocateLineTaxes({
    required InvoiceRecord invoice,
    required List<InvoiceItemRecord> items,
  }) {
    final res = allocateLineTaxesWithCharge(invoice: invoice, items: items);
    return <NicLineTax>[
      ...res.lines,
      ?res.chargeLine,
    ];
  }

  static List<int> _allocate(int totalTarget, List<int> weights) {
    final int n = weights.length;
    final int totalWeight = weights.fold<int>(0, (int s, int v) => s + v);
    if (n == 1 || totalWeight == 0) {
      return List<int>.generate(n, (int i) => i == n - 1 ? totalTarget : 0);
    }
    final BigInt targetBig = BigInt.from(totalTarget);
    final BigInt weightBig = BigInt.from(totalWeight);
    int allocated = 0;
    return List<int>.generate(n, (int i) {
      if (i == n - 1) {
        return totalTarget - allocated;
      }
      final int share =
          ((targetBig * BigInt.from(weights[i])) ~/ weightBig).toInt();
      allocated += share;
      return share;
    });
  }
}

/// Marker wrapping an exact pre-formatted decimal literal for JSON output.
final class ExactJsonNumber {
  const ExactJsonNumber(this.literal);

  final String literal;
}

/// Exact integer-paise line tax breakdown for NIC portal export.
final class NicLineTax {
  const NicLineTax({
    required this.item,
    required this.gstBps,
    required this.taxablePaise,
    required this.cgstPaise,
    required this.sgstPaise,
    required this.igstPaise,
    this.isService = false,
  });

  final InvoiceItemRecord item;
  final int gstBps;
  final int taxablePaise;
  final int cgstPaise;
  final int sgstPaise;
  final int igstPaise;
  final bool isService;
}
