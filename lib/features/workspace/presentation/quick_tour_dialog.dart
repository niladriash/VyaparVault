import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_brand.dart';

final class _TourStep {
  const _TourStep({
    required this.icon,
    required this.title,
    required this.summary,
    required this.tips,
  });

  final IconData icon;
  final String title;
  final String summary;
  final List<String> tips;
}

/// Interactive step-by-step tour shown once after first-run setup.
///
/// Can be replayed anytime from the User Guide screen.
class QuickTourDialog extends StatefulWidget {
  /// Creates a [QuickTourDialog].
  const QuickTourDialog({super.key});

  /// Opens the interactive Quick Tour modal.
  static Future<void> show(BuildContext context) => showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => const QuickTourDialog(),
  );

  @override
  State<QuickTourDialog> createState() => _QuickTourDialogState();
}

class _QuickTourDialogState extends State<QuickTourDialog> {
  static const List<_TourStep> _steps = <_TourStep>[
    _TourStep(
      icon: Icons.verified_user_outlined,
      title: 'Welcome to ${AppBrand.name}',
      summary:
          'Your GST billing vault is encrypted locally on this PC with AES-256. '
          'No subscription, no forced cloud account, and no telemetry.',
      tips: <String>[
        'Use Offline Guest Mode anytime, or link Google Drive for encrypted sync.',
        'All upgrades preserve your encrypted data automatically.',
      ],
    ),
    _TourStep(
      icon: Icons.business_outlined,
      title: '1. Set Up Company & Masters',
      summary:
          'Add your seller company (GSTIN, bank details, prefix & FY), then add '
          'Receivers/Consignees and Products.',
      tips: <String>[
        'Tag railway parties with their division (e.g., ER, SER) for automatic PREFIX/DIV/FY/NO numbering.',
        'Use Product Name + Specs / Drawing Alteration for clear railway item descriptions.',
      ],
    ),
    _TourStep(
      icon: Icons.receipt_long_outlined,
      title: '2. Create GST Invoices Fast',
      summary:
          'Pick a consignee to auto-fill receiver & Place of Supply. Add items '
          'with PO No., dedicated PO Date, and optional per-line GST %.',
      tips: <String>[
        'Toggle Company Watermark, All 3 Copies (Original/Duplicate/Triplicate), and Round-Off to ₹1.',
        'Optional Trade/Dispatch & e-Invoice (IRN/QR) sections stay hidden on PDFs when blank.',
      ],
    ),
    _TourStep(
      icon: Icons.draw_outlined,
      title: '3. Unsigned or eMudhra DSC Signing',
      summary:
          'Digital signing is completely optional. Preview, download, email, or '
          'share on WhatsApp anytime without a USB token.',
      tips: <String>[
        'When you sign with an eMudhra Class 3 USB DSC, the invoice locks immutably.',
        'Need a repeat bill? Click Duplicate on any Draft or Signed invoice.',
      ],
    ),
    _TourStep(
      icon: Icons.mail_outline,
      title: '4. Official Company Letters',
      summary:
          'Draft letters on your company letterhead using the WYSIWYG rich-text '
          'editor with Modern or Professional B&W templates.',
      tips: <String>[
        'Use Ctrl+B / Ctrl+I / Ctrl+U and Ctrl+V for clean clipboard pasting.',
        'Print to sign & stamp manually, or sign digitally with eMudhra USB DSC.',
      ],
    ),
    _TourStep(
      icon: Icons.keyboard_outlined,
      title: '5. Backups, Sync & Shortcuts',
      summary:
          'Export encrypted .gstbak backups regularly, restore anytime, and '
          'navigate rapidly with keyboard shortcuts.',
      tips: <String>[
        'Ctrl+1 to Ctrl+8 switches tabs • Ctrl+L locks your workspace • Tab moves through fields.',
        'Click the ? icon in the top bar anytime to open the full User Guide or replay this tour.',
      ],
    ),
  ];

  int _index = 0;

  void _next() {
    if (_index < _steps.length - 1) {
      setState(() => _index++);
    } else {
      Navigator.of(context).pop();
    }
  }

  void _prev() {
    if (_index > 0) {
      setState(() => _index--);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final _TourStep step = _steps[_index];
    final bool isLast = _index == _steps.length - 1;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowRight): _next,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): _prev,
      },
      child: Focus(
        autofocus: true,
        child: AlertDialog(
          title: Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(step.icon, color: colors.primary, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(step.title, style: theme.textTheme.titleMedium),
                    Text(
                      'Step ${_index + 1} of ${_steps.length}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 500,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(step.summary, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 14),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    border: Border.all(color: colors.outlineVariant),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: step.tips
                          .map(
                            (String tip) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Icon(
                                    Icons.check_circle_outline,
                                    size: 16,
                                    color: colors.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      tip,
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(growable: false),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List<Widget>.generate(
                    _steps.length,
                    (int i) => AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == _index ? 22 : 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: i == _index
                            ? colors.primary
                            : colors.outlineVariant,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Skip Tour'),
            ),
            if (_index > 0)
              OutlinedButton(
                onPressed: _prev,
                child: const Text('Back'),
              ),
            FilledButton(
              onPressed: _next,
              child: Text(isLast ? 'Get Started' : 'Next'),
            ),
          ],
        ),
      ),
    );
  }
}
