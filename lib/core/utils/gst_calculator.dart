import 'package:decimal/decimal.dart';

import 'indian_currency.dart';

/// Forwarding (FWD) charge calculation mode.
enum FwdMode {
  /// Multiplies [GstCalculationInput.fwdRatePaise] by total line quantity.
  perUnit,

  /// Applies [GstCalculationInput.fwdRatePaise] once as a flat amount.
  flat,
}

/// GST tax split mode.
enum TaxType {
  /// Inter-state supply: single integrated tax.
  igst,

  /// Intra-state supply: split equally into CGST and SGST.
  cgstSgst,
}

/// Single invoice line item input for GST calculations.
final class GstLineInput {
  /// Creates a [GstLineInput].
  ///
  /// Throws [ArgumentError] if [quantity], [ratePaise], or [gstBps] is invalid.
  GstLineInput({
    required this.quantity,
    required this.ratePaise,
    this.gstBps,
  }) {
    if (quantity < Decimal.zero) {
      throw ArgumentError.value(
        quantity,
        'quantity',
        'Quantity cannot be negative.',
      );
    }
    if (ratePaise < 0) {
      throw ArgumentError.value(
        ratePaise,
        'ratePaise',
        'Rate cannot be negative.',
      );
    }
    if (gstBps != null && (gstBps! < 0 || gstBps! > 10000)) {
      throw ArgumentError.value(
        gstBps,
        'gstBps',
        'Line GST rate in basis points must be between 0 and 10000.',
      );
    }
  }

  /// Item quantity as an exact [Decimal] (e.g., `1950` or `12.50`).
  final Decimal quantity;

  /// Unit rate in integer paise (e.g., `9000` for `Rs. 90.00`).
  final int ratePaise;

  /// Optional per-line GST rate in basis points (inherits invoice default if `null`).
  final int? gstBps;
}

/// Complete invoice input passed to [GstCalculator.calculate].
final class GstCalculationInput {
  /// Creates a [GstCalculationInput].
  GstCalculationInput({
    required this.lines,
    required this.sellerStateCode,
    required this.placeOfSupplyStateCode,
    required this.gstBps,
    this.fwdMode = FwdMode.perUnit,
    this.fwdRatePaise = 0,
    this.frtPaise = 0,
    this.taxTypeOverride,
  }) {
    if (gstBps < 0 || gstBps > 10000) {
      throw ArgumentError.value(
        gstBps,
        'gstBps',
        'GST rate in basis points must be between 0 and 10000.',
      );
    }
    if (fwdRatePaise < 0) {
      throw ArgumentError.value(
        fwdRatePaise,
        'fwdRatePaise',
        'FWD rate/amount cannot be negative.',
      );
    }
    if (frtPaise < 0) {
      throw ArgumentError.value(
        frtPaise,
        'frtPaise',
        'FRT charge cannot be negative.',
      );
    }
  }

  /// Line items belonging to the invoice.
  final List<GstLineInput> lines;

  /// Two-digit GST state code of the seller company.
  final String sellerStateCode;

  /// Two-digit GST state code of the place of supply / consignee.
  final String placeOfSupplyStateCode;

  /// GST rate in basis points (e.g., `1800` = `18%`, `500` = `5%`).
  final int gstBps;

  /// Whether forwarding charges are calculated per unit or flat.
  final FwdMode fwdMode;

  /// Forwarding rate (when [FwdMode.perUnit]) or total amount ([FwdMode.flat])
  /// in integer paise.
  final int fwdRatePaise;

  /// Freight (FRT) charge in integer paise.
  final int frtPaise;

  /// Optional manual override for [TaxType]; when `null`, determined by state
  /// code comparison.
  final TaxType? taxTypeOverride;
}

/// Exact calculated totals and tax breakdown in integer paise.
final class GstCalculationResult {
  /// Creates a [GstCalculationResult].
  const GstCalculationResult({
    required this.lineAmountsPaise,
    required this.totalQuantity,
    required this.grossPaise,
    required this.fwdTotalPaise,
    required this.frtPaise,
    required this.taxablePaise,
    required this.autoTaxType,
    required this.effectiveTaxType,
    required this.gstBps,
    required this.cgstPaise,
    required this.sgstPaise,
    required this.igstPaise,
    required this.netPaise,
  });

  /// Calculated line amounts in integer paise, matching input order.
  final List<int> lineAmountsPaise;

  /// Sum of all line quantities.
  final Decimal totalQuantity;

  /// Sum of all [lineAmountsPaise].
  final int grossPaise;

  /// Calculated forwarding total in integer paise.
  final int fwdTotalPaise;

  /// Freight total in integer paise.
  final int frtPaise;

  /// Taxable value (`grossPaise + fwdTotalPaise + frtPaise`).
  final int taxablePaise;

  /// Auto-detected tax type derived from seller vs place-of-supply state code.
  final TaxType autoTaxType;

  /// Active tax type after applying any manual override.
  final TaxType effectiveTaxType;

  /// GST rate applied in basis points.
  final int gstBps;

  /// Central GST in integer paise.
  final int cgstPaise;

  /// State GST in integer paise.
  final int sgstPaise;

  /// Integrated GST in integer paise.
  final int igstPaise;

  /// Final payable amount (`taxablePaise + cgstPaise + sgstPaise + igstPaise`).
  final int netPaise;

  /// Combined tax amount in integer paise.
  int get totalTaxPaise => cgstPaise + sgstPaise + igstPaise;
}

/// Exact integer-paise / [Decimal] GST invoice calculator (zero floating-point).
abstract final class GstCalculator {
  static final BigInt _bpsDenominator = BigInt.from(10000);

  /// Calculates line amounts, FWD, FRT, taxable total, tax split, and net total.
  static GstCalculationResult calculate(GstCalculationInput input) {
    final List<int> lineAmounts = <int>[];
    Decimal totalQty = Decimal.zero;
    int grossPaise = 0;

    for (final GstLineInput line in input.lines) {
      final int lineAmount = IndianCurrency.roundDecimalHalfUp(
        line.quantity * Decimal.fromInt(line.ratePaise),
      );
      lineAmounts.add(lineAmount);
      totalQty += line.quantity;
      grossPaise += lineAmount;
    }

    final int fwdTotalPaise = switch (input.fwdMode) {
      FwdMode.perUnit => IndianCurrency.roundDecimalHalfUp(
        totalQty * Decimal.fromInt(input.fwdRatePaise),
      ),
      FwdMode.flat => input.fwdRatePaise,
    };

    final int taxablePaise = grossPaise + fwdTotalPaise + input.frtPaise;

    final TaxType autoTaxType =
        input.sellerStateCode.trim() == input.placeOfSupplyStateCode.trim()
        ? TaxType.cgstSgst
        : TaxType.igst;
    final TaxType effectiveTaxType = input.taxTypeOverride ?? autoTaxType;

    final bool hasMixedRates = input.lines.any(
      (GstLineInput line) => line.gstBps != null && line.gstBps != input.gstBps,
    );

    final int totalTaxPaise;
    if (!hasMixedRates || input.lines.isEmpty || grossPaise == 0) {
      totalTaxPaise = IndianCurrency.roundRatioHalfUp(
        BigInt.from(taxablePaise) * BigInt.from(input.gstBps),
        _bpsDenominator,
      );
    } else {
      // Allocate FWD + FRT proportionally across lines (exact BigInt integer
      // paise, last line absorbs remainder) and sum each line's tax at its
      // own GST rate.
      final BigInt taxableBig = BigInt.from(taxablePaise);
      final BigInt grossBig = BigInt.from(grossPaise);
      int allocatedTaxable = 0;
      int taxSum = 0;
      for (int i = 0; i < input.lines.length; i++) {
        final int lineTaxable;
        if (i == input.lines.length - 1) {
          lineTaxable = taxablePaise - allocatedTaxable;
        } else {
          lineTaxable =
              ((taxableBig * BigInt.from(lineAmounts[i])) ~/ grossBig).toInt();
          allocatedTaxable += lineTaxable;
        }
        final int lineRateBps = input.lines[i].gstBps ?? input.gstBps;
        taxSum += IndianCurrency.roundRatioHalfUp(
          BigInt.from(lineTaxable) * BigInt.from(lineRateBps),
          _bpsDenominator,
        );
      }
      totalTaxPaise = taxSum;
    }

    final (int cgstPaise, int sgstPaise, int igstPaise) = switch (
      effectiveTaxType
    ) {
      TaxType.igst => (0, 0, totalTaxPaise),
      TaxType.cgstSgst => (
        totalTaxPaise ~/ 2,
        totalTaxPaise - (totalTaxPaise ~/ 2),
        0,
      ),
    };

    final int netPaise = taxablePaise + cgstPaise + sgstPaise + igstPaise;

    return GstCalculationResult(
      lineAmountsPaise: List<int>.unmodifiable(lineAmounts),
      totalQuantity: totalQty,
      grossPaise: grossPaise,
      fwdTotalPaise: fwdTotalPaise,
      frtPaise: input.frtPaise,
      taxablePaise: taxablePaise,
      autoTaxType: autoTaxType,
      effectiveTaxType: effectiveTaxType,
      gstBps: input.gstBps,
      cgstPaise: cgstPaise,
      sgstPaise: sgstPaise,
      igstPaise: igstPaise,
      netPaise: netPaise,
    );
  }
}
