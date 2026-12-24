import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Optional persistence callback used to store `theme_mode` in `device_meta`.
typedef ThemeModePersistCallback = Future<void> Function(String modeCode);

/// Converts a Flutter [ThemeMode] into the DB enum string (`SYSTEM`/`LIGHT`/`DARK`).
String themeModeToDbValue(ThemeMode mode) => switch (mode) {
  ThemeMode.system => 'SYSTEM',
  ThemeMode.light => 'LIGHT',
  ThemeMode.dark => 'DARK',
};

/// Parses a DB `theme_mode` string into a Flutter [ThemeMode].
ThemeMode themeModeFromDbValue(String value) => switch (value.toUpperCase()) {
  'LIGHT' => ThemeMode.light,
  'DARK' => ThemeMode.dark,
  _ => ThemeMode.system,
};

/// Optional provider overridden once the encrypted database is unlocked.
final Provider<ThemeModePersistCallback?> themeModePersistenceProvider =
    Provider<ThemeModePersistCallback?>((Ref ref) => null);

/// Holds the active [ThemeMode], defaulting to [ThemeMode.system].
final class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system;

  /// Applies a persisted DB string value without re-writing storage.
  void hydrateFromDb(String dbValue) {
    state = themeModeFromDbValue(dbValue);
  }

  /// Updates the active [ThemeMode] and persists via [themeModePersistenceProvider].
  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final ThemeModePersistCallback? persist = ref.read(
      themeModePersistenceProvider,
    );
    if (persist != null) {
      await persist(themeModeToDbValue(mode));
    }
  }
}

/// Application-wide theme mode provider.
final NotifierProvider<ThemeModeNotifier, ThemeMode> themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);
