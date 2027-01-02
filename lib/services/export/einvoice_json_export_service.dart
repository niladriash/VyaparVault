import '../../data/models/invoice_record.dart';
import 'nic_json_helpers.dart';

/// Bundle pairing an invoice header with its line items for bulk NIC exports.
final class InvoiceExportBundle {
  /// Creates an [InvoiceExportBundle].
  const InvoiceExportBundle({required this.invoice, required this.items});

  /// Invoice header record to export.
  final InvoiceRecord invoice;

  /// Line items belonging to [invoice].
  final List<InvoiceItemRecord> items;
}

/// Exports VyaparVault invoices in the free **NIC GST e-Invoice JSON schema
/// (`Version: "1.1"`)** for offline bulk upload at `einvoice1.gst.gov.in`
/// (zero API cost, zero GSP subscription required).
///
/// Enforces all 5 NIC v1.1 schema rules:
/// 1. `TotAmt == Qty × UnitPrice` and `AssAmt == TotAmt` (FWD/FRT emitted as a
///    compliant taxable service charge line so totals match exactly).
/// 2. `DocDtls.No` uppercase, max 16 chars, matching `^([A-Z1-9][A-Z0-9/-]{0,15})$`.
/// 3. `Pin` strictly `100000..999999` (never `0`; optional `BuyerDtls.Pin` omitted).
/// 4. `minLength: 3` on `LglNm`, `Addr1`, `Addr2`, `Loc`, `PrdDesc`, `Unit` (no `'-'`).
/// 5. `Unit` normalized to official NIC UQC master codes (e.g., `KG` → `KGS`).
abstract final class EinvoiceJsonExportService {
  /// Builds the exact-decimal JSON string for one or more [bundles].
  static String buildJson(List<InvoiceExportBundle> bundles) {
    final List<Map<String, Object?>> docs = bundles
        .map((InvoiceExportBundle b) => _buildDocument(b.invoice, b.items))
        .toList(growable: false);
    return NicJsonHelpers.encodeExactJson(docs);
  }

  static Map<String, Object?> _buildDocument(
    InvoiceRecord inv,
    List<InvoiceItemRecord> items,
  ) {
    final Map<String, Object?> seller = NicJsonHelpers.decodeSnapshot(
      inv.sellerSnapshotJson,
    );
    final Map<String, Object?> buyer = NicJsonHelpers.decodeSnapshot(
      inv.receiverSnapshotJson,
    );
    final Map<String, Object?> ship = NicJsonHelpers.decodeSnapshot(
      inv.consigneeSnapshotJson,
    );
    final (String sAddr1, String? sAddr2) = NicJsonHelpers.splitAddr(
      NicJsonHelpers.snapStr(seller, 'address'),
    );
    final (String bAddr1, String? bAddr2) = NicJsonHelpers.splitAddr(
      NicJsonHelpers.snapStr(buyer, 'address'),
    );
    final (String dAddr1, String? dAddr2) = NicJsonHelpers.splitAddr(
      NicJsonHelpers.snapStr(ship, 'address'),
    );

    final int? sellerPin = NicJsonHelpers.extractValidPin(seller);
    final int? buyerPin = NicJsonHelpers.extractValidPin(buyer);
    final int? shipPin = NicJsonHelpers.extractValidPin(ship);

    final List<NicLineTax> allLines = NicJsonHelpers.allocateLineTaxes(
      invoice: inv,
      items: items,
    );
    final List<Map<String, Object?>> itemList = allLines
        .map((NicLineTax lt) {
          final InvoiceItemRecord it = lt.item;
          final int lineTotalPaise =
              lt.taxablePaise + lt.cgstPaise + lt.sgstPaise + lt.igstPaise;
          return <String, Object?>{
            'SlNo': it.slNo.toString(),
            'PrdDesc': NicJsonHelpers.cap(it.description.trim(), 300),
            'IsServc': lt.isService ? 'Y' : 'N',
            'HsnCd': it.hsnCode.trim(),
            'Qty': NicJsonHelpers.decimalNumber(it.qtyDecimal),
            'Unit': lt.isService
                ? 'OTH'
                : NicJsonHelpers.normalizeUqc(it.unit),
            'UnitPrice': NicJsonHelpers.paiseNumber(it.ratePaise),
            'TotAmt': NicJsonHelpers.paiseNumber(it.amountPaise),
            'AssAmt': NicJsonHelpers.paiseNumber(lt.taxablePaise),
            'GstRt': NicJsonHelpers.gstRateNumber(lt.gstBps),
            'IgstAmt': NicJsonHelpers.paiseNumber(lt.igstPaise),
            'CgstAmt': NicJsonHelpers.paiseNumber(lt.cgstPaise),
            'SgstAmt': NicJsonHelpers.paiseNumber(lt.sgstPaise),
            'TotItemVal': NicJsonHelpers.paiseNumber(lineTotalPaise),
          };
        })
        .toList(growable: false);

    return <String, Object?>{
      'Version': '1.1',
      'TranDtls': <String, Object?>{
        'TaxSch': 'GST',
        'SupTyp': 'B2B',
        'RegRev': 'N',
        'IgstOnIntra': 'N',
      },
      'DocDtls': <String, Object?>{
        'Typ': 'INV',
        'No': NicJsonHelpers.normalizeDocNo(inv.invNo),
        'Dt': NicJsonHelpers.nicDate(inv.invDate),
      },
      'SellerDtls': <String, Object?>{
        'Gstin': NicJsonHelpers.snapStr(seller, 'gstin'),
        'LglNm': NicJsonHelpers.cap(NicJsonHelpers.snapStr(seller, 'name'), 100),
        'Addr1': sAddr1,
        'Addr2': ?sAddr2,
        'Loc': NicJsonHelpers.extractLocation(seller),
        'Pin': ?sellerPin,
        'Stcd': NicJsonHelpers.snapStr(seller, 'state_code'),
      },
      'BuyerDtls': <String, Object?>{
        'Gstin': NicJsonHelpers.snapStr(buyer, 'gstin'),
        'LglNm': NicJsonHelpers.cap(NicJsonHelpers.snapStr(buyer, 'name'), 100),
        'Pos': inv.placeOfSupply,
        'Addr1': bAddr1,
        'Addr2': ?bAddr2,
        'Loc': NicJsonHelpers.extractLocation(buyer),
        'Pin': ?buyerPin,
        'Stcd': NicJsonHelpers.snapStr(buyer, 'state_code'),
      },
      'ShipDtls': <String, Object?>{
        'Gstin': NicJsonHelpers.snapStr(ship, 'gstin'),
        'LglNm': NicJsonHelpers.cap(NicJsonHelpers.snapStr(ship, 'name'), 100),
        'Addr1': dAddr1,
        'Addr2': ?dAddr2,
        'Loc': NicJsonHelpers.extractLocation(ship),
        'Pin': ?shipPin,
        'Stcd': NicJsonHelpers.snapStr(ship, 'state_code'),
      },
      'ItemList': itemList,
      'ValDtls': <String, Object?>{
        'AssVal': NicJsonHelpers.paiseNumber(inv.taxablePaise),
        'CgstVal': NicJsonHelpers.paiseNumber(inv.cgstPaise),
        'SgstVal': NicJsonHelpers.paiseNumber(inv.sgstPaise),
        'IgstVal': NicJsonHelpers.paiseNumber(inv.igstPaise),
        'TotInvVal': NicJsonHelpers.paiseNumber(inv.netPaise),
      },
    };
  }
}
