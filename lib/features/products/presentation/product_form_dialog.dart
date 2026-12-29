import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/indian_currency.dart';
import '../../../data/models/company_record.dart';
import '../../../data/models/product_record.dart';
import '../../../data/repositories/product_repo.dart';
import '../../workspace/application/workspace_providers.dart';

/// Modal form dialog for creating or editing a Product Master record.
///
/// Parses rate, FWD, and GST % via exact `Decimal`/paise helpers — zero `double`.
class ProductFormDialog extends ConsumerStatefulWidget {
  /// Creates a [ProductFormDialog]. Pass [existing] to edit.
  const ProductFormDialog({
    required this.activeCompany,
    this.existing,
    super.key,
  });

  final CompanyRecord activeCompany;
  final ProductRecord? existing;

  @override
  ConsumerState<ProductFormDialog> createState() => _ProductFormDialogState();
}

class _ProductFormDialogState extends ConsumerState<ProductFormDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late bool _isShared;
  late final TextEditingController _shortNameCtrl;
  late final TextEditingController _specsCtrl;
  late final TextEditingController _descriptionCtrl;
  late final TextEditingController _hsnCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _rateCtrl;
  late final TextEditingController _gstCtrl;
  late final TextEditingController _fwdCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final ProductRecord? p = widget.existing;
    _isShared = p != null && p.companyId == null;
    _shortNameCtrl = TextEditingController(text: p?.shortName ?? '');
    _specsCtrl = TextEditingController(text: p?.specs ?? '');
    _descriptionCtrl = TextEditingController(text: p?.fullDescription ?? '');
    _hsnCtrl = TextEditingController(text: p?.hsnCode ?? '');
    _unitCtrl = TextEditingController(text: p?.defaultUnit ?? 'NOS');
    _rateCtrl = TextEditingController(
      text: p == null
          ? ''
          : IndianCurrency.paiseToDecimal(p.defaultRatePaise).toString(),
    );
    _gstCtrl = TextEditingController(
      text: p == null ? '18' : IndianCurrency.formatGstBps(p.defaultGstBps),
    );
    _fwdCtrl = TextEditingController(
      text: p == null
          ? '0'
          : IndianCurrency.paiseToDecimal(p.defaultFwdPaise).toString(),
    );
  }

  @override
  void dispose() {
    _shortNameCtrl.dispose();
    _specsCtrl.dispose();
    _descriptionCtrl.dispose();
    _hsnCtrl.dispose();
    _unitCtrl.dispose();
    _rateCtrl.dispose();
    _gstCtrl.dispose();
    _fwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final ProductRepo? repo = ref.read(productRepoProvider);
    if (repo == null) {
      return;
    }
    setState(() => _saving = true);

    final int ratePaise = IndianCurrency.parseRupeesToPaise(_rateCtrl.text);
    final int gstBps = IndianCurrency.parseRupeesToPaise(_gstCtrl.text);
    final int fwdPaise = _fwdCtrl.text.trim().isEmpty
        ? 0
        : IndianCurrency.parseRupeesToPaise(_fwdCtrl.text);
    final String? scopedCompanyId = _isShared ? null : widget.activeCompany.id;

    try {
      final ProductRecord? existing = widget.existing;
      if (existing == null) {
        await repo.create(
          companyId: scopedCompanyId,
          shortName: _shortNameCtrl.text.trim(),
          specs: _specsCtrl.text.trim(),
          fullDescription: _descriptionCtrl.text.trim(),
          hsnCode: _hsnCtrl.text.trim(),
          defaultUnit: _unitCtrl.text.trim().toUpperCase(),
          defaultRatePaise: ratePaise,
          defaultGstBps: gstBps,
          defaultFwdPaise: fwdPaise,
        );
      } else {
        await repo.update(
          ProductRecord(
            id: existing.id,
            updatedAtUtc: existing.updatedAtUtc,
            syncVersion: existing.syncVersion,
            originDeviceId: existing.originDeviceId,
            companyId: scopedCompanyId,
            shortName: _shortNameCtrl.text.trim(),
            specs: _specsCtrl.text.trim(),
            fullDescription: _descriptionCtrl.text.trim(),
            hsnCode: _hsnCtrl.text.trim(),
            defaultUnit: _unitCtrl.text.trim().toUpperCase(),
            defaultRatePaise: ratePaise,
            defaultGstBps: gstBps,
            defaultFwdPaise: fwdPaise,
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

    return AlertDialog(
      title: Text(isEdit ? 'Edit Product' : 'Add Product'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TextFormField(
                  controller: _shortNameCtrl,
                  decoration: const InputDecoration(labelText: 'Short Name *'),
                  validator: _required,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _specsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Specs / Drawing Alteration (optional)',
                    helperText: 'Displayed as: Product Name - (Specs)',
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _descriptionCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Specification / Drawing Description *',
                  ),
                  validator: _required,
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _hsnCtrl,
                        decoration: const InputDecoration(
                          labelText: 'HSN Code *',
                        ),
                        validator: _required,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _unitCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Default Unit *',
                        ),
                        validator: _required,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _rateCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Default Rate (Rs.) *',
                        ),
                        validator: _validNonNegative,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _gstCtrl,
                        decoration: const InputDecoration(labelText: 'GST % *'),
                        validator: _validGstPercent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _fwdCtrl,
                        decoration: const InputDecoration(
                          labelText: 'FWD / Unit (Rs.)',
                        ),
                        validator: (String? v) => (v ?? '').trim().isEmpty
                            ? null
                            : _validNonNegative(v),
                      ),
                    ),
                  ],
                ),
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
          child: Text(isEdit ? 'Save Changes' : 'Create Product'),
        ),
      ],
    );
  }

  static String? _required(String? v) =>
      (v ?? '').trim().isEmpty ? 'Required' : null;

  static String? _validNonNegative(String? v) {
    try {
      final int paise = IndianCurrency.parseRupeesToPaise(v ?? '');
      return paise < 0 ? 'Must be >= 0' : null;
    } catch (_) {
      return 'Invalid amount';
    }
  }

  static String? _validGstPercent(String? v) {
    try {
      final int bps = IndianCurrency.parseRupeesToPaise(v ?? '');
      return bps < 0 || bps > 10000 ? '0–100%' : null;
    } catch (_) {
      return 'Invalid GST %';
    }
  }
}
