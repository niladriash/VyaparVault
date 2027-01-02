import 'package:material_ui/material_ui.dart';

import '../../../core/constants/indian_states.dart';
import '../../../core/constants/railway_divisions.dart';

/// Read-only card displaying details for a Consignee or Receiver.
///
/// Renders live master data on drafts or frozen JSON snapshots on `SIGNED`
/// invoices.
class PartyDetailsCard extends StatelessWidget {
  /// Creates a [PartyDetailsCard].
  const PartyDetailsCard({
    required this.title,
    required this.snapshot,
    this.isFrozenSnapshot = false,
    super.key,
  });

  /// Section heading shown at the top of the card.
  final String title;

  /// Decoded party snapshot map, or `null` when no party is selected.
  final Map<String, Object?>? snapshot;

  /// Whether [snapshot] represents an immutable `SIGNED` invoice snapshot.
  final bool isFrozenSnapshot;

  String _str(String key) {
    final Object? value = snapshot?[key];
    if (value is String) {
      return value.trim();
    }
    return '';
  }

  String _formatState(String name, String code) {
    if (name.isNotEmpty && code.isNotEmpty) {
      return '$name ($code)';
    }
    if (code.isNotEmpty) {
      final String? resolved = IndianStates.byCode(code)?.name;
      return resolved == null ? code : '$resolved ($code)';
    }
    return name.isEmpty ? '—' : name;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final Map<String, Object?>? data = snapshot;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  title,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.primary,
                  ),
                ),
                if (isFrozenSnapshot && data != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: colors.secondaryContainer,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'Frozen Snapshot',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSecondaryContainer,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (data == null)
              Text(
                'Select a party to view full details.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else ...<Widget>[
              Text(
                _str('name').isEmpty ? '—' : _str('name'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              _detailRow('Address', _str('address'), theme, colors),
              _detailRow(
                'State',
                _formatState(_str('state_name'), _str('state_code')),
                theme,
                colors,
              ),
              _detailRow('GSTIN', _str('gstin'), theme, colors),
              _detailRow(
                'Default POS',
                _formatState('', _str('default_pos')),
                theme,
                colors,
              ),
              _detailRow('Phone', _str('phone'), theme, colors),
              _detailRow('Email', _str('email'), theme, colors),
              if (_str('railway_division').isNotEmpty)
                _detailRow(
                  'Railway Division',
                  RailwayDivisions.byCode(_str('railway_division')) != null
                      ? '${_str('railway_division')} - ${RailwayDivisions.byCode(_str('railway_division'))!.name}'
                      : _str('railway_division'),
                  theme,
                  colors,
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _detailRow(
    String label,
    String value,
    ThemeData theme,
    ColorScheme colors,
  ) {
    final String display = value.trim().isEmpty ? '—' : value.trim();
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              display,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
