import 'package:material_ui/material_ui.dart';

import '../domain/rich_text_parser.dart';

/// Character-range inline formatting span stored parallel to plain visible text.
final class RichFormatRun {
  /// Creates a [RichFormatRun].
  const RichFormatRun({
    required this.start,
    required this.end,
    this.bold = false,
    this.italic = false,
    this.underline = false,
  });

  final int start;
  final int end;
  final bool bold;
  final bool italic;
  final bool underline;

  bool get hasStyle => bold || italic || underline;

  RichFormatRun copyWith({
    int? start,
    int? end,
    bool? bold,
    bool? italic,
    bool? underline,
  }) => RichFormatRun(
    start: start ?? this.start,
    end: end ?? this.end,
    bold: bold ?? this.bold,
    italic: italic ?? this.italic,
    underline: underline ?? this.underline,
  );
}

/// True WYSIWYG [TextEditingController] that renders **bold**, *italic*,
/// <u>underline</u>, headings, and lists live inside the editor with **zero
/// raw markdown characters (`**`, `*`, `__`, `##`) visible to the user**.
///
/// Automatically adjusts formatting spans on typing, deleting, and clipboard
/// paste, and exports clean markup via [toMarkup] for [RichTextParser] / PDF.
class RichTextEditingController extends TextEditingController {
  /// Creates a [RichTextEditingController] initialized with plain [text].
  RichTextEditingController({super.text});

  List<RichFormatRun> _runs = <RichFormatRun>[];
  final Set<int> _headingLines = <int>{};
  String _prevText = '';

  // Active typing toggles (used when selection is collapsed).
  bool activeBold = false;
  bool activeItalic = false;
  bool activeUnderline = false;

  /// Current immutable snapshot of active formatting runs.
  List<RichFormatRun> get runs => List<RichFormatRun>.unmodifiable(_runs);

  /// Whether the line containing the current caret is formatted as a heading.
  bool get isCurrentLineHeading => _headingLines.contains(_currentLineIndex());

  @override
  set value(TextEditingValue newValue) {
    final String nextText = newValue.text;
    if (nextText != _prevText) {
      _adjustForEdit(_prevText, nextText);
      _prevText = nextText;
    }
    super.value = newValue;
  }

  /// Replaces the entire editor contents from markdown-like [markup] cleanly.
  void loadFromMarkup(String markup) {
    final List<LetterBlock> blocks = RichTextParser.parse(markup);
    final StringBuffer out = StringBuffer();
    final List<RichFormatRun> nextRuns = <RichFormatRun>[];
    final Set<int> nextHeadings = <int>{};

    for (int i = 0; i < blocks.length; i++) {
      if (i > 0) out.write('\n');
      final LetterBlock block = blocks[i];
      if (block.kind == LetterBlockKind.spacer) continue;
      if (block.kind == LetterBlockKind.heading) {
        nextHeadings.add(i);
      } else if (block.kind == LetterBlockKind.bullet) {
        out.write('• ');
      } else if (block.kind == LetterBlockKind.numbered) {
        out.write('${block.listPrefix} ');
      }
      for (final LetterTextSpan span in block.spans) {
        final int start = out.length;
        out.write(span.text);
        final int end = out.length;
        if (end > start && (span.bold || span.italic || span.underline)) {
          nextRuns.add(
            RichFormatRun(
              start: start,
              end: end,
              bold: span.bold,
              italic: span.italic,
              underline: span.underline,
            ),
          );
        }
      }
    }

    final String plain = out.toString();
    _runs = _normalizeRuns(nextRuns, plain.length);
    _headingLines
      ..clear()
      ..addAll(nextHeadings);
    _prevText = plain;
    super.value = TextEditingValue(
      text: plain,
      selection: TextSelection.collapsed(offset: plain.length),
    );
  }

  /// Toggles Bold on the selected range (or upcoming typed text if collapsed).
  void toggleBold() => _toggleStyle(
    read: (RichFormatRun r) => r.bold,
    write: (RichFormatRun r, bool v) => r.copyWith(bold: v),
    toggleActive: () => activeBold = !activeBold,
    isActive: () => activeBold,
  );

  /// Toggles Italic on the selected range (or upcoming typed text if collapsed).
  void toggleItalic() => _toggleStyle(
    read: (RichFormatRun r) => r.italic,
    write: (RichFormatRun r, bool v) => r.copyWith(italic: v),
    toggleActive: () => activeItalic = !activeItalic,
    isActive: () => activeItalic,
  );

  /// Toggles Underline on the selected range (or upcoming typed text).
  void toggleUnderline() => _toggleStyle(
    read: (RichFormatRun r) => r.underline,
    write: (RichFormatRun r, bool v) => r.copyWith(underline: v),
    toggleActive: () => activeUnderline = !activeUnderline,
    isActive: () => activeUnderline,
  );

  /// Toggles Heading formatting on the line at the current caret.
  void toggleHeading() {
    final int idx = _currentLineIndex();
    if (!_headingLines.remove(idx)) {
      _headingLines.add(idx);
    }
    notifyListeners();
  }

  /// Toggles a clean visual bullet prefix (`• `) on the current line.
  void toggleBulletList() => _toggleLinePrefix('• ');

  /// Inserts or toggles a numbered prefix (`1. `, `2. `, ...) on current line.
  void toggleNumberedList() {
    final List<String> lines = text.split('\n');
    final int idx = _currentLineIndex().clamp(0, lines.length - 1);
    final String line = lines[idx];
    final RegExpMatch? existing = RegExp(r'^\d+\.\s+').firstMatch(line);
    if (existing != null) {
      _replaceLinePrefix(idx, existing.group(0)!, '');
      return;
    }
    int nextNum = 1;
    if (idx > 0) {
      final RegExpMatch? prev = RegExp(r'^(\d+)\.\s+').firstMatch(lines[idx - 1]);
      if (prev != null) {
        nextNum = int.parse(prev.group(1)!) + 1;
      }
    }
    _replaceLinePrefix(idx, '', '$nextNum. ');
  }

  /// Inserts plain [pasted] text cleanly at the current selection (inheriting
  /// active typing styles if any, without raw markdown markers).
  void insertPlainText(String pasted) {
    final String normalized = pasted.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final TextSelection sel = selection;
    final int start = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
    final int end = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
    final String updated = text.replaceRange(start, end, normalized);
    value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + normalized.length),
    );
  }

  /// Serializes the live styled document into clean markup for PDF export.
  String toMarkup() {
    final List<String> lines = text.split('\n');
    final StringBuffer out = StringBuffer();
    int offset = 0;

    for (int i = 0; i < lines.length; i++) {
      if (i > 0) out.write('\n');
      final String line = lines[i];
      final int lineStart = offset;
      final int lineEnd = offset + line.length;
      offset = lineEnd + 1;

      if (line.trim().isEmpty) continue;

      if (_headingLines.contains(i)) {
        out.write('## ${_serializeRange(lineStart, lineEnd, omitBold: true)}');
        continue;
      }
      if (line.startsWith('• ')) {
        out.write('- ${_serializeRange(lineStart + 2, lineEnd)}');
        continue;
      }
      final RegExpMatch? numMatch = RegExp(r'^(\d+\.\s+)').firstMatch(line);
      if (numMatch != null) {
        final String pfx = numMatch.group(1)!;
        out.write('$pfx${_serializeRange(lineStart + pfx.length, lineEnd)}');
        continue;
      }
      out.write(_serializeRange(lineStart, lineEnd));
    }

    return out.toString();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final String src = text;
    if (src.isEmpty) {
      return TextSpan(text: '', style: style);
    }

    final TextStyle base = style ?? const TextStyle();
    final List<InlineSpan> children = <InlineSpan>[];
    final List<String> lines = src.split('\n');
    int offset = 0;

    for (int li = 0; li < lines.length; li++) {
      if (li > 0) {
        children.add(TextSpan(text: '\n', style: base));
      }
      final String line = lines[li];
      final int lineStart = offset;
      final int lineEnd = offset + line.length;
      offset = lineEnd + 1;

      final bool isHeading = _headingLines.contains(li);
      final TextStyle lineBase = isHeading
          ? base.copyWith(
              fontSize: (base.fontSize ?? 14) + 2.5,
              fontWeight: FontWeight.w700,
              height: 1.45,
            )
          : base;

      if (line.isEmpty) continue;

      int cursor = lineStart;
      final List<RichFormatRun> overlapping = _runs
          .where((RichFormatRun r) => r.end > lineStart && r.start < lineEnd)
          .toList()
        ..sort((RichFormatRun a, RichFormatRun b) => a.start.compareTo(b.start));

      for (final RichFormatRun r in overlapping) {
        final int segStart = r.start < lineStart ? lineStart : r.start;
        final int segEnd = r.end > lineEnd ? lineEnd : r.end;
        if (segStart > cursor) {
          children.add(
            TextSpan(text: src.substring(cursor, segStart), style: lineBase),
          );
        }
        if (segEnd > segStart) {
          children.add(
            TextSpan(
              text: src.substring(segStart, segEnd),
              style: lineBase.copyWith(
                fontWeight: (r.bold || isHeading)
                    ? FontWeight.w700
                    : lineBase.fontWeight,
                fontStyle: r.italic ? FontStyle.italic : lineBase.fontStyle,
                decoration: r.underline
                    ? TextDecoration.underline
                    : lineBase.decoration,
              ),
            ),
          );
          cursor = segEnd;
        }
      }
      if (cursor < lineEnd) {
        children.add(
          TextSpan(text: src.substring(cursor, lineEnd), style: lineBase),
        );
      }
    }

    return TextSpan(style: base, children: children);
  }

  /// Checks whether the current selection has [predicate] active across it.
  bool selectionHasStyle(bool Function(RichFormatRun r) predicate) {
    final TextSelection sel = selection;
    if (!sel.isValid || sel.isCollapsed) return false;
    final int s = sel.start;
    final int e = sel.end;
    for (int i = s; i < e; i++) {
      final RichFormatRun? hit = _runAt(i);
      if (hit == null || !predicate(hit)) return false;
    }
    return true;
  }

  RichFormatRun? _runAt(int pos) {
    for (final RichFormatRun r in _runs) {
      if (pos >= r.start && pos < r.end) return r;
    }
    return null;
  }

  void _toggleStyle({
    required bool Function(RichFormatRun r) read,
    required RichFormatRun Function(RichFormatRun r, bool v) write,
    required VoidCallback toggleActive,
    required bool Function() isActive,
  }) {
    final TextSelection sel = selection;
    if (!sel.isValid || sel.isCollapsed) {
      toggleActive();
      notifyListeners();
      return;
    }
    final int s = sel.start.clamp(0, text.length);
    final int e = sel.end.clamp(0, text.length);
    if (s == e) return;
    final bool enable = !selectionHasStyle(read);
    _applyRangeStyle(s, e, (RichFormatRun r) => write(r, enable));
    notifyListeners();
  }

  void _applyRangeStyle(
    int rangeStart,
    int rangeEnd,
    RichFormatRun Function(RichFormatRun current) transform,
  ) {
    final Set<int> cuts = <int>{rangeStart, rangeEnd};
    for (final RichFormatRun r in _runs) {
      cuts
        ..add(r.start)
        ..add(r.end);
    }
    final List<int> pts = cuts.toList()..sort();
    final List<RichFormatRun> rebuilt = <RichFormatRun>[];
    for (int i = 0; i < pts.length - 1; i++) {
      final int a = pts[i];
      final int b = pts[i + 1];
      if (a >= b) continue;
      final RichFormatRun current =
          _runAt(a) ?? RichFormatRun(start: a, end: b);
      RichFormatRun seg = current.copyWith(start: a, end: b);
      if (a >= rangeStart && b <= rangeEnd) {
        seg = transform(seg);
      }
      if (seg.hasStyle) {
        rebuilt.add(seg);
      }
    }
    _runs = _normalizeRuns(rebuilt, text.length);
  }

  void _toggleLinePrefix(String prefix) {
    final List<String> lines = text.split('\n');
    final int idx = _currentLineIndex().clamp(0, lines.length - 1);
    if (lines[idx].startsWith(prefix)) {
      _replaceLinePrefix(idx, prefix, '');
    } else {
      _replaceLinePrefix(idx, '', prefix);
    }
  }

  void _replaceLinePrefix(int lineIndex, String remove, String add) {
    final List<String> lines = text.split('\n');
    int lineStart = 0;
    for (int i = 0; i < lineIndex; i++) {
      lineStart += lines[i].length + 1;
    }
    final int caret = selection.isValid
        ? selection.baseOffset.clamp(0, text.length)
        : text.length;
    final String updated = text.replaceRange(
      lineStart,
      lineStart + remove.length,
      add,
    );
    final int delta = add.length - remove.length;
    value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(
        offset: (caret + delta).clamp(0, updated.length),
      ),
    );
  }

  int _currentLineIndex() {
    final int caret = selection.isValid
        ? selection.baseOffset.clamp(0, text.length)
        : 0;
    int line = 0;
    for (int i = 0; i < caret && i < text.length; i++) {
      if (text.codeUnitAt(i) == 10) line++;
    }
    return line;
  }

  void _adjustForEdit(String oldText, String newText) {
    // Compute common prefix and suffix to locate exact edit window.
    int prefix = 0;
    final int minLen = oldText.length < newText.length
        ? oldText.length
        : newText.length;
    while (prefix < minLen &&
        oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
      prefix++;
    }
    int oldEnd = oldText.length;
    int newEnd = newText.length;
    while (oldEnd > prefix &&
        newEnd > prefix &&
        oldText.codeUnitAt(oldEnd - 1) == newText.codeUnitAt(newEnd - 1)) {
      oldEnd--;
      newEnd--;
    }
    final int delta = (newEnd - prefix) - (oldEnd - prefix);

    // Shift heading line indices if newlines were added or removed.
    if (oldText.substring(prefix, oldEnd).contains('\n') ||
        newText.substring(prefix, newEnd).contains('\n')) {
      int lineAtPrefix = 0;
      for (int i = 0; i < prefix; i++) {
        if (oldText.codeUnitAt(i) == 10) lineAtPrefix++;
      }
      final int removedLines =
          '\n'.allMatches(oldText.substring(prefix, oldEnd)).length;
      final int addedLines =
          '\n'.allMatches(newText.substring(prefix, newEnd)).length;
      final int lineDelta = addedLines - removedLines;
      final Set<int> nextHeadings = <int>{};
      for (final int h in _headingLines) {
        if (h < lineAtPrefix) {
          nextHeadings.add(h);
        } else if (h == lineAtPrefix && removedLines == 0) {
          nextHeadings.add(h);
        } else if (h > lineAtPrefix + removedLines) {
          nextHeadings.add(h + lineDelta);
        }
      }
      _headingLines
        ..clear()
        ..addAll(nextHeadings);
    }

    // Shift formatting runs cleanly.
    final List<RichFormatRun> shifted = <RichFormatRun>[];
    for (final RichFormatRun r in _runs) {
      if (r.end <= prefix) {
        shifted.add(r);
      } else if (r.start >= oldEnd) {
        shifted.add(r.copyWith(start: r.start + delta, end: r.end + delta));
      } else {
        final int ns = r.start < prefix ? r.start : prefix;
        final int ne = r.end > oldEnd ? r.end + delta : prefix;
        if (ne > ns) {
          shifted.add(r.copyWith(start: ns, end: ne));
        }
      }
    }

    // Apply active typing style toggles to newly inserted text.
    if (newEnd > prefix && (activeBold || activeItalic || activeUnderline)) {
      shifted.add(
        RichFormatRun(
          start: prefix,
          end: newEnd,
          bold: activeBold,
          italic: activeItalic,
          underline: activeUnderline,
        ),
      );
    }
    _runs = _normalizeRuns(shifted, newText.length);
  }

  String _serializeRange(int start, int end, {bool omitBold = false}) {
    if (end <= start) return '';
    final StringBuffer sb = StringBuffer();
    int cursor = start;
    final List<RichFormatRun> segs = _runs
        .where((RichFormatRun r) => r.end > start && r.start < end)
        .toList()
      ..sort((RichFormatRun a, RichFormatRun b) => a.start.compareTo(b.start));

    for (final RichFormatRun r in segs) {
      final int s = r.start < start ? start : r.start;
      final int e = r.end > end ? end : r.end;
      if (s > cursor) {
        sb.write(text.substring(cursor, s));
      }
      if (e > s) {
        String chunk = text.substring(s, e);
        final bool useBold = r.bold && !omitBold;
        if (r.underline) chunk = '__${chunk}__';
        if (r.italic) chunk = '*$chunk*';
        if (useBold) chunk = '**$chunk**';
        sb.write(chunk);
        cursor = e;
      }
    }
    if (cursor < end) {
      sb.write(text.substring(cursor, end));
    }
    return sb.toString();
  }

  static List<RichFormatRun> _normalizeRuns(
    List<RichFormatRun> input,
    int maxLen,
  ) {
    final List<RichFormatRun> cleaned = input
        .map(
          (RichFormatRun r) => r.copyWith(
            start: r.start.clamp(0, maxLen),
            end: r.end.clamp(0, maxLen),
          ),
        )
        .where((RichFormatRun r) => r.end > r.start && r.hasStyle)
        .toList()
      ..sort((RichFormatRun a, RichFormatRun b) => a.start.compareTo(b.start));

    final List<RichFormatRun> merged = <RichFormatRun>[];
    for (final RichFormatRun r in cleaned) {
      if (merged.isNotEmpty) {
        final RichFormatRun prev = merged.last;
        if (prev.end == r.start &&
            prev.bold == r.bold &&
            prev.italic == r.italic &&
            prev.underline == r.underline) {
          merged[merged.length - 1] = prev.copyWith(end: r.end);
          continue;
        }
      }
      merged.add(r);
    }
    return merged;
  }
}
