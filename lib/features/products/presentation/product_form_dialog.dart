import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/indian_currency.dart';
import '../../../data/models/company_record.dart';
import '../../../data/models/product_record.dart';
import '../../../data/repositories/product_repo.dart';
import '../../workspace/application/workspace_providers.dart';

/// Simplified modal dialog for creating or editing a Product Master record.
///
/// Uses two clear fields (`Product Name` and optional `Specs / Drawing
/// Alteration`) and parses monetary values via exact integer paise helpers.
class ProductFormDialog extends ConsumerStatefulWidget {
  /// Creates a [ProductFormDialog]. Pass [existing] to edit, or [initialCopy]
  /// to prefill a new product from an existing one.
  const ProductFormDialog({
    required this.activeCompany,
    this.existing,
    this.initialCopy,
    super.key,
  });

  /// Currently selected seller company used as the default owner scope.
  final CompanyRecord activeCompany;

  /// Record being edited, or `null` when creating a new product.
  final ProductRecord? existing;

  /// Source product used to prefill fields when duplicating into a new entry.
  final ProductRecord? initialCopy;

  @override
  ConsumerState<ProductFormDialog> createState() => _ProductFormDialogState();
}

class _ProductFormDialogState extends ConsumerState<ProductFormDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late bool _isShared;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _specsCtrl;
  late final TextEditingController _hsnCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _rateCtrl;
  late final TextEditingController _gstCtrl;
  late final TextEditingController _fwdCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final ProductRecord? p = widget.existing ?? widget.initialCopy;
    _isShared = p != null && p.companyId == null;
    final String initialName = p?.shortName.trim() ?? '';
    final String initialSpecs = p == null
        ? ''
        : (p.specs.trim().isNotEmpty
              ? p.specs.trim()
              : (p.fullDescription.trim() != initialName
                    ? p.fullDescription.trim()
                    : ''));

    _nameCtrl = TextEditingController(text: initialName);
    _specsCtrl = TextEditingController(text: initialSpecs);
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
    _nameCtrl.dispose();
    _specsCtrl.dispose();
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

    final String name = _nameCtrl.text.trim();
    final String specs = _specsCtrl.text.trim();
    final String combinedDesc = specs.isEmpty ? name : '$name - ($specs)';
    final int ratePaise = IndianCurrency.parseRupeesToPaise(_rateCtrl.text);
    // Reuse x100 exact decimal parser to convert GST % directly into bps.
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
          shortName: name,
          specs: specs,
          fullDescription: combinedDesc,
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
            shortName: name,
            specs: specs,
            fullDescription: combinedDesc,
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
      title: Text(
        isEdit
            ? 'Edit Product'
            : (widget.initialCopy != null ? 'Duplicate Product' : 'Add Product'),
      ),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TextFormField(
                  controller: _nameCtrl,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Product Name *',
                  ),
                  validator: _required,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _specsCtrl,
                  maxLines: 3,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Specs / Drawing Alteration (optional)',
                    helperText: 'Shown on invoices as: Product Name - (Specs)',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _hsnCtrl,
                        textInputAction: TextInputAction.next,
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
                        textInputAction: TextInputAction.next,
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
                        textInputAction: TextInputAction.next,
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
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(labelText: 'GST % *'),
                        validator: _validGstPercent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _fwdCtrl,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) {
                          if (!_saving) _save();
                        },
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
