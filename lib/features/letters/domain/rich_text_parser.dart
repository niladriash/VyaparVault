/// Block kinds supported by [RichTextParser] for company letterhead PDFs.
enum LetterBlockKind {
  /// Section heading line rendered bold and slightly larger.
  heading,

  /// Bulleted list item prefixed with `•`.
  bullet,

  /// Numbered list item prefixed with its ordinal marker.
  numbered,

  /// Standard body text paragraph.
  paragraph,

  /// Vertical blank-line spacing between blocks.
  spacer,
}

/// Inline style span inside a parsed [LetterBlock].
final class LetterTextSpan {
  /// Creates a [LetterTextSpan].
  const LetterTextSpan({
    required this.text,
    this.bold = false,
    this.italic = false,
    this.underline = false,
  });

  /// Visible literal text for this span.
  final String text;

  /// Whether bold weight applies.
  final bool bold;

  /// Whether italic slant applies.
  final bool italic;

  /// Whether underline decoration applies.
  final bool underline;
}

/// Parsed paragraph, list, or heading block ready for PDF rendering.
final class LetterBlock {
  /// Creates a [LetterBlock].
  const LetterBlock({
    required this.kind,
    required this.spans,
    this.listPrefix = '',
  });

  /// Structural kind of this block.
  final LetterBlockKind kind;

  /// Ordered inline styled text spans composing this block.
  final List<LetterTextSpan> spans;

  /// Prefix marker for list items (`•` or `1.`), empty otherwise.
  final String listPrefix;

  /// Flattened plain text (useful for measurement and tests).
  String get plainText => spans.map((LetterTextSpan s) => s.text).join();
}

/// Pure, dependency-free rich-text parser for letter bodies.
///
/// Supports:
/// - Blocks: `## Heading`, `- Bullet` / `* Bullet`, `1. Numbered`, paragraphs,
///   and blank-line spacers.
/// - Inline: `**bold**`, `*italic*`, `__underline__` (unclosed markers stay
///   literal so user input never crashes parsing).
abstract final class RichTextParser {
  static final RegExp _numberedPattern = RegExp(r'^(\d+)\.\s+(.*)$');
  static final RegExp _tokenPattern = RegExp(
    r'(\*\*[^*\n]+\*\*|__[^_\n]+__|\*[^*\n]+\*)',
  );

  /// Parses [source] into a list of [LetterBlock]s.
  static List<LetterBlock> parse(String source) {
    final List<LetterBlock> blocks = <LetterBlock>[];
    final List<String> rawLines = source.replaceAll('\r\n', '\n').split('\n');

    for (final String raw in rawLines) {
      final String trimmed = raw.trim();
      if (trimmed.isEmpty) {
        blocks.add(
          const LetterBlock(
            kind: LetterBlockKind.spacer,
            spans: <LetterTextSpan>[],
          ),
        );
        continue;
      }

      if (trimmed.startsWith('### ')) {
        blocks.add(
          LetterBlock(
            kind: LetterBlockKind.heading,
            spans: _parseInline(trimmed.substring(4), forceBold: true),
          ),
        );
        continue;
      }
      if (trimmed.startsWith('## ')) {
        blocks.add(
          LetterBlock(
            kind: LetterBlockKind.heading,
            spans: _parseInline(trimmed.substring(3), forceBold: true),
          ),
        );
        continue;
      }
      if (trimmed.startsWith('# ')) {
        blocks.add(
          LetterBlock(
            kind: LetterBlockKind.heading,
            spans: _parseInline(trimmed.substring(2), forceBold: true),
          ),
        );
        continue;
      }
      if (trimmed.startsWith('- ') || trimmed.startsWith('* ')) {
        blocks.add(
          LetterBlock(
            kind: LetterBlockKind.bullet,
            listPrefix: '•',
            spans: _parseInline(trimmed.substring(2)),
          ),
        );
        continue;
      }
      final RegExpMatch? numMatch = _numberedPattern.firstMatch(trimmed);
      if (numMatch != null) {
        blocks.add(
          LetterBlock(
            kind: LetterBlockKind.numbered,
            listPrefix: '${numMatch.group(1)!}.',
            spans: _parseInline(numMatch.group(2)!),
          ),
        );
        continue;
      }

      blocks.add(
        LetterBlock(
          kind: LetterBlockKind.paragraph,
          spans: _parseInline(raw.trimRight()),
        ),
      );
    }

    return blocks;
  }

  static List<LetterTextSpan> _parseInline(
    String line, {
    bool forceBold = false,
  }) {
    final List<LetterTextSpan> spans = <LetterTextSpan>[];
    int cursor = 0;

    for (final RegExpMatch match in _tokenPattern.allMatches(line)) {
      if (match.start > cursor) {
        spans.add(
          LetterTextSpan(
            text: line.substring(cursor, match.start),
            bold: forceBold,
          ),
        );
      }
      final String token = match.group(0)!;
      if (token.startsWith('**') && token.endsWith('**')) {
        spans.add(
          LetterTextSpan(
            text: token.substring(2, token.length - 2),
            bold: true,
          ),
        );
      } else if (token.startsWith('__') && token.endsWith('__')) {
        spans.add(
          LetterTextSpan(
            text: token.substring(2, token.length - 2),
            bold: forceBold,
            underline: true,
          ),
        );
      } else if (token.startsWith('*') && token.endsWith('*')) {
        spans.add(
          LetterTextSpan(
            text: token.substring(1, token.length - 1),
            bold: forceBold,
            italic: true,
          ),
        );
      }
      cursor = match.end;
    }

    if (cursor < line.length) {
      spans.add(
        LetterTextSpan(
          text: line.substring(cursor),
          bold: forceBold,
        ),
      );
    }
    return spans.isEmpty
        ? <LetterTextSpan>[LetterTextSpan(text: line, bold: forceBold)]
        : spans;
  }
}
