import 'package:material_ui/material_ui.dart';

import '../../../services/export/nic_export_validator.dart';

/// Displays NIC pre-export validation errors (blocking) or warnings (allowing
/// user to proceed). Returns `true` if export should continue.
Future<bool> showNicValidationDialog(
  BuildContext context, {
  required NicValidationResult result,
}) async {
  if (result.isValid && result.warnings.isEmpty) {
    return true;
  }
  final ColorScheme colors = Theme.of(context).colorScheme;
  final bool? proceed = await showDialog<bool>(
    context: context,
    builder: (BuildContext ctx) => AlertDialog(
      title: Row(
        children: <Widget>[
          Icon(
            result.isValid
                ? Icons.warning_amber_outlined
                : Icons.error_outline,
            color: result.isValid ? colors.primary : colors.error,
          ),
          const SizedBox(width: 8),
          Text(
            result.isValid
                ? 'NIC Export Advisories'
                : 'Fix Errors Before Export',
          ),
        ],
      ),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (result.errors.isNotEmpty) ...<Widget>[
                Text(
                  'Errors (must fix before NIC portal upload):',
                  style: Theme.of(ctx).textTheme.labelLarge?.copyWith(
                    color: colors.error,
                  ),
                ),
                const SizedBox(height: 6),
                for (final String e in result.errors)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('• $e', style: Theme.of(ctx).textTheme.bodySmall),
                  ),
                const SizedBox(height: 10),
              ],
              if (result.warnings.isNotEmpty) ...<Widget>[
                Text(
                  'Warnings:',
                  style: Theme.of(ctx).textTheme.labelLarge,
                ),
                const SizedBox(height: 6),
                for (final String w in result.warnings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('• $w', style: Theme.of(ctx).textTheme.bodySmall),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(result.isValid ? 'Cancel' : 'Close'),
        ),
        if (result.isValid)
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Export Anyway'),
          ),
      ],
    ),
  );
  return proceed == true;
}
