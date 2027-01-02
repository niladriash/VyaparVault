import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/date_format_utils.dart';

/// Reusable text field with a calendar date picker outputting **`DD/MM/YYYY`**
/// (or **`DD/MM/YYYY HH:mm`** when [includeTime] is `true`).
class DatePickerField extends StatelessWidget {
  /// Creates a [DatePickerField].
  const DatePickerField({
    required this.controller,
    required this.labelText,
    this.enabled = true,
    this.includeTime = false,
    this.onChanged,
    super.key,
  });

  /// Controller that receives the formatted date (or date-time) string.
  final TextEditingController controller;

  /// Label shown above or inside the input field.
  final String labelText;

  /// Whether user taps and keyboard shortcuts open the picker.
  final bool enabled;

  /// Whether a time picker follows date selection to append `HH:mm`.
  final bool includeTime;

  /// Optional callback invoked after the user selects a new value.
  final ValueChanged<String>? onChanged;

  Future<void> _pick(BuildContext context) async {
    final DateTime initial =
        DateFormatUtils.tryParseDate(controller.text) ?? DateTime.now();
    final DateTime? pickedDate = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (pickedDate == null || !context.mounted) {
      return;
    }

    String formatted = DateFormatUtils.formatDdMmYyyy(pickedDate);
    if (includeTime) {
      final TimeOfDay? pickedTime = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(initial),
      );
      if (pickedTime != null) {
        formatted = DateFormatUtils.formatDdMmYyyyTime(
          pickedDate,
          pickedTime.hour,
          pickedTime.minute,
        );
      }
    }

    controller.text = formatted;
    onChanged?.call(formatted);
  }

  @override
  Widget build(BuildContext context) {
    final Widget field = TextField(
      controller: controller,
      enabled: enabled,
      readOnly: true,
      onTap: enabled ? () => _pick(context) : null,
      decoration: InputDecoration(
        labelText: labelText,
        hintText: includeTime ? 'DD/MM/YYYY HH:mm' : 'DD/MM/YYYY',
        suffixIcon: enabled
            ? ExcludeFocus(
                child: IconButton(
                  tooltip: 'Pick $labelText',
                  icon: const Icon(Icons.calendar_today_outlined, size: 16),
                  onPressed: () => _pick(context),
                ),
              )
            : null,
      ),
    );
    if (!enabled) {
      return field;
    }
    // Support Enter/Space activation for keyboard-first data entry.
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.enter): () => _pick(context),
        const SingleActivator(LogicalKeyboardKey.space): () => _pick(context),
      },
      child: field,
    );
  }
}
