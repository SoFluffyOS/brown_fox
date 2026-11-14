import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';

/// `text-align-last: justify`: the last line of a paragraph and each line a
/// forced break ends are stretched to the width at their spaces, as Chrome
/// justifies them whatever `text-align` is. The text engine justifies
/// neither, so their spaces are set wider
/// ([ParagraphScript.lastLineSpaces]) and the paragraph is built again.
abstract final class LastLineJustify {
  /// Whether the last lines of [script] are justified.
  static bool applies(ParagraphScript script) =>
      script.blockStyle.keywordOf(Prop.textAlignLast) == Kw.justify;

  /// [paragraph], laid out [width] wide, with its last lines stretched to
  /// the width; itself when no line stretches. A line with no space, or
  /// lines beside floats, stay as they are.
  static ui.Paragraph stretched(
    ParagraphScript script,
    ui.Paragraph paragraph,
    double width,
  ) {
    if (!applies(script) || script.floatPlan != null) return paragraph;
    var current = paragraph;
    if (script.lastLineSpaces.isNotEmpty) {
      // Spaces set by an earlier pass are set again from the lines as they
      // stand without them.
      script.lastLineSpaces = const {};
      current = _built(script, width);
      paragraph.dispose();
    }
    final lines = _lastLines(script.plainText, current);
    if (lines.isEmpty) return current;
    final stretches = <int, double>{};
    // Set twice: a stretched space is shaped apart from the letters around
    // it, which loses their kerning, so the line laid out with them is not
    // quite as wide as the sum of its pieces.
    var laid = current;
    for (var pass = 0; pass < 2; pass++) {
      var changed = false;
      for (final (:start, :end) in lines) {
        final line = laid.getLineNumberAt(start);
        if (line == null) continue;
        final laidWidth = laid.getLineMetricsAt(line)?.width;
        if (laidWidth == null) continue;
        final spaces = _spaces(script.plainText, start, end);
        if (spaces.isEmpty) continue;
        final extra = (width - laidWidth) / spaces.length;
        final stretch = switch (pass) {
          0 => extra > _slack,
          _ => stretches.containsKey(spaces.first) && extra.abs() > _slack,
        };
        if (!stretch) continue;
        for (final at in spaces) {
          stretches[at] = math.max((stretches[at] ?? 0) + extra, 0);
        }
        changed = true;
      }
      if (!changed) break;
      script.lastLineSpaces = Map.of(stretches);
      final next = _built(script, width);
      if (!identical(laid, current)) laid.dispose();
      laid = next;
    }
    if (identical(laid, current)) return current;
    // A stretched line that wrapped again is left as the text engine had it.
    if (laid.numberOfLines != current.numberOfLines) {
      laid.dispose();
      script.lastLineSpaces = const {};
      return current;
    }
    current.dispose();
    return laid;
  }

  /// The script's paragraph with its line breaks, laid out [width] wide.
  static ui.Paragraph _built(ParagraphScript script, double width) =>
      script.build(
        rewritten: {
          for (final offset in script.forcedBreaks)
            offset: script.breakUnitAt(offset),
        },
      )..layout(ui.ParagraphConstraints(width: width));

  /// The text ranges of the last line of [paragraph] and of each line a new
  /// line of [text] ends.
  static List<({int start, int end})> _lastLines(
    String text,
    ui.Paragraph paragraph,
  ) {
    final count = paragraph.numberOfLines;
    if (count == 0 || text.isEmpty) return const [];
    final found = <int, ({int start, int end})>{};
    void add(int offset) {
      final line = paragraph.getLineNumberAt(offset);
      if (line == null || found.containsKey(line)) return;
      final range = paragraph.getLineBoundary(ui.TextPosition(offset: offset));
      found[line] = (start: range.start, end: range.end);
    }

    for (var at = 0; at < text.length; at++) {
      if (text.codeUnitAt(at) == _newLine) add(at);
    }
    add(text.length - 1);
    return [...found.values];
  }

  /// The spaces from [start] to the last of the line's other characters
  /// before [end]: those a justified line stretches.
  static List<int> _spaces(String text, int start, int end) {
    var last = math.min(end, text.length);
    while (last > start && _trails(text.codeUnitAt(last - 1))) {
      last--;
    }
    return [
      for (var at = start; at < last; at++)
        if (_stretches(text.codeUnitAt(at))) at,
    ];
  }

  static bool _stretches(int unit) => unit == _space || unit == _noBreakSpace;

  static bool _trails(int unit) =>
      unit == _space || unit == _newLine || unit == _separator;

  /// How far a line may fall short of its width and count as justified.
  static const double _slack = 0.01;

  static const int _space = 0x20;
  static const int _noBreakSpace = 0xA0;
  static const int _newLine = 0x0A;
  static const int _separator = 0x2028;
}
