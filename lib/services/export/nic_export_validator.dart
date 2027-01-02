import 'dart:convert';

import '../../core/utils/date_format_utils.dart';
import '../../data/models/invoice_record.dart';
import 'einvoice_json_export_service.dart';
import 'nic_json_helpers.dart';

/// Result returned by [NicExportValidator] before saving a NIC bulk JSON file.
final class NicValidationResult {
  /// Creates a [NicValidationResult].
  const NicValidationResult({
    this.errors = const <String>[],
    this.warnings = const <String>[],
  });

  /// Blocking schema violations (must fix before uploading to NIC portal).
  final List<String> errors;

  /// Non-blocking advisories (e.g., optional Buyer PIN missing).
  final List<String> warnings;

  /// Whether no blocking validation errors were detected.
  bool get isValid => errors.isEmpty;
}

/// Optional transport details checked when validating e-Way Bill exports.
final class EwayTransportContext {
  /// Creates an [EwayTransportContext].
  const EwayTransportContext({
    this.docType = 'INV',
    this.transMode = 1,
    this.transId = '',
    this.vehicleNo = '',
    this.vehicleType = 'R',
    this.transDocNo = '',
    this.transDocDate = '',
    this.transDistance = 0,
  });

  /// Document type code (`'INV'`, `'CRN'`, or `'DBN'`).
  final String docType;

  /// Transport mode (`1` = Road, `2` = Rail, `3` = Air, `4` = Ship).
  final int transMode;

  /// Optional transporter GSTIN/ID for Part-A-only generation.
  final String transId;

  /// Vehicle registration number for road transport.
  final String vehicleNo;

  /// Vehicle type code (`'R'` Regular, `'O'` ODC).
  final String vehicleType;

  /// Transport document number (LR / RR / AWB / BOL).
  final String transDocNo;

  /// Transport document date (`DD/MM/YYYY`).
  final String transDocDate;

  /// Approximate transport distance in kilometers.
  final int transDistance;
}

/// Pre-export validator enforcing official **NIC e-Invoice v1.1** and **e-Way
/// Bill v1.0.0621** rules before generating JSON files.
abstract final class NicExportValidator {
  /// Maximum line items permitted per NIC e-Invoice.
  static const int maxItemsPerInvoice = 1000;

  /// Maximum bulk JSON payload size in bytes (2 MB).
  static const int maxJsonBytes = 2 * 1024 * 1024;

  /// Maximum allowed e-Way Bill transport distance in kilometers.
  static const int maxEwbDistanceKm = 4000;

  /// Maximum allowed distance when origin and destination share a PIN code.
  static const int maxSamePinDistanceKm = 100;

  /// Validates [bundles] against NIC e-Invoice (and optional e-Way Bill) rules.
  static NicValidationResult validate({
    required List<InvoiceExportBundle> bundles,
    required String exportedJson,
    bool forEwayBill = false,
    EwayTransportContext? ewbContext,
    DateTime? today,
  }) {
    final List<String> errors = <String>[];
    final List<String> warnings = <String>[];
    final DateTime now = today ?? DateTime.now();
    final DateTime todayDate = DateTime(now.year, now.month, now.day);

    final int byteLen = utf8.encode(exportedJson).length;
    if (byteLen > maxJsonBytes) {
      errors.add(
        'Exported JSON exceeds 2 MB limit (${(byteLen / (1024 * 1024)).toStringAsFixed(2)} MB). Split into smaller batches.',
      );
    }

    for (final InvoiceExportBundle bundle in bundles) {
      final InvoiceRecord inv = bundle.invoice;
      final String label = inv.invNo;

      // DocDtls.No regex check.
      final String normNo = NicJsonHelpers.normalizeDocNo(inv.invNo);
      if (!NicJsonHelpers.docNoRegex.hasMatch(normNo)) {
        errors.add(
          '[$label] Invoice No. "$normNo" must match ^([A-Z1-9][A-Z0-9/-]{0,15})\$ (no leading 0, /, or -).',
        );
      } else if (normNo != inv.invNo.trim().toUpperCase()) {
        warnings.add(
          '[$label] Invoice No. was normalized to "$normNo" for NIC DocDtls.No.',
        );
      }

      // Doc Date <= today.
      final DateTime? parsedDate = DateFormatUtils.tryParseDate(inv.invDate);
      if (parsedDate == null) {
        errors.add('[$label] Invalid invoice date "${inv.invDate}".');
      } else {
        final DateTime invDay = DateTime(
          parsedDate.year,
          parsedDate.month,
          parsedDate.day,
        );
        if (invDay.isAfter(todayDate)) {
          errors.add(
            '[$label] Invoice date ${DateFormatUtils.displayDdMmYyyy(inv.invDate)} cannot be in the future.',
          );
        }
      }

      // Item count limit.
      if (bundle.items.isEmpty) {
        errors.add('[$label] Invoice has no line items.');
      } else if (bundle.items.length > maxItemsPerInvoice) {
        errors.add(
          '[$label] Too many items (${bundle.items.length}); NIC limit is $maxItemsPerInvoice per invoice.',
        );
      }

      // Seller / Buyer / Ship checks.
      final Map<String, Object?> seller = NicJsonHelpers.decodeSnapshot(
        inv.sellerSnapshotJson,
      );
      final Map<String, Object?> buyer = NicJsonHelpers.decodeSnapshot(
        inv.receiverSnapshotJson,
      );
      final Map<String, Object?> ship = NicJsonHelpers.decodeSnapshot(
        inv.consigneeSnapshotJson,
      );

      _checkParty(label, 'Seller', seller, pinRequired: true, errors: errors, warnings: warnings);
      _checkParty(label, 'Buyer', buyer, pinRequired: false, errors: errors, warnings: warnings);
      _checkParty(label, 'Ship-To', ship, pinRequired: true, errors: errors, warnings: warnings);

      // Line-level HSN & minLength: 3 checks.
      for (final NicLineTax lt in NicJsonHelpers.allocateLineTaxes(
        invoice: inv,
        items: bundle.items,
      )) {
        final String desc = lt.item.description.trim();
        if (desc.length < 3) {
          errors.add('[$label] Line ${lt.item.slNo} description must be at least 3 characters.');
        }
        final String unit = lt.isService
            ? 'OTH'
            : NicJsonHelpers.normalizeUqc(lt.item.unit);
        if (unit.length < 3) {
          errors.add('[$label] Line ${lt.item.slNo} unit "$unit" must be at least 3 characters.');
        }
        final String hsn = lt.item.hsnCode.trim();
        final bool hsnDigitsOnly = RegExp(r'^\d+$').hasMatch(hsn);
        final bool hsnOk = lt.isService
            ? (hsnDigitsOnly && (hsn.length == 4 || hsn.length == 5 || hsn.length == 6))
            : (hsnDigitsOnly && (hsn.length == 4 || hsn.length == 6 || hsn.length == 8));
        if (!hsnOk) {
          errors.add(
            '[$label] Line ${lt.item.slNo} HSN/SAC "$hsn" must be ${lt.isService ? "4, 5, or 6" : "4, 6, or 8"} digits.',
          );
        }
      }

      // e-Way Bill specific checks (GePP / NIC v1.0.0621).
      if (forEwayBill) {
        final EwayTransportContext ctx =
            ewbContext ??
            EwayTransportContext(
              vehicleNo: inv.vehicleNo,
              transDocNo: inv.challanNo,
              transDocDate: inv.challanDate,
            );
        if (ctx.docType.toUpperCase() != 'INV') {
          errors.add(
            '[$label] e-Way Bill bulk export supports Invoices (INV) only — not ${ctx.docType}.',
          );
        }
        final bool isPartAOnly =
            ctx.transId.trim().isNotEmpty &&
            ctx.vehicleNo.trim().isEmpty &&
            ctx.transDocNo.trim().isEmpty;
        if (!isPartAOnly) {
          if (ctx.transMode == 1) {
            if (ctx.vehicleNo.trim().isEmpty || ctx.vehicleType.trim().isEmpty) {
              errors.add(
                '[$label] Road e-Way Bill requires Vehicle No. and Vehicle Type (or TransId-only for Part-A).',
              );
            }
          } else if (ctx.transMode == 2 || ctx.transMode == 3 || ctx.transMode == 4) {
            if (ctx.transDocNo.trim().isEmpty || ctx.transDocDate.trim().isEmpty) {
              errors.add(
                '[$label] Rail/Air/Ship e-Way Bill requires Transport Doc No. and Doc Date.',
              );
            }
          }
        }
        final int? fromPin = NicJsonHelpers.extractValidPin(seller);
        final int? toPin = NicJsonHelpers.extractValidPin(ship);
        if (ctx.transDistance < 0 || ctx.transDistance > maxEwbDistanceKm) {
          errors.add(
            '[$label] Transport distance (${ctx.transDistance} km) must be between 0 and $maxEwbDistanceKm km.',
          );
        } else if (fromPin != null &&
            toPin != null &&
            fromPin == toPin &&
            ctx.transDistance > maxSamePinDistanceKm) {
          errors.add(
            '[$label] Same PIN code ($fromPin) allows distance 0–$maxSamePinDistanceKm km (got ${ctx.transDistance} km).',
          );
        }
      }
    }

    return NicValidationResult(errors: errors, warnings: warnings);
  }

  static void _checkParty(
    String invLabel,
    String role,
    Map<String, Object?> snap, {
    required bool pinRequired,
    required List<String> errors,
    required List<String> warnings,
  }) {
    final String name = NicJsonHelpers.snapStr(snap, 'name');
    if (name.length < 3) {
      errors.add('[$invLabel] $role Legal Name must be at least 3 characters.');
    }
    final (String addr1, String? _) = NicJsonHelpers.splitAddr(
      NicJsonHelpers.snapStr(snap, 'address'),
    );
    if (addr1.length < 3) {
      errors.add('[$invLabel] $role Address (Addr1) must be at least 3 characters.');
    }
    final String loc = NicJsonHelpers.extractLocation(snap);
    if (loc.length < 3) {
      errors.add('[$invLabel] $role Location (Loc) must be at least 3 characters.');
    }
    final String gstin = NicJsonHelpers.snapStr(snap, 'gstin');
    final String stcd = NicJsonHelpers.snapStr(snap, 'state_code');
    if (stcd != '96' && gstin.length >= 2 && stcd.length == 2) {
      if (gstin.substring(0, 2) != stcd) {
        errors.add(
          '[$invLabel] $role GSTIN prefix (${gstin.substring(0, 2)}) does not match State Code ($stcd).',
        );
      }
    }
    final int? pin = NicJsonHelpers.extractValidPin(snap);
    if (pin == null) {
      if (pinRequired) {
        errors.add(
          '[$invLabel] $role PIN code is missing or invalid (must be 100000..999999).',
        );
      } else {
        warnings.add(
          '[$invLabel] Optional $role PIN code missing — omitted from JSON.',
        );
      }
    }
  }
}
