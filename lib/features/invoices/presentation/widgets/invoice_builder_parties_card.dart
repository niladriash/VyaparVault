import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/indian_states.dart';
import '../../../../core/widgets/date_picker_field.dart';
import '../../../../data/models/party_record.dart';
import '../party_details_card.dart';

/// Parties, read-only detail snapshots, invoice/challan dates, and POS card.
class InvoiceBuilderPartiesCard extends StatelessWidget {
  /// Creates an [InvoiceBuilderPartiesCard].
  const InvoiceBuilderPartiesCard({
    super.key,
    required this.receivers,
    required this.consignees,
    required this.receiverId,
    required this.consigneeId,
    required this.receiverSnapshot,
    required this.consigneeSnapshot,
    required this.invDateCtrl,
    required this.challanNoCtrl,
    required this.challanDateCtrl,
    required this.vehicleNoCtrl,
    required this.supplyDtCtrl,
    required this.placeOfSupply,
    required this.isReadOnly,
    required this.onConsigneeSelected,
    required this.onReceiverSelected,
    required this.onChallanEdited,
    required this.onPlaceOfSupplyChanged,
  });

  /// Available receiver (`Billed To`) parties.
  final List<PartyRecord> receivers;

  /// Available consignee (`Shipped To`) parties.
  final List<PartyRecord> consignees;

  /// Selected receiver party ID, or `null` when unset.
  final String? receiverId;

  /// Selected consignee party ID, or `null` when unset.
  final String? consigneeId;

  /// Decoded receiver display snapshot.
  final Map<String, Object?>? receiverSnapshot;

  /// Decoded consignee display snapshot.
  final Map<String, Object?>? consigneeSnapshot;

  /// Invoice date input controller (`DD/MM/YYYY`).
  final TextEditingController invDateCtrl;

  /// Delivery challan number input controller.
  final TextEditingController challanNoCtrl;

  /// Delivery challan date input controller.
  final TextEditingController challanDateCtrl;

  /// Vehicle registration number input controller.
  final TextEditingController vehicleNoCtrl;

  /// Supply date and time input controller.
  final TextEditingController supplyDtCtrl;

  /// Selected two-digit GST Place of Supply state code.
  final String placeOfSupply;

  /// Whether inputs are disabled for a finalized (`SIGNED`) invoice.
  final bool isReadOnly;

  /// Callback invoked when the consignee selection changes.
  final ValueChanged<String?> onConsigneeSelected;

  /// Callback invoked when the receiver selection changes.
  final ValueChanged<String?> onReceiverSelected;

  /// Callback invoked when the challan number is manually edited.
  final VoidCallback onChallanEdited;

  /// Callback invoked when the Place of Supply state code changes.
  final ValueChanged<String> onPlaceOfSupplyChanged;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Parties & Dispatch', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: const Key('consignee_picker'),
                    isExpanded: true,
                    initialValue: consignees.any((p) => p.id == consigneeId)
                        ? consigneeId
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Consignee (Shipped To) *',
                    ),
                    items: consignees
                        .map(
                          (PartyRecord p) => DropdownMenuItem<String>(
                            value: p.id,
                            child: Text(
                              '${p.name} (${p.stateCode})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(growable: false),
                    onChanged: isReadOnly ? null : onConsigneeSelected,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: const Key('receiver_picker'),
                    isExpanded: true,
                    initialValue: receivers.any((p) => p.id == receiverId)
                        ? receiverId
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Receiver (Billed To) *',
                    ),
                    items: receivers
                        .map(
                          (PartyRecord p) => DropdownMenuItem<String>(
                            value: p.id,
                            child: Text(
                              '${p.name} (${p.stateCode})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(growable: false),
                    onChanged: isReadOnly ? null : onReceiverSelected,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final Widget consigneeCard = PartyDetailsCard(
                  key: const Key('consignee_details_card'),
                  title: 'Consignee Details (Shipped To)',
                  snapshot: consigneeSnapshot,
                  isFrozenSnapshot: isReadOnly,
                );
                final Widget receiverCard = PartyDetailsCard(
                  key: const Key('receiver_details_card'),
                  title: 'Receiver Details (Billed To)',
                  snapshot: receiverSnapshot,
                  isFrozenSnapshot: isReadOnly,
                );
                if (constraints.maxWidth >= 680) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(child: consigneeCard),
                      const SizedBox(width: 12),
                      Expanded(child: receiverCard),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    consigneeCard,
                    const SizedBox(height: 10),
                    receiverCard,
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: <Widget>[
                SizedBox(
                  width: 170,
                  child: DatePickerField(
                    key: const Key('invoice_date_field'),
                    controller: invDateCtrl,
                    enabled: !isReadOnly,
                    labelText: 'Invoice Date',
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: TextField(
                    key: const Key('challan_no_field'),
                    controller: challanNoCtrl,
                    enabled: !isReadOnly,
                    onChanged: (_) => onChallanEdited(),
                    decoration: const InputDecoration(labelText: 'Challan No.'),
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: DatePickerField(
                    key: const Key('challan_date_field'),
                    controller: challanDateCtrl,
                    enabled: !isReadOnly,
                    labelText: 'Challan Date',
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: TextField(
                    controller: vehicleNoCtrl,
                    enabled: !isReadOnly,
                    decoration: const InputDecoration(labelText: 'Vehicle No.'),
                  ),
                ),
                SizedBox(
                  width: 210,
                  child: DatePickerField(
                    key: const Key('supply_date_field'),
                    controller: supplyDtCtrl,
                    enabled: !isReadOnly,
                    includeTime: true,
                    labelText: 'Supply Date & Time',
                  ),
                ),
                SizedBox(
                  width: 240,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: placeOfSupply,
                    decoration: const InputDecoration(
                      labelText: 'Place of Supply',
                    ),
                    items: IndianStates.active
                        .map(
                          (IndianState s) => DropdownMenuItem<String>(
                            value: s.code,
                            child: Text(
                              '${s.code} - ${s.name}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(growable: false),
                    onChanged: isReadOnly
                        ? null
                        : (String? v) {
                            if (v != null) {
                              onPlaceOfSupplyChanged(v);
                            }
                          },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
