import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/date_format_utils.dart';
import '../../../../core/utils/indian_currency.dart';
import '../../../../data/models/company_record.dart';
import '../../../../data/models/invoice_record.dart';

/// Groups and owns all [TextEditingController] instances used by Invoice Builder.
final class InvoiceBuilderControllers {
  /// Creates and seeds controllers from [inv] or [seed] (duplicate draft).
  InvoiceBuilderControllers({
    required CompanyRecord company,
    required InvoiceRecord? inv,
    required InvoiceRecord? seed,
    required String initialChallanNo,
  }) : invDate = TextEditingController(
         text: inv == null
             ? DateFormatUtils.todayDdMmYyyy()
             : DateFormatUtils.displayDdMmYyyy(inv.invDate),
       ),
       challanNo = TextEditingController(text: initialChallanNo),
       challanDate = TextEditingController(
         text: inv == null
             ? DateFormatUtils.todayDdMmYyyy()
             : DateFormatUtils.displayDdMmYyyy(inv.challanDate),
       ),
       vehicleNo = TextEditingController(text: inv?.vehicleNo ?? ''),
       supplyDt = TextEditingController(
         text: inv == null
             ? DateFormatUtils.todayDdMmYyyy()
             : DateFormatUtils.displayDdMmYyyy(inv.supplyDt),
       ),
       fwdRate = TextEditingController(
         text: seed == null
             ? '0.00'
             : IndianCurrency.paiseToDecimal(seed.fwdRatePaise).toString(),
       ),
       frt = TextEditingController(
         text: seed == null
             ? '0.00'
             : IndianCurrency.paiseToDecimal(seed.frtPaise).toString(),
       ),
       gstPct = TextEditingController(
         text: seed == null ? '18' : IndianCurrency.formatGstBps(seed.gstBps),
       ),
       packing = TextEditingController(text: seed?.packingNote ?? ''),
       enclosures = TextEditingController(
         text: seed?.enclosures ?? company.defaultEnclosures,
       ),
       paymentTerms = TextEditingController(text: seed?.paymentTerms ?? ''),
       reference = TextEditingController(text: seed?.referenceNoDate ?? ''),
       dispatchedThrough = TextEditingController(
         text: seed?.dispatchedThrough ?? '',
       ),
       destination = TextEditingController(text: seed?.destination ?? ''),
       deliveryTerms = TextEditingController(text: seed?.deliveryTerms ?? ''),
       irn = TextEditingController(text: seed?.irn ?? ''),
       ackNo = TextEditingController(text: seed?.ackNo ?? ''),
       ackDate = TextEditingController(
         text: seed == null || seed.ackDate.isEmpty
             ? ''
             : DateFormatUtils.displayDdMmYyyy(seed.ackDate),
       ),
       signedQr = TextEditingController(text: seed?.signedQrCode ?? '');

  /// Invoice date field controller (`DD/MM/YYYY`).
  final TextEditingController invDate;

  /// Delivery challan number controller.
  final TextEditingController challanNo;

  /// Delivery challan date controller.
  final TextEditingController challanDate;

  /// Vehicle / transport registration number controller.
  final TextEditingController vehicleNo;

  /// Supply date/time controller.
  final TextEditingController supplyDt;

  /// Forwarding charge rate controller.
  final TextEditingController fwdRate;

  /// Freight charge controller.
  final TextEditingController frt;

  /// Default GST percentage controller.
  final TextEditingController gstPct;

  /// Packing note controller.
  final TextEditingController packing;

  /// Enclosures note controller.
  final TextEditingController enclosures;

  /// Mode / terms of payment controller.
  final TextEditingController paymentTerms;

  /// Reference number and date controller.
  final TextEditingController reference;

  /// Dispatched through controller.
  final TextEditingController dispatchedThrough;

  /// Destination controller.
  final TextEditingController destination;

  /// Terms of delivery controller.
  final TextEditingController deliveryTerms;

  /// Optional NIC e-Invoice IRN controller.
  final TextEditingController irn;

  /// Optional NIC e-Invoice acknowledgment number controller.
  final TextEditingController ackNo;

  /// Optional NIC e-Invoice acknowledgment date controller.
  final TextEditingController ackDate;

  /// Optional NIC e-Invoice signed QR payload controller.
  final TextEditingController signedQr;

  List<TextEditingController> get _all => <TextEditingController>[
    invDate,
    challanNo,
    challanDate,
    vehicleNo,
    supplyDt,
    fwdRate,
    frt,
    gstPct,
    packing,
    enclosures,
    paymentTerms,
    reference,
    dispatchedThrough,
    destination,
    deliveryTerms,
    irn,
    ackNo,
    ackDate,
    signedQr,
  ];

  /// Attaches [listener] to every text controller owned by this instance.
  void addDirtyListener(VoidCallback listener) {
    for (final TextEditingController ctrl in _all) {
      ctrl.addListener(listener);
    }
  }

  /// Disposes every owned [TextEditingController].
  void dispose() {
    for (final TextEditingController ctrl in _all) {
      ctrl.dispose();
    }
  }
}

/// Shows the unsaved-changes confirmation dialog before leaving Invoice Builder.
Future<bool> showDiscardInvoiceDraftDialog(BuildContext context) async {
  final bool? discard = await showDialog<bool>(
    context: context,
    builder: (BuildContext ctx) => AlertDialog(
      title: const Text('Discard unsaved changes?'),
      content: const Text(
        'Any unsaved edits to this invoice draft will be lost.',
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Keep Editing'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Discard'),
        ),
      ],
    ),
  );
  return discard == true;
}
