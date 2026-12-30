import 'package:flutter/services.dart';

/// Reads human-readable release notes from the bundled `CHANGELOG.md` asset
/// so users can view the current installed version's changelog offline.
abstract final class AppChangelog {
  /// Extracts the Markdown body for [version] (e.g., `'1.5.0'` or `'v1.5.0'`).
  ///
  /// Returns an empty string if the version section is not found.
  static String extractVersionSection(String changelogMd, String version) {
    final String normalized = version.trim().replaceFirst(RegExp(r'^v'), '');
    final String escaped = RegExp.escape(normalized);
    final RegExp headerPattern = RegExp(
      '^##\\s+\\[?$escaped\\]?(?:\\s|\$).*\$',
      multiLine: true,
    );
    final RegExpMatch? startMatch = headerPattern.firstMatch(changelogMd);
    if (startMatch == null) {
      return '';
    }
    final int bodyStart = startMatch.end;
    final String remainder = changelogMd.substring(bodyStart);
    final RegExp nextHeader = RegExp(r'^##\s+', multiLine: true);
    final RegExpMatch? endMatch = nextHeader.firstMatch(remainder);
    final String body = endMatch == null
        ? remainder
        : remainder.substring(0, endMatch.start);
    return body.trim();
  }

  /// Loads the bundled `CHANGELOG.md` and returns the notes for [version].
  static Future<String> loadForVersion(String version) async {
    try {
      final String raw = await rootBundle.loadString('CHANGELOG.md');
      return extractVersionSection(raw, version);
    } catch (_) {
      return '';
    }
  }
}
