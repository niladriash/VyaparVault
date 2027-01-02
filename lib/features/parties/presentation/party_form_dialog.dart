import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/indian_states.dart';
import '../../../core/constants/railway_divisions.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/structured_address_fields.dart';
import '../../../data/models/company_record.dart';
import '../../../data/models/party_record.dart';
import '../../../data/repositories/party_repo.dart';
import '../../../services/location/pincode_lookup_service.dart';
import '../../workspace/application/workspace_providers.dart';

/// Modal form dialog for creating or editing a Receiver / Consignee party.
class PartyFormDialog extends ConsumerStatefulWidget {
  /// Creates a [PartyFormDialog]. Pass [existing] to edit.
  const PartyFormDialog({
    required this.activeCompany,
    required this.receiverCandidates,
    this.existing,
    super.key,
  });

  /// Currently selected seller company used as the default owner scope.
  final CompanyRecord activeCompany;

  /// Existing receiver-capable parties offered as default billing links.
  final List<PartyRecord> receiverCandidates;

  /// Record being edited, or `null` when creating a new party.
  final PartyRecord? existing;

  @override
  ConsumerState<PartyFormDialog> createState() => _PartyFormDialogState();
}

class _PartyFormDialogState extends ConsumerState<PartyFormDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late PartyRole _role;
  late bool _isShared;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _pincodeCtrl;
  late String _stateCode;
  late String _posCode;
  late String _railwayDivision;
  late final TextEditingController _gstinCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _emailCtrl;
  String? _defaultReceiverId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final PartyRecord? p = widget.existing;
    final StructuredAddress parsedAddr = StructuredAddress.parse(
      p?.address ?? '',
    );
    _role = p?.role ?? PartyRole.consignee;
    _isShared = p != null && p.companyId == null;
    _nameCtrl = TextEditingController(text: p?.name ?? '');
    _addressCtrl = TextEditingController(text: parsedAddr.street);
    _cityCtrl = TextEditingController(text: parsedAddr.city);
    _pincodeCtrl = TextEditingController(text: parsedAddr.pincode);
    _stateCode = p?.stateCode ?? widget.activeCompany.stateCode;
    _posCode = p?.defaultPos ?? _stateCode;
    _railwayDivision = p?.railwayDivision ?? '';
    _gstinCtrl = TextEditingController(text: p?.gstin ?? '');
    _phoneCtrl = TextEditingController(text: p?.phone ?? '');
    _emailCtrl = TextEditingController(text: p?.email ?? '');
    _defaultReceiverId = p?.defaultReceiverId;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addressCtrl.dispose();
    _cityCtrl.dispose();
    _pincodeCtrl.dispose();
    _gstinCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final PartyRepo? repo = ref.read(partyRepoProvider);
    if (repo == null) {
      return;
    }
    setState(() => _saving = true);
    final IndianState stateInfo =
        IndianStates.byCode(_stateCode) ?? IndianStates.active.first;
    // Shared parties use a null companyId so every company can reuse them.
    final String? scopedCompanyId = _isShared ? null : widget.activeCompany.id;
    // Receivers are billed directly and cannot link to a separate default receiver.
    final String? linkedReceiver = _role == PartyRole.receiver
        ? null
        : _defaultReceiverId;

    final String formattedAddress = StructuredAddress(
      street: _addressCtrl.text,
      city: _cityCtrl.text,
      pincode: _pincodeCtrl.text,
    ).format();

    try {
      final PartyRecord? existing = widget.existing;
      if (existing == null) {
        await repo.create(
          companyId: scopedCompanyId,
          role: _role,
          name: _nameCtrl.text.trim(),
          address: formattedAddress,
          stateName: stateInfo.name,
          stateCode: stateInfo.code,
          gstin: _gstinCtrl.text.trim().toUpperCase(),
          defaultPos: _posCode,
          phone: _phoneCtrl.text.trim(),
          email: _emailCtrl.text.trim(),
          defaultReceiverId: linkedReceiver,
          railwayDivision: _railwayDivision,
        );
      } else {
        await repo.update(
          PartyRecord(
            id: existing.id,
            updatedAtUtc: existing.updatedAtUtc,
            syncVersion: existing.syncVersion,
            originDeviceId: existing.originDeviceId,
            companyId: scopedCompanyId,
            role: _role,
            name: _nameCtrl.text.trim(),
            address: formattedAddress,
            stateName: stateInfo.name,
            stateCode: stateInfo.code,
            gstin: _gstinCtrl.text.trim().toUpperCase(),
            defaultPos: _posCode,
            phone: _phoneCtrl.text.trim(),
            email: _emailCtrl.text.trim(),
            defaultReceiverId: linkedReceiver,
            railwayDivision: _railwayDivision,
          ),
        );
      }
      ref.read(dataRevisionProvider.notifier).bump();
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isEdit = widget.existing != null;
    final List<PartyRecord> validReceivers = widget.receiverCandidates
        .where((PartyRecord r) => r.id != widget.existing?.id)
        .toList(growable: false);

    return AlertDialog(
      title: Text(isEdit ? 'Edit Party' : 'Add Party'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                DropdownButtonFormField<PartyRole>(
                  initialValue: _role,
                  decoration: const InputDecoration(labelText: 'Party Role'),
                  items: const <DropdownMenuItem<PartyRole>>[
                    DropdownMenuItem<PartyRole>(
                      value: PartyRole.receiver,
                      child: Text('Receiver (Billed To)'),
                    ),
                    DropdownMenuItem<PartyRole>(
                      value: PartyRole.consignee,
                      child: Text('Consignee (Shipped To)'),
                    ),
                    DropdownMenuItem<PartyRole>(
                      value: PartyRole.both,
                      child: Text('Both'),
                    ),
                  ],
                  onChanged: (PartyRole? value) {
                    if (value != null) {
                      setState(() => _role = value);
                    }
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  key: const Key('party_railway_division_field'),
                  isExpanded: true,
                  initialValue:
                      _railwayDivision.isEmpty ||
                          RailwayDivisions.byCode(_railwayDivision) != null
                      ? (_railwayDivision.isEmpty
                            ? ''
                            : RailwayDivisions.byCode(_railwayDivision)!.code)
                      : '',
                  decoration: const InputDecoration(
                    labelText: 'Railway Division (optional)',
                    helperText:
                        'If set, invoice numbers use Prefix/Division/FY/No.',
                  ),
                  items: <DropdownMenuItem<String>>[
                    const DropdownMenuItem<String>(
                      value: '',
                      child: Text('None / Non-Railway'),
                    ),
                    ...RailwayDivisions.all.map(
                      (RailwayDivision d) => DropdownMenuItem<String>(
                        value: d.code,
                        child: Text(
                          '${d.code} - ${d.name}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (String? value) {
                    setState(() => _railwayDivision = value ?? '');
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _nameCtrl,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Party Name *'),
                  validator: (String? v) =>
                      (v ?? '').trim().isEmpty ? 'Required' : null,
                ),
                const SizedBox(height: 10),
                StructuredAddressFields(
                  streetController: _addressCtrl,
                  cityController: _cityCtrl,
                  pincodeController: _pincodeCtrl,
                  stateCode: _stateCode,
                  onStateChanged: (String v) {
                    setState(() {
                      _stateCode = v;
                      _posCode = v;
                    });
                  },
                  extraTrailingField: DropdownButtonFormField<String>(
                    initialValue: _posCode,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Default Place of Supply',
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
                    onChanged: (String? v) {
                      if (v != null) {
                        setState(() => _posCode = v);
                      }
                    },
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _gstinCtrl,
                  decoration: const InputDecoration(labelText: 'GSTIN *'),
                  validator: (String? v) => Validators.isValidGstin(v ?? '')
                      ? null
                      : 'Invalid GSTIN',
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _phoneCtrl,
                        decoration: const InputDecoration(labelText: 'Phone'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _emailCtrl,
                        decoration: const InputDecoration(labelText: 'Email'),
                        validator: (String? v) {
                          final String t = (v ?? '').trim();
                          return t.isEmpty || Validators.isValidEmail(t)
                              ? null
                              : 'Invalid email';
                        },
                      ),
                    ),
                  ],
                ),
                if (_role != PartyRole.receiver) ...<Widget>[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    isExpanded: true,
                    initialValue:
                        validReceivers.any(
                          (PartyRecord r) => r.id == _defaultReceiverId,
                        )
                        ? _defaultReceiverId
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Default Receiver (Auto-fill link)',
                    ),
                    items: <DropdownMenuItem<String?>>[
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('None'),
                      ),
                      ...validReceivers.map(
                        (PartyRecord r) => DropdownMenuItem<String?>(
                          value: r.id,
                          child: Text(r.name),
                        ),
                      ),
                    ],
                    onChanged: (String? value) {
                      setState(() => _defaultReceiverId = value);
                    },
                  ),
                ],
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _isShared,
                  onChanged: (bool value) => setState(() => _isShared = value),
                  title: const Text('Share across all companies'),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(isEdit ? 'Save Changes' : 'Create Party'),
        ),
      ],
    );
  }
}
