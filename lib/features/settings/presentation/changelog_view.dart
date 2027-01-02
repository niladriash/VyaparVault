import 'package:material_ui/material_ui.dart';

/// Scrollable renderer for GitHub Release Markdown changelogs.
///
/// Supports headings, bullet lists, inline bold/code, and links without
/// truncating release notes.
class ChangelogView extends StatelessWidget {
  /// Creates a [ChangelogView].
  const ChangelogView({
    required this.markdown,
    this.maxHeight = 320,
    super.key,
  });

  /// Raw Markdown changelog text to display.
  final String markdown;

  /// Maximum scrollable viewport height in logical pixels.
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final List<String> lines = markdown
        .replaceAll('\r\n', '\n')
        .split('\n');

    final List<Widget> children = <Widget>[];
    for (final String raw in lines) {
      final String line = raw.trim();
      if (line.isEmpty) {
        children.add(const SizedBox(height: 6));
        continue;
      }
      if (line.startsWith('### ') || line.startsWith('## ') || line.startsWith('# ')) {
        final String title = line.replaceFirst(RegExp(r'^#{1,3}\s+'), '');
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 2),
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: colors.onSurface,
              ),
            ),
          ),
        );
        continue;
      }
      if (line.startsWith('- ') || line.startsWith('* ')) {
        final String body = line.substring(2);
        children.add(
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 2, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 6, right: 8),
                  child: Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(
                  child: Text.rich(
                    _inlineSpan(body, theme, colors),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text.rich(
            _inlineSpan(line, theme, colors),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ),
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Scrollbar(
          thumbVisibility: true,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: SelectionArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }

  TextSpan _inlineSpan(String line, ThemeData theme, ColorScheme colors) {
    // Strip markdown links `[label](url)` -> `label`, keep bold `**...**` & code `` `...` ``.
    final String cleaned = line.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\(([^)]+)\)'),
      (Match m) => m.group(1) ?? '',
    );
    final RegExp token = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`)');
    final List<InlineSpan> spans = <InlineSpan>[];
    int cursor = 0;

    for (final RegExpMatch match in token.allMatches(cleaned)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: cleaned.substring(cursor, match.start)));
      }
      final String t = match.group(0)!;
      if (t.startsWith('**') && t.endsWith('**')) {
        spans.add(
          TextSpan(
            text: t.substring(2, t.length - 2),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
            ),
          ),
        );
      } else if (t.startsWith('`') && t.endsWith('`')) {
        spans.add(
          TextSpan(
            text: t.substring(1, t.length - 1),
            style: TextStyle(
              fontFamily: 'Consolas',
              fontSize: 11.5,
              color: colors.onSurface,
              backgroundColor: colors.surfaceContainerHighest,
            ),
          ),
        );
      }
      cursor = match.end;
    }
    if (cursor < cleaned.length) {
      spans.add(TextSpan(text: cleaned.substring(cursor)));
    }
    return TextSpan(children: spans);
  }
}
