import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/utils/gst_calculator.dart';
import 'package:gst_billing_suite/core/utils/indian_currency.dart';
import 'package:gst_billing_suite/core/utils/indian_words.dart';

void main() {
  group('GstCalculator', () {
    test('Golden Invoice Math Fixture passes verbatim', () {
      final GstCalculationResult result = GstCalculator.calculate(
        GstCalculationInput(
          lines: <GstLineInput>[
            GstLineInput(
              quantity: Decimal.parse('1950'),
              ratePaise: 9000, // 90.00
            ),
          ],
          sellerStateCode: '19', // WB
          placeOfSupplyStateCode: '10', // Bihar
          gstBps: 1800, // 18%
          fwdMode: FwdMode.perUnit,
          fwdRatePaise: 450, // 4.50 per unit
          frtPaise: 0,
        ),
      );

      expect(result.autoTaxType, TaxType.igst);
      expect(result.effectiveTaxType, TaxType.igst);
      expect(result.lineAmountsPaise, <int>[17550000]);
      expect(result.grossPaise, 17550000);
      expect(IndianCurrency.formatPaise(result.grossPaise), '1,75,500.00');

      expect(result.fwdTotalPaise, 877500);
      expect(IndianCurrency.formatPaise(result.fwdTotalPaise), '8,775.00');

      expect(result.frtPaise, 0);
      expect(result.taxablePaise, 18427500);
      expect(IndianCurrency.formatPaise(result.taxablePaise), '1,84,275.00');

      expect(result.cgstPaise, 0);
      expect(result.sgstPaise, 0);
      expect(result.igstPaise, 3316950);
      expect(result.totalTaxPaise, 3316950);
      expect(IndianCurrency.formatPaise(result.igstPaise), '33,169.50');

      expect(result.netPaise, 21744450);
      expect(IndianCurrency.formatPaise(result.netPaise), '2,17,444.50');

      expect(
        IndianWords.formatQuantityWords(Decimal.parse('1950'), 'NOS'),
        'One Thousand Nine Hundred Fifty Nos only',
      );
      expect(IndianWords.formatRateWords(9000), 'Rupees Ninety Only.');
      expect(
        IndianWords.formatCurrencyWords(result.netPaise),
        'Two Lakh Seventeen Thousand Four Hundred Forty Four And Paise Fifty Only.',
      );
    });

    test('auto-selects CGST+SGST for intra-state and splits odd paise safely', () {
      final GstCalculationResult result = GstCalculator.calculate(
        GstCalculationInput(
          lines: <GstLineInput>[
            GstLineInput(
              quantity: Decimal.parse('1'),
              ratePaise: 10005, // 100.05
            ),
          ],
          sellerStateCode: '19',
          placeOfSupplyStateCode: '19',
          gstBps: 500, // 5% -> 500.25 -> 500; test odd with 10010 * 5% = 500.5 -> 501
          fwdMode: FwdMode.flat,
          fwdRatePaise: 5, // taxable = 10010
          frtPaise: 0,
        ),
      );

      expect(result.autoTaxType, TaxType.cgstSgst);
      expect(result.taxablePaise, 10010);
      expect(result.totalTaxPaise, 501);
      expect(result.cgstPaise, 250);
      expect(result.sgstPaise, 251);
      expect(result.igstPaise, 0);
      expect(result.netPaise, 10511);
    });

    test('supports manual tax type override and multi-line fractional qty', () {
      final GstCalculationResult result = GstCalculator.calculate(
        GstCalculationInput(
          lines: <GstLineInput>[
            GstLineInput(quantity: Decimal.parse('2.5'), ratePaise: 1000),
            GstLineInput(quantity: Decimal.parse('1.5'), ratePaise: 2000),
          ],
          sellerStateCode: '19',
          placeOfSupplyStateCode: '10',
          gstBps: 1800,
          fwdMode: FwdMode.flat,
          fwdRatePaise: 500,
          frtPaise: 1000,
          taxTypeOverride: TaxType.cgstSgst,
        ),
      );

      expect(result.autoTaxType, TaxType.igst);
      expect(result.effectiveTaxType, TaxType.cgstSgst);
      expect(result.lineAmountsPaise, <int>[2500, 3000]);
      expect(result.totalQuantity, Decimal.parse('4'));
      expect(result.grossPaise, 5500);
      expect(result.taxablePaise, 7000);
      expect(result.cgstPaise, 630);
      expect(result.sgstPaise, 630);
      expect(result.igstPaise, 0);
      expect(result.netPaise, 8260);
    });

    test('validates negative inputs and out-of-range gstBps', () {
      expect(
        () => GstLineInput(quantity: Decimal.parse('-1'), ratePaise: 100),
        throwsArgumentError,
      );
      expect(
        () => GstLineInput(quantity: Decimal.one, ratePaise: -1),
        throwsArgumentError,
      );
      expect(
        () => GstCalculationInput(
          lines: const <GstLineInput>[],
          sellerStateCode: '19',
          placeOfSupplyStateCode: '19',
          gstBps: 10001,
        ),
        throwsArgumentError,
      );
      expect(
        () => GstCalculationInput(
          lines: const <GstLineInput>[],
          sellerStateCode: '19',
          placeOfSupplyStateCode: '19',
          gstBps: 1800,
          fwdRatePaise: -1,
        ),
        throwsArgumentError,
      );
      expect(
        () => GstCalculationInput(
          lines: const <GstLineInput>[],
          sellerStateCode: '19',
          placeOfSupplyStateCode: '19',
          gstBps: 1800,
          frtPaise: -1,
        ),
        throwsArgumentError,
      );
    });

    test('computes mixed per-line GST rates (12% + 18%) in exact paise', () {
      final GstCalculationResult result = GstCalculator.calculate(
        GstCalculationInput(
          lines: <GstLineInput>[
            GstLineInput(
              quantity: Decimal.fromInt(10),
              ratePaise: 10000, // 1,000.00 @ 12%
              gstBps: 1200,
            ),
            GstLineInput(
              quantity: Decimal.fromInt(10),
              ratePaise: 20000, // 2,000.00 @ 18%
              gstBps: 1800,
            ),
          ],
          sellerStateCode: '19',
          placeOfSupplyStateCode: '19',
          gstBps: 1800,
        ),
      );
      expect(result.grossPaise, 300000);
      expect(result.taxablePaise, 300000);
      // 12% of 1000 = 120.00; 18% of 2000 = 360.00 -> total tax 480.00 (240+240)
      expect(result.cgstPaise, 24000);
      expect(result.sgstPaise, 24000);
      expect(result.netPaise, 348000);
    });
  });
}
