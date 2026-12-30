import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_billing_suite/core/utils/gst_calculator.dart';
import 'package:gst_billing_suite/data/models/invoice_record.dart';
import 'package:gst_billing_suite/services/export/einvoice_json_export_service.dart';
import 'package:gst_billing_suite/services/export/eway_bill_json_export_service.dart';

void main() {
  InvoiceExportBundle sampleBundle({bool igst = false}) {
    final GstCalculationResult calc = GstCalculator.calculate(
      GstCalculationInput(
        lines: <GstLineInput>[
          GstLineInput(
            quantity: Decimal.fromInt(50),
            ratePaise: 12000, // 6,000.00 @ 12%
            gstBps: 1200,
          ),
          GstLineInput(
            quantity: Decimal.fromInt(100),
            ratePaise: 9600, // 9,600.00 @ 18%
            gstBps: 1800,
          ),
        ],
        sellerStateCode: '19',
        placeOfSupplyStateCode: igst ? '10' : '19',
        gstBps: 1800,
        fwdMode: FwdMode.flat,
        fwdRatePaise: 50000,
        frtPaise: 100000,
      ),
    );
    final InvoiceRecord inv = InvoiceRecord(
      id: 'inv-nic',
      updatedAtUtc: 1,
      syncVersion: 1,
      originDeviceId: 'dev-1',
      companyId: 'co-1',
      invNo: 'BPE/ER/26-27/41',
      invDate: '30/12/2026',
      challanNo: 'BPE/ER/26-27/41',
      challanDate: '30/12/2026',
      vehicleNo: 'wb 11 ab 1234',
      supplyDt: '30/12/2026',
      placeOfSupply: igst ? '10' : '19',
      receiverId: 'r1',
      receiverSnapshotJson: jsonEncode(<String, Object?>{
        'name': 'Buyer Corp',
        'address': 'Fairlie Place, Kolkata - 700001',
        'state_name': 'West Bengal',
        'state_code': '19',
        'gstin': '19BHKPS0121C1ZN',
      }),
      consigneeId: 'c1',
      consigneeSnapshotJson: jsonEncode(<String, Object?>{
        'name': 'Ship Depot',
        'address': igst ? 'Patna - 800001' : 'Howrah - 711204',
        'state_name': igst ? 'Bihar' : 'West Bengal',
        'state_code': igst ? '10' : '19',
        'gstin': igst ? '10BHKPS0121C1Z8' : '19BHKPS0121C1ZN',
      }),
      sellerSnapshotJson: jsonEncode(<String, Object?>{
        'name': 'Bharat Precision',
        'address': '12 Estate, Howrah - 711105',
        'state_name': 'West Bengal',
        'state_code': '19',
        'gstin': '19BWDPD5821L1ZE',
      }),
      grossPaise: calc.grossPaise,
      fwdMode: 'FLAT',
      fwdRatePaise: 50000,
      fwdTotalPaise: calc.fwdTotalPaise,
      frtPaise: calc.frtPaise,
      taxablePaise: calc.taxablePaise,
      taxType: igst ? 'IGST' : 'CGST_SGST',
      gstBps: calc.gstBps,
      cgstPaise: calc.cgstPaise,
      sgstPaise: calc.sgstPaise,
      igstPaise: calc.igstPaise,
      netPaise: calc.netPaise,
      dispatchedThrough: 'VRL Logistics',
      destination: igst ? 'Patna' : 'Liluah',
      status: InvoiceStatus.draft,
    );
    return InvoiceExportBundle(
      invoice: inv,
      items: <InvoiceItemRecord>[
        InvoiceItemRecord(
          id: 'i1',
          updatedAtUtc: 1,
          syncVersion: 1,
          originDeviceId: 'dev-1',
          invoiceId: 'inv-nic',
          slNo: 1,
          description: 'Gasket Sheet',
          hsnCode: '6815',
          qtyDecimal: '50',
          unit: 'NOS',
          ratePaise: 12000,
          amountPaise: calc.lineAmountsPaise[0],
          gstBps: 1200,
        ),
        InvoiceItemRecord(
          id: 'i2',
          updatedAtUtc: 1,
          syncVersion: 1,
          originDeviceId: 'dev-1',
          invoiceId: 'inv-nic',
          slNo: 2,
          description: 'MIG Wire',
          hsnCode: '7229',
          qtyDecimal: '100',
          unit: 'KGS',
          ratePaise: 9600,
          amountPaise: calc.lineAmountsPaise[1],
          gstBps: 1800,
        ),
      ],
    );
  }

  test('EinvoiceJsonExportService emits valid NIC v1.1 JSON with mixed GST rates', () {
    final String raw = EinvoiceJsonExportService.buildJson(
      <InvoiceExportBundle>[sampleBundle(igst: false)],
    );
    final List<Object?> decoded = jsonDecode(raw) as List<Object?>;
    expect(decoded, hasLength(1));
    final Map<String, Object?> doc = decoded.first as Map<String, Object?>;

    expect(doc['Version'], '1.1');
    final Map<String, Object?> docDtls = doc['DocDtls'] as Map<String, Object?>;
    expect(docDtls['No'], 'BPE/ER/26-27/41');
    expect(docDtls['Dt'], '30/12/2026');

    final Map<String, Object?> seller = doc['SellerDtls'] as Map<String, Object?>;
    expect(seller['Pin'], 711105);
    expect(seller['Stcd'], '19');

    final List<Object?> items = doc['ItemList'] as List<Object?>;
    // 2 goods lines + 1 compliant taxable service charge line for FWD+FRT.
    expect(items, hasLength(3));
    expect((items[0] as Map<String, Object?>)['GstRt'], 12);
    expect((items[1] as Map<String, Object?>)['GstRt'], 18);
    expect((items[2] as Map<String, Object?>)['IsServc'], 'Y');

    // Exact decimal JSON literal emitted (no string quotes around amounts).
    expect(raw, contains('"AssVal": 17100.00'));
    expect(raw, contains('"CgstVal": 1341.69'));
    expect(raw, contains('"TotInvVal": 19783.38'));
  });

  test('EwayBillJsonExportService emits valid NIC v1.0.0621 JSON for IGST supply', () {
    final String raw = EwayBillJsonExportService.buildJson(
      <InvoiceExportBundle>[sampleBundle(igst: true)],
    );
    final Map<String, Object?> decoded =
        jsonDecode(raw) as Map<String, Object?>;
    expect(decoded['version'], '1.0.0621');

    final List<Object?> bills = decoded['billLists'] as List<Object?>;
    expect(bills, hasLength(1));
    final Map<String, Object?> bill = bills.first as Map<String, Object?>;
    expect(bill['fromPincode'], 711105);
    expect(bill['toPincode'], 800001);
    expect(bill['toStateCode'], 10);
    expect(bill['toPlace'], 'Patna');
    expect(bill['transporterName'], 'VRL Logistics');
    expect(bill['vehicleNo'], 'WB11AB1234');
    expect(raw, contains('"totalValue": 17100.00'));
    expect(raw, contains('"igstValue": 2683.38'));
    final List<Object?> items = bill['itemList'] as List<Object?>;
    expect((items[0] as Map<String, Object?>)['igstRate'], 12);
    expect((items[1] as Map<String, Object?>)['igstRate'], 18);
  });
}
