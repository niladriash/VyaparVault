import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/theme_mode_provider.dart';

/// Full-width Light / Dark / System selector for Settings screens.
class ThemeModeToggle extends ConsumerWidget {
  /// Creates a [ThemeModeToggle].
  const ThemeModeToggle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeMode current = ref.watch(themeModeProvider);

    return SegmentedButton<ThemeMode>(
      segments: const <ButtonSegment<ThemeMode>>[
        ButtonSegment<ThemeMode>(
          value: ThemeMode.system,
          icon: Icon(Icons.brightness_auto_outlined),
          label: Text('System'),
        ),
        ButtonSegment<ThemeMode>(
          value: ThemeMode.light,
          icon: Icon(Icons.light_mode_outlined),
          label: Text('Light'),
        ),
        ButtonSegment<ThemeMode>(
          value: ThemeMode.dark,
          icon: Icon(Icons.dark_mode_outlined),
          label: Text('Dark'),
        ),
      ],
      selected: <ThemeMode>{current},
      onSelectionChanged: (Set<ThemeMode> selection) {
        if (selection.isNotEmpty) {
          ref.read(themeModeProvider.notifier).setThemeMode(selection.first);
        }
      },
    );
  }
}

/// Compact menu button toggling System / Light / Dark mode from the app bar.
class ThemeModeMenuButton extends ConsumerWidget {
  /// Creates a [ThemeModeMenuButton].
  const ThemeModeMenuButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeMode current = ref.watch(themeModeProvider);
    final IconData icon = switch (current) {
      ThemeMode.light => Icons.light_mode_outlined,
      ThemeMode.dark => Icons.dark_mode_outlined,
      ThemeMode.system => Icons.brightness_auto_outlined,
    };

    return PopupMenuButton<ThemeMode>(
      tooltip: 'Switch theme',
      icon: Icon(icon),
      onSelected: (ThemeMode mode) {
        ref.read(themeModeProvider.notifier).setThemeMode(mode);
      },
      itemBuilder: (BuildContext context) => const <PopupMenuEntry<ThemeMode>>[
        PopupMenuItem<ThemeMode>(
          value: ThemeMode.system,
          child: Text('System theme'),
        ),
        PopupMenuItem<ThemeMode>(
          value: ThemeMode.light,
          child: Text('Light theme'),
        ),
        PopupMenuItem<ThemeMode>(
          value: ThemeMode.dark,
          child: Text('Dark theme'),
        ),
      ],
    );
  }
}
