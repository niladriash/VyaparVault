import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/gst_calculator.dart';
import '../../../../core/utils/indian_currency.dart';
import '../../../../core/widgets/date_picker_field.dart';
import '../../application/einvoice_mode_provider.dart';
import '../../application/invoice_copies_provider.dart';
import '../../application/invoice_round_off_provider.dart';
import '../../application/invoice_watermark_provider.dart';

/// Charges, tax override, optional Trade/e-Invoice metadata, PDF toggles & totals.
class InvoiceBuilderChargesCard extends ConsumerWidget {
  /// Creates an [InvoiceBuilderChargesCard].
  const InvoiceBuilderChargesCard({
    super.key,
    required this.calc,
    required this.fwdMode,
    required this.taxTypeOverride,
    required this.fwdRateCtrl,
    required this.frtCtrl,
    required this.gstPctCtrl,
    required this.packingCtrl,
    required this.enclosuresCtrl,
    required this.paymentTermsCtrl,
    required this.referenceCtrl,
    required this.dispatchedThroughCtrl,
    required this.destinationCtrl,
    required this.deliveryTermsCtrl,
    required this.irnCtrl,
    required this.ackNoCtrl,
    required this.ackDateCtrl,
    required this.signedQrCtrl,
    required this.isReadOnly,
    required this.onFwdModeChanged,
    required this.onTaxTypeOverrideChanged,
    required this.onRecalculate,
  });

  final GstCalculationResult calc;
  final FwdMode fwdMode;
  final TaxType? taxTypeOverride;
  final TextEditingController fwdRateCtrl;
  final TextEditingController frtCtrl;
  final TextEditingController gstPctCtrl;
  final TextEditingController packingCtrl;
  final TextEditingController enclosuresCtrl;
  final TextEditingController paymentTermsCtrl;
  final TextEditingController referenceCtrl;
  final TextEditingController dispatchedThroughCtrl;
  final TextEditingController destinationCtrl;
  final TextEditingController deliveryTermsCtrl;
  final TextEditingController irnCtrl;
  final TextEditingController ackNoCtrl;
  final TextEditingController ackDateCtrl;
  final TextEditingController signedQrCtrl;
  final bool isReadOnly;
  final ValueChanged<FwdMode> onFwdModeChanged;
  final ValueChanged<TaxType?> onTaxTypeOverrideChanged;
  final VoidCallback onRecalculate;

  Widget _summaryRow(
    String label,
    int paise,
    ThemeData theme, {
    bool bold = false,
  }) {
    final TextStyle? style = bold
        ? theme.textTheme.titleSmall
        : theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(label, style: style),
          Text('Rs. ${IndianCurrency.formatPaise(paise)}', style: style),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Charges, Tax & Footer', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                SegmentedButton<FwdMode>(
                  segments: const <ButtonSegment<FwdMode>>[
                    ButtonSegment<FwdMode>(
                      value: FwdMode.perUnit,
                      label: Text('FWD / Unit'),
                    ),
                    ButtonSegment<FwdMode>(
                      value: FwdMode.flat,
                      label: Text('FWD Flat'),
                    ),
                  ],
                  selected: <FwdMode>{fwdMode},
                  onSelectionChanged: isReadOnly
                      ? null
                      : (Set<FwdMode> s) => onFwdModeChanged(s.first),
                ),
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: fwdRateCtrl,
                    enabled: !isReadOnly,
                    onChanged: (_) => onRecalculate(),
                    decoration: const InputDecoration(labelText: 'FWD (Rs.)'),
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: frtCtrl,
                    enabled: !isReadOnly,
                    onChanged: (_) => onRecalculate(),
                    decoration: const InputDecoration(labelText: 'FRT (Rs.)'),
                  ),
                ),
                SizedBox(
                  width: 110,
                  child: TextField(
                    controller: gstPctCtrl,
                    enabled: !isReadOnly,
                    onChanged: (_) => onRecalculate(),
                    decoration: const InputDecoration(labelText: 'GST %'),
                  ),
                ),
                SegmentedButton<TaxType?>(
                  segments: const <ButtonSegment<TaxType?>>[
                    ButtonSegment<TaxType?>(value: null, label: Text('Auto')),
                    ButtonSegment<TaxType?>(
                      value: TaxType.igst,
                      label: Text('IGST'),
                    ),
                    ButtonSegment<TaxType?>(
                      value: TaxType.cgstSgst,
                      label: Text('CGST+SGST'),
                    ),
                  ],
                  selected: <TaxType?>{taxTypeOverride},
                  onSelectionChanged: isReadOnly
                      ? null
                      : (Set<TaxType?> s) => onTaxTypeOverrideChanged(s.first),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: packingCtrl,
                    enabled: !isReadOnly,
                    decoration: const InputDecoration(
                      labelText: 'Packing Note',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: enclosuresCtrl,
                    enabled: !isReadOnly,
                    decoration: const InputDecoration(labelText: 'Enclosures'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              title: Text(
                'Trade & Dispatch Details (optional)',
                style: theme.textTheme.labelLarge,
              ),
              subtitle: Text(
                'Payment terms, reference no., transporter, destination, delivery terms (hidden on PDF when blank).',
                style: theme.textTheme.bodySmall,
              ),
              children: <Widget>[
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: paymentTermsCtrl,
                        enabled: !isReadOnly,
                        decoration: const InputDecoration(
                          labelText: 'Mode / Terms of Payment',
                          hintText: 'e.g., 30 Days Credit / NEFT',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: referenceCtrl,
                        enabled: !isReadOnly,
                        decoration: const InputDecoration(
                          labelText: 'Reference No. & Date',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: dispatchedThroughCtrl,
                        enabled: !isReadOnly,
                        decoration: const InputDecoration(
                          labelText: 'Dispatched Through',
                          hintText: 'e.g., VRL Logistics / Rail',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: destinationCtrl,
                        enabled: !isReadOnly,
                        decoration: const InputDecoration(
                          labelText: 'Destination',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: deliveryTermsCtrl,
                  enabled: !isReadOnly,
                  decoration: const InputDecoration(
                    labelText: 'Terms of Delivery',
                    hintText: 'e.g., F.O.R. Destination / Ex-Works',
                  ),
                ),
              ],
            ),
            if (ref.watch(einvoiceModeProvider) ||
                irnCtrl.text.trim().isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                title: Text(
                  'e-Invoice Details (Optional — >₹5 Cr Turnover)',
                  style: theme.textTheme.labelLarge,
                ),
                subtitle: Text(
                  'Skip for <₹5 Cr turnover (hidden on PDF when blank). Paste free NIC portal IRN, Ack No., and Signed QR string.',
                  style: theme.textTheme.bodySmall,
                ),
                children: <Widget>[
                  const SizedBox(height: 6),
                  TextField(
                    controller: irnCtrl,
                    enabled: !isReadOnly,
                    decoration: const InputDecoration(
                      labelText: 'IRN (Invoice Reference Number)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: ackNoCtrl,
                          enabled: !isReadOnly,
                          decoration: const InputDecoration(
                            labelText: 'Ack No.',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DatePickerField(
                          controller: ackDateCtrl,
                          enabled: !isReadOnly,
                          labelText: 'Ack Date',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: signedQrCtrl,
                    enabled: !isReadOnly,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Signed QR Code String (from NIC Portal)',
                      hintText:
                          'Paste SignedQRCode payload to render offline vector QR on invoice...',
                    ),
                  ),
                ],
              ),
            if (!isReadOnly) ...<Widget>[
              const SizedBox(height: 8),
              Wrap(
                spacing: 24,
                runSpacing: 4,
                children: <Widget>[
                  SizedBox(
                    width: 220,
                    child: SwitchListTile(
                      key: const Key('builder_watermark_toggle'),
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
                      key: const Key('builder_copies_toggle'),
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
                      key: const Key('builder_round_off_toggle'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: ref.watch(invoiceRoundOffProvider),
                      onChanged: (bool v) => ref
                          .read(invoiceRoundOffProvider.notifier)
                          .setEnabled(v),
                      title: const Text('Round-Off to ₹1'),
                    ),
                  ),
                ],
              ),
            ],
            const Divider(height: 28),
            _summaryRow('Gross Amount', calc.grossPaise, theme),
            _summaryRow('FWD Total', calc.fwdTotalPaise, theme),
            _summaryRow('FRT Charges', calc.frtPaise, theme),
            _summaryRow('Taxable Value', calc.taxablePaise, theme, bold: true),
            _summaryRow('CGST', calc.cgstPaise, theme),
            _summaryRow('SGST', calc.sgstPaise, theme),
            _summaryRow('IGST', calc.igstPaise, theme),
            _summaryRow('Net Amount', calc.netPaise, theme, bold: true),
          ],
        ),
      ),
    );
  }
}
