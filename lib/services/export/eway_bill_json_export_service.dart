import '../../data/models/invoice_record.dart';
import 'einvoice_json_export_service.dart';
import 'nic_json_helpers.dart';

/// Exports VyaparVault invoices in the free **NIC e-Way Bill Bulk Upload JSON
/// schema (`version: "1.0.0621"`)** for offline upload at `ewaybillgst.gov.in`
/// (zero API cost, zero GSP subscription required).
abstract final class EwayBillJsonExportService {
  /// Builds the exact-decimal JSON string for one or more [bundles].
  static String buildJson(List<InvoiceExportBundle> bundles) {
    final Map<String, Object?> payload = <String, Object?>{
      'version': '1.0.0621',
      'billLists': bundles
          .map((InvoiceExportBundle b) => _buildBill(b.invoice, b.items))
          .toList(growable: false),
    };
    return NicJsonHelpers.encodeExactJson(payload);
  }

  static Map<String, Object?> _buildBill(
    InvoiceRecord inv,
    List<InvoiceItemRecord> items,
  ) {
    final Map<String, Object?> seller = NicJsonHelpers.decodeSnapshot(
      inv.sellerSnapshotJson,
    );
    final Map<String, Object?> ship = NicJsonHelpers.decodeSnapshot(
      inv.consigneeSnapshotJson,
    );
    final (String fAddr1, String? fAddr2) = NicJsonHelpers.splitAddr(
      NicJsonHelpers.snapStr(seller, 'address'),
    );
    final (String tAddr1, String? tAddr2) = NicJsonHelpers.splitAddr(
      NicJsonHelpers.snapStr(ship, 'address'),
    );
    final int fromState =
        int.tryParse(NicJsonHelpers.snapStr(seller, 'state_code')) ?? 0;
    final int toState =
        int.tryParse(NicJsonHelpers.snapStr(ship, 'state_code')) ?? 0;

    final String fromPlace = NicJsonHelpers.extractLocation(seller);
    final String toPlace = inv.destination.trim().length >= 3
        ? NicJsonHelpers.cap(inv.destination.trim(), 50)
        : NicJsonHelpers.extractLocation(ship);
    final int? fromPin = NicJsonHelpers.extractValidPin(seller);
    final int? toPin = NicJsonHelpers.extractValidPin(ship);

    final List<NicLineTax> lineTaxes = NicJsonHelpers.allocateLineTaxes(
      invoice: inv,
      items: items,
    );
    final bool isIgst = inv.taxType == 'IGST';

    final List<Map<String, Object?>> itemList = lineTaxes
        .map((NicLineTax lt) {
          final InvoiceItemRecord it = lt.item;
          final int hsnInt =
              int.tryParse(it.hsnCode.replaceAll(RegExp(r'\D'), '')) ?? 0;
          return <String, Object?>{
            'itemNo': it.slNo,
            'productName': NicJsonHelpers.cap(it.description.trim(), 100),
            'productDesc': NicJsonHelpers.cap(it.description.trim(), 100),
            'hsnCode': hsnInt,
            'quantity': NicJsonHelpers.decimalNumber(it.qtyDecimal),
            'qtyUnit': lt.isService
                ? 'OTH'
                : NicJsonHelpers.normalizeUqc(it.unit),
            'taxableAmount': NicJsonHelpers.paiseNumber(lt.taxablePaise),
            'sgstRate': isIgst
                ? NicJsonHelpers.gstRateNumber(0)
                : NicJsonHelpers.gstRateNumber(lt.gstBps ~/ 2),
            'cgstRate': isIgst
                ? NicJsonHelpers.gstRateNumber(0)
                : NicJsonHelpers.gstRateNumber(lt.gstBps ~/ 2),
            'igstRate': isIgst
                ? NicJsonHelpers.gstRateNumber(lt.gstBps)
                : NicJsonHelpers.gstRateNumber(0),
            'cessRate': NicJsonHelpers.gstRateNumber(0),
          };
        })
        .toList(growable: false);

    return <String, Object?>{
      'userGstin': NicJsonHelpers.snapStr(seller, 'gstin'),
      'supplyType': 'O',
      'subSupplyType': 1,
      'docType': 'INV',
      'docNo': NicJsonHelpers.normalizeDocNo(inv.invNo),
      'docDate': NicJsonHelpers.nicDate(inv.invDate),
      'transType': 1,
      'fromGstin': NicJsonHelpers.snapStr(seller, 'gstin'),
      'fromTrdName': NicJsonHelpers.cap(
        NicJsonHelpers.snapStr(seller, 'name'),
        100,
      ),
      'fromAddr1': fAddr1,
      'fromAddr2': ?fAddr2,
      'fromPlace': fromPlace,
      'fromPincode': ?fromPin,
      'fromStateCode': fromState,
      'actFromStateCode': fromState,
      'toGstin': NicJsonHelpers.snapStr(ship, 'gstin'),
      'toTrdName': NicJsonHelpers.cap(NicJsonHelpers.snapStr(ship, 'name'), 100),
      'toAddr1': tAddr1,
      'toAddr2': ?tAddr2,
      'toPlace': toPlace,
      'toPincode': ?toPin,
      'toStateCode': toState,
      'actToStateCode': toState,
      'totalValue': NicJsonHelpers.paiseNumber(inv.taxablePaise),
      'cgstValue': NicJsonHelpers.paiseNumber(inv.cgstPaise),
      'sgstValue': NicJsonHelpers.paiseNumber(inv.sgstPaise),
      'igstValue': NicJsonHelpers.paiseNumber(inv.igstPaise),
      'totInvValue': NicJsonHelpers.paiseNumber(inv.netPaise),
      'transMode': 1,
      'transDistance': 0,
      'transporterName': NicJsonHelpers.cap(inv.dispatchedThrough.trim(), 100),
      'vehicleNo': inv.vehicleNo.replaceAll(RegExp(r'\s+'), '').toUpperCase(),
      'vehicleType': 'R',
      'itemList': itemList,
    };
  }
}
