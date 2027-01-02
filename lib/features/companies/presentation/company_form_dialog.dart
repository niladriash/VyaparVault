import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/indian_states.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/structured_address_fields.dart';
import '../../../data/models/company_record.dart';
import '../../../data/repositories/company_repo.dart';
import '../../../services/location/pincode_lookup_service.dart';
import '../../workspace/application/smtp_secret_store.dart';
import '../../workspace/application/workspace_providers.dart';

/// Modal form dialog for creating or editing a seller company profile.
///
/// SMTP App Passwords are stored exclusively via [SmtpSecretStore] and never
/// written into SQLite or `sync_outbox`.
class CompanyFormDialog extends ConsumerStatefulWidget {
  /// Creates a [CompanyFormDialog]. Pass [existing] to edit.
  const CompanyFormDialog({this.existing, super.key});

  /// Record being edited, or `null` when creating a new company.
  final CompanyRecord? existing;

  @override
  ConsumerState<CompanyFormDialog> createState() => _CompanyFormDialogState();
}

class _CompanyFormDialogState extends ConsumerState<CompanyFormDialog> {
  static const String _defaultDeclaration =
      'We declare that this invoice shows the actual price of the goods '
      'described and that all particular are true and correct.';

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _pincodeCtrl;
  late String _stateCode;
  late final TextEditingController _gstinCtrl;
  late final TextEditingController _panCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _bankCtrl;
  late final TextEditingController _branchCtrl;
  late final TextEditingController _accountCtrl;
  late final TextEditingController _ifscCtrl;
  late final TextEditingController _micrCtrl;
  late final TextEditingController _signatoryCtrl;
  late final TextEditingController _declarationCtrl;
  late final TextEditingController _enclosuresCtrl;
  late final TextEditingController _prefixCtrl;
  late final TextEditingController _seriesTagCtrl;
  late final TextEditingController _fyCtrl;
  late final TextEditingController _smtpHostCtrl;
  late final TextEditingController _smtpPortCtrl;
  late final TextEditingController _smtpUserCtrl;
  final TextEditingController _smtpPasswordCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final CompanyRecord? c = widget.existing;
    final StructuredAddress parsedAddr = StructuredAddress.parse(
      c?.address ?? '',
    );
    _nameCtrl = TextEditingController(text: c?.name ?? '');
    _addressCtrl = TextEditingController(text: parsedAddr.street);
    _cityCtrl = TextEditingController(text: parsedAddr.city);
    _pincodeCtrl = TextEditingController(text: parsedAddr.pincode);
    _stateCode = c?.stateCode ?? '19';
    _gstinCtrl = TextEditingController(text: c?.gstin ?? '');
    _panCtrl = TextEditingController(text: c?.pan ?? '');
    _phoneCtrl = TextEditingController(text: c?.phone ?? '');
    _emailCtrl = TextEditingController(text: c?.email ?? '');
    _bankCtrl = TextEditingController(text: c?.bankName ?? '');
    _branchCtrl = TextEditingController(text: c?.branchName ?? '');
    _accountCtrl = TextEditingController(text: c?.accountNo ?? '');
    _ifscCtrl = TextEditingController(text: c?.ifsc ?? '');
    _micrCtrl = TextEditingController(text: c?.micr ?? '');
    _signatoryCtrl = TextEditingController(text: c?.signatoryTitle ?? 'PARTNER');
    _declarationCtrl = TextEditingController(
      text: c?.declaration ?? _defaultDeclaration,
    );
    _enclosuresCtrl = TextEditingController(
      text: c?.defaultEnclosures ?? 'P O & G.C.',
    );
    _prefixCtrl = TextEditingController(text: c?.invPrefix ?? 'INV');
    _seriesTagCtrl = TextEditingController(text: c?.deviceSeriesTag ?? '');
    _fyCtrl = TextEditingController(text: c?.currentFy ?? '26-27');
    _smtpHostCtrl = TextEditingController(text: c?.smtpHost ?? '');
    _smtpPortCtrl = TextEditingController(text: '${c?.smtpPort ?? 587}');
    _smtpUserCtrl = TextEditingController(text: c?.smtpUser ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addressCtrl.dispose();
    _cityCtrl.dispose();
    _pincodeCtrl.dispose();
    _gstinCtrl.dispose();
    _panCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _bankCtrl.dispose();
    _branchCtrl.dispose();
    _accountCtrl.dispose();
    _ifscCtrl.dispose();
    _micrCtrl.dispose();
    _signatoryCtrl.dispose();
    _declarationCtrl.dispose();
    _enclosuresCtrl.dispose();
    _prefixCtrl.dispose();
    _seriesTagCtrl.dispose();
    _fyCtrl.dispose();
    _smtpHostCtrl.dispose();
    _smtpPortCtrl.dispose();
    _smtpUserCtrl.dispose();
    _smtpPasswordCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final CompanyRepo? repo = ref.read(companyRepoProvider);
    if (repo == null) {
      return;
    }
    setState(() => _saving = true);
    final IndianState stateInfo =
        IndianStates.byCode(_stateCode) ?? IndianStates.active.first;
    final int smtpPort = int.tryParse(_smtpPortCtrl.text.trim()) ?? 587;
    final SmtpSecretStore secretStore = ref.read(smtpSecretStoreProvider);

    final String formattedAddress = StructuredAddress(
      street: _addressCtrl.text,
      city: _cityCtrl.text,
      pincode: _pincodeCtrl.text,
    ).format();

    try {
      final CompanyRecord saved;
      final CompanyRecord? existing = widget.existing;
      if (existing == null) {
        saved = await repo.create(
          name: _nameCtrl.text.trim(),
          address: formattedAddress,
          stateName: stateInfo.name,
          stateCode: stateInfo.code,
          gstin: _gstinCtrl.text.trim().toUpperCase(),
          pan: _panCtrl.text.trim().toUpperCase(),
          phone: _phoneCtrl.text.trim(),
          email: _emailCtrl.text.trim(),
          bankName: _bankCtrl.text.trim(),
          branchName: _branchCtrl.text.trim(),
          accountNo: _accountCtrl.text.trim(),
          ifsc: _ifscCtrl.text.trim().toUpperCase(),
          micr: _micrCtrl.text.trim(),
          signatoryTitle: _signatoryCtrl.text.trim(),
          declaration: _declarationCtrl.text.trim(),
          defaultEnclosures: _enclosuresCtrl.text.trim(),
          invPrefix: _prefixCtrl.text.trim(),
          deviceSeriesTag: _seriesTagCtrl.text.trim(),
          currentFy: _fyCtrl.text.trim(),
          smtpHost: _smtpHostCtrl.text.trim(),
          smtpPort: smtpPort,
          smtpUser: _smtpUserCtrl.text.trim(),
        );
      } else {
        saved = await repo.update(
          CompanyRecord(
            id: existing.id,
            updatedAtUtc: existing.updatedAtUtc,
            syncVersion: existing.syncVersion,
            originDeviceId: existing.originDeviceId,
            name: _nameCtrl.text.trim(),
            address: formattedAddress,
            stateName: stateInfo.name,
            stateCode: stateInfo.code,
            gstin: _gstinCtrl.text.trim().toUpperCase(),
            pan: _panCtrl.text.trim().toUpperCase(),
            phone: _phoneCtrl.text.trim(),
            email: _emailCtrl.text.trim(),
            bankName: _bankCtrl.text.trim(),
            branchName: _branchCtrl.text.trim(),
            accountNo: _accountCtrl.text.trim(),
            ifsc: _ifscCtrl.text.trim().toUpperCase(),
            micr: _micrCtrl.text.trim(),
            signatoryTitle: _signatoryCtrl.text.trim(),
            declaration: _declarationCtrl.text.trim(),
            defaultEnclosures: _enclosuresCtrl.text.trim(),
            invPrefix: _prefixCtrl.text.trim(),
            deviceSeriesTag: _seriesTagCtrl.text.trim(),
            // Preserve the live sequence counter so editing never resets numbering.
            nextSeq: existing.nextSeq,
            currentFy: _fyCtrl.text.trim(),
            smtpHost: _smtpHostCtrl.text.trim(),
            smtpPort: smtpPort,
            smtpUser: _smtpUserCtrl.text.trim(),
          ),
        );
      }

      // Persist SMTP password only in secure storage; never write to SQLite.
      if (_smtpPasswordCtrl.text.isNotEmpty) {
        await secretStore.savePassword(saved.id, _smtpPasswordCtrl.text);
      }

      ref.read(activeCompanyIdProvider.notifier).select(saved.id);
      ref.read(dataRevisionProvider.notifier).bump();
      if (mounted) {
        Navigator.of(context).pop(saved);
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
    final ThemeData theme = Theme.of(context);

    return AlertDialog(
      title: Text(isEdit ? 'Edit Company' : 'Add Company'),
      content: SizedBox(
        width: 580,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('Company Identity', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(labelText: 'Company Name *'),
                  validator: _required,
                ),
                const SizedBox(height: 10),
                StructuredAddressFields(
                  streetController: _addressCtrl,
                  cityController: _cityCtrl,
                  pincodeController: _pincodeCtrl,
                  stateCode: _stateCode,
                  onStateChanged: (String code) =>
                      setState(() => _stateCode = code),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _gstinCtrl,
                        decoration: const InputDecoration(labelText: 'GSTIN *'),
                        validator: (String? v) =>
                            Validators.isValidGstin(v ?? '')
                            ? null
                            : 'Invalid GSTIN',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _panCtrl,
                        decoration: const InputDecoration(labelText: 'PAN *'),
                        validator: (String? v) => Validators.isValidPan(v ?? '')
                            ? null
                            : 'Invalid PAN',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _phoneCtrl,
                        decoration: const InputDecoration(labelText: 'Phone *'),
                        validator: _required,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _emailCtrl,
                        decoration: const InputDecoration(labelText: 'Email *'),
                        validator: (String? v) =>
                            Validators.isValidEmail(v ?? '')
                            ? null
                            : 'Invalid email',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text('Bank Details', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _bankCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Bank Name',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _branchCtrl,
                        decoration: const InputDecoration(labelText: 'Branch'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _accountCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Account No.',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _ifscCtrl,
                        decoration: const InputDecoration(labelText: 'IFSC'),
                        validator: (String? v) {
                          final String t = (v ?? '').trim();
                          return t.isEmpty || Validators.isValidIfsc(t)
                              ? null
                              : 'Invalid IFSC';
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _micrCtrl,
                        decoration: const InputDecoration(labelText: 'MICR'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Invoice Series & Defaults',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _prefixCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Invoice Prefix *',
                        ),
                        validator: _required,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _fyCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Financial Year *',
                        ),
                        validator: _required,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _seriesTagCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Device Series Tag',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _signatoryCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Signatory Title',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _enclosuresCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Default Enclosures',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _declarationCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Declaration'),
                ),
                const SizedBox(height: 16),
                Text(
                  'SMTP Email Settings (Password stored in OS keychain)',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _smtpHostCtrl,
                        decoration: const InputDecoration(
                          labelText: 'SMTP Host',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _smtpPortCtrl,
                        decoration: const InputDecoration(labelText: 'Port'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _smtpUserCtrl,
                        decoration: const InputDecoration(
                          labelText: 'SMTP User',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _smtpPasswordCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'SMTP App Password',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(isEdit ? 'Save Changes' : 'Create Company'),
        ),
      ],
    );
  }

  static String? _required(String? value) =>
      (value ?? '').trim().isEmpty ? 'Required' : null;
}
