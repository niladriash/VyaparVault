import 'package:material_ui/material_ui.dart';

import '../../services/location/pincode_lookup_service.dart';
import '../constants/indian_states.dart';

/// Reusable structured address form block with Pincode → City & State autofetch.
///
/// Works seamlessly offline: users can always edit City and State manually.
class StructuredAddressFields extends StatefulWidget {
  /// Creates a [StructuredAddressFields] section.
  const StructuredAddressFields({
    required this.streetController,
    required this.cityController,
    required this.pincodeController,
    required this.stateCode,
    required this.onStateChanged,
    this.stateLabel = 'State',
    this.lookupService,
    this.extraTrailingField,
    super.key,
  });

  /// Controller for building, street, and area lines.
  final TextEditingController streetController;

  /// Controller populated manually or via pincode lookup.
  final TextEditingController cityController;

  /// Controller for the 6-digit Indian postal code.
  final TextEditingController pincodeController;

  /// Currently selected 2-digit GST state code (e.g., `'19'`).
  final String stateCode;

  /// Callback fired when the user or pincode lookup selects a state code.
  final ValueChanged<String> onStateChanged;

  /// Input label displayed on the state dropdown.
  final String stateLabel;

  /// Optional service override used for dependency injection in tests.
  final PincodeLookupService? lookupService;

  /// Optional widget placed beside the state dropdown (e.g., division picker).
  final Widget? extraTrailingField;

  @override
  State<StructuredAddressFields> createState() =>
      _StructuredAddressFieldsState();
}

class _StructuredAddressFieldsState extends State<StructuredAddressFields> {
  late final PincodeLookupService _lookupService;
  bool _loading = false;
  String? _statusHint;
  bool _isErrorHint = false;
  String _lastQueriedPin = '';

  @override
  void initState() {
    super.initState();
    _lookupService = widget.lookupService ?? PincodeLookupService();
  }

  Future<void> _onPincodeChanged(String value) async {
    final String clean = value.trim();
    if (clean.length != 6) {
      if (_statusHint != null) {
        setState(() {
          _statusHint = null;
          _isErrorHint = false;
        });
      }
      _lastQueriedPin = '';
      return;
    }
    if (clean == _lastQueriedPin) {
      return;
    }
    if (!PincodeLookupService.isValidPincode(clean)) {
      setState(() {
        _statusHint = 'Invalid pincode';
        _isErrorHint = true;
      });
      return;
    }

    _lastQueriedPin = clean;
    setState(() {
      _loading = true;
      _statusHint = 'Looking up city & state...';
      _isErrorHint = false;
    });

    final PincodeInfo? info = await _lookupService.lookup(clean);
    // Ignore stale responses if the widget closed or the user edited the PIN.
    if (!mounted || widget.pincodeController.text.trim() != clean) {
      return;
    }
    setState(() {
      _loading = false;
      if (info != null) {
        widget.cityController.text = info.city;
        widget.onStateChanged(info.stateCode);
        _statusHint = '${info.city}, ${info.stateName}';
        _isErrorHint = false;
      } else {
        _statusHint = 'Offline or not found — enter manually';
        _isErrorHint = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextFormField(
          controller: widget.streetController,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Address *',
            hintText: 'Building, street, area / landmark',
          ),
          validator: (String? v) => (v ?? '').trim().isEmpty ? 'Required' : null,
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: TextFormField(
                controller: widget.pincodeController,
                keyboardType: TextInputType.number,
                maxLength: 6,
                onChanged: _onPincodeChanged,
                decoration: InputDecoration(
                  labelText: 'Pincode',
                  counterText: '',
                  hintText: '6 digits',
                  suffixIcon: _loading
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : null,
                ),
                validator: (String? v) {
                  final String t = (v ?? '').trim();
                  return t.isEmpty || PincodeLookupService.isValidPincode(t)
                      ? null
                      : '6-digit pincode';
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: TextFormField(
                controller: widget.cityController,
                decoration: const InputDecoration(
                  labelText: 'City / District',
                ),
              ),
            ),
          ],
        ),
        if (_statusHint != null) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            _statusHint!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: _isErrorHint ? colors.error : colors.primary,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: widget.stateCode,
                isExpanded: true,
                decoration: InputDecoration(labelText: widget.stateLabel),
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
                    widget.onStateChanged(v);
                  }
                },
              ),
            ),
            if (widget.extraTrailingField != null) ...<Widget>[
              const SizedBox(width: 10),
              Expanded(child: widget.extraTrailingField!),
            ],
          ],
        ),
      ],
    );
  }
}
