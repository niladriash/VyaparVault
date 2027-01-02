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

  /// Inclusive start character offset.
  final int start;

  /// Exclusive end character offset.
  final int end;

  /// Whether bold styling applies to this span.
  final bool bold;

  /// Whether italic styling applies to this span.
  final bool italic;

  /// Whether underline styling applies to this span.
  final bool underline;

  /// Whether at least one inline style flag is active.
  bool get hasStyle => bold || italic || underline;

  /// Returns a copy overriding the provided fields.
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

/// Clamps, sorts, filters empty runs, and merges adjacent identically styled runs.
List<RichFormatRun> normalizeRichFormatRuns(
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
