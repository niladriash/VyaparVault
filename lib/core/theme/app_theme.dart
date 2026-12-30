import 'package:material_ui/material_ui.dart';

/// Calm, understated, modern corporate Material 3 theme (Slate + Cobalt).
///
/// Designed for long daily desktop sessions without flashy colors or harsh
/// contrast, while keeping keyboard focus rings clearly visible for `Tab`
/// navigation.
abstract final class AppTheme {
  static const Color _accentLight = Color(0xFF1E4FD6);
  static const Color _accentDark = Color(0xFF6B9EFF);

  /// Material 3 light theme configuration.
  static ThemeData get light {
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: _accentLight,
      brightness: Brightness.light,
    ).copyWith(
      primary: _accentLight,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFE6EEFC),
      onPrimaryContainer: const Color(0xFF12328C),
      surface: const Color(0xFFF6F7F9),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Colors.white,
      surfaceContainer: const Color(0xFFF0F2F5),
      surfaceContainerHigh: const Color(0xFFE8EBF0),
      surfaceContainerHighest: const Color(0xFFDFE4EC),
      onSurface: const Color(0xFF111827),
      onSurfaceVariant: const Color(0xFF4B5563),
      outline: const Color(0xFF9CA3AF),
      outlineVariant: const Color(0xFFE2E6EC),
    );
    return _buildTheme(scheme);
  }

  /// Material 3 dark theme configuration (soft charcoal-slate, never pitch black).
  static ThemeData get dark {
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: _accentLight,
      brightness: Brightness.dark,
    ).copyWith(
      primary: _accentDark,
      onPrimary: const Color(0xFF0A1938),
      primaryContainer: const Color(0xFF1E2E4D),
      onPrimaryContainer: const Color(0xFFD6E4FF),
      surface: const Color(0xFF0F141C),
      surfaceContainerLowest: const Color(0xFF131922),
      surfaceContainerLow: const Color(0xFF161D28),
      surfaceContainer: const Color(0xFF1B2330),
      surfaceContainerHigh: const Color(0xFF222B3A),
      surfaceContainerHighest: const Color(0xFF2A3547),
      onSurface: const Color(0xFFE6EAF0),
      onSurfaceVariant: const Color(0xFF9AA5B4),
      outline: const Color(0xFF526071),
      outlineVariant: const Color(0xFF273142),
    );
    return _buildTheme(scheme);
  }

  static ThemeData _buildTheme(ColorScheme colorScheme) {
    final RoundedRectangleBorder controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: colorScheme.brightness,
      fontFamily: 'Calibri',
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      focusColor: colorScheme.primary.withValues(alpha: 0.14),
      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.surfaceContainerLow,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        shape: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: colorScheme.surfaceContainerLow,
        indicatorColor: colorScheme.primaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
        selectedIconTheme: IconThemeData(color: colorScheme.primary, size: 22),
        unselectedIconTheme: IconThemeData(
          color: colorScheme.onSurfaceVariant,
          size: 21,
        ),
        selectedLabelTextStyle: TextStyle(
          fontFamily: 'Calibri',
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: 'Calibri',
          fontSize: 12,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
      cardTheme: CardThemeData(
        color: colorScheme.surfaceContainerLow,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerLowest,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        isDense: true,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: controlShape,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: controlShape,
          side: BorderSide(color: colorScheme.outlineVariant),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: controlShape),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant,
        thickness: 1,
      ),
    );
  }
}
