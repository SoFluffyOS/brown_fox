import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';

/// Lines for text with a word wider than its line, as CSS breaks them, where
/// the text engine cuts such a word wherever the line ends: it fills the
/// line the word begins on with its first letters, and it has no way to let
/// the word overflow.
///
/// A line break is forced where a space stood, written as a new line in the
/// paragraph, so every offset in the paragraph is still the offset in the
/// text. Only words of Latin, Greek and Cyrillic letters and digits are
/// handled, and only after a space, as other scripts break between their
/// letters; a word the lines cannot be forced around is left to the text
/// engine.
final class LongWordLines {
  const LongWordLines._();

  /// How many words one paragraph has forced around before it is left as it
  /// is.
  static const int _passes = 24;

  static const int _space = 0x20;
  static const int _newLine = 0x0A;
  static const int _zeroWidth = 0x200B;

  /// Whether the lines of text in [style] are forced around long words: only
  /// text that collapses its spaces or keeps its line breaks wraps at spaces
  /// alone.
  static bool handles(ComputedStyle style) => switch (style.whiteSpace) {
    Kw.normal || Kw.preLine => true,
    _ => false,
  };

  /// [first], laid out [width] wide with its words that do not fit a line
  /// broken where the line they stand on ends, for a style that breaks such
  /// a word: when it follows other words on its line it starts a line of its
  /// own first, as CSS moves it. The paragraph is [first] itself when no word
  /// moves.
  static ui.Paragraph moved(
    ParagraphScript script,
    ui.Paragraph first,
    double width,
  ) {
    final units = _unitsOf(script);
    final changes = <int, int>{};
    var current = first;
    for (var pass = 0; pass < _passes; pass++) {
      final spaceBefore = _wordStartedAfterContent(current, units);
      if (spaceBefore < 0) break;
      changes[spaceBefore] = _newLine;
      units[spaceBefore] = _newLine;
      if (!identical(current, first)) current.dispose();
      current = script.build(rewritten: changes)
        ..layout(ui.ParagraphConstraints(width: width));
    }
    if (identical(current, first)) return current;
    first.dispose();
    script.forcedBreaks = _sorted(script, changes);
    return current;
  }

  /// A paragraph of [script] laid out [layoutWidth] wide, where each word wider
  /// than [width] has a line of its own and the other words wrap at [width],
  /// as CSS lets such a word overflow its line. `null` when a long word has no
  /// space or the start of the text before it and no space or the end after
  /// it, or the lines do not settle.
  static ui.Paragraph? overflowing(
    ParagraphScript script,
    double width,
    double layoutWidth,
  ) {
    final units = _unitsOf(script);
    final changes = <int, int>{};
    final breaks = <int, int>{};
    var settled = false;
    for (var pass = 0; pass < _passes && !settled; pass++) {
      final trial = script.build(rewritten: changes)
        ..layout(ui.ParagraphConstraints(width: width));
      final word = _brokenWord(trial, units);
      if (word == null) {
        // The text is laid out wider, so every line ends where it does here.
        _forceLineEnds(trial, units, breaks);
        trial.dispose();
        settled = pass > 0;
        break;
      }
      trial.dispose();
      final (start, end) = word;
      final spaceBefore = start > 0 && units[start - 1] == _space;
      final spaceAfter = end < units.length && units[end] == _space;
      final startsLine = start == 0 || units[start - 1] == _newLine;
      final endsLine = end == units.length || units[end] == _newLine;
      if (!(startsLine || spaceBefore) || !(endsLine || spaceAfter)) {
        return null;
      }
      if (spaceBefore) breaks[start - 1] = _newLine;
      if (spaceAfter) breaks[end] = _newLine;
      // The word stands in as nothing wide, so the lines around it are those
      // the other words make.
      changes.addAll(breaks);
      for (var at = start; at < end; at++) {
        changes[at] = _zeroWidth;
      }
      for (final MapEntry(:key, :value) in changes.entries) {
        units[key] = value;
      }
    }
    if (!settled) return null;
    script.forcedBreaks = _sorted(script, breaks);
    return script.build(rewritten: breaks)
      ..layout(ui.ParagraphConstraints(width: layoutWidth));
  }

  /// The breaks [changes] forces, with those [script] ends lines beside
  /// floats at.
  static List<int> _sorted(ParagraphScript script, Map<int, int> changes) => {
    ...?script.floatPlan?.breaks,
    ...changes.keys,
  }.toList()..sort();

  /// Adds to [breaks] a new line for each space [paragraph] ends a line at.
  static void _forceLineEnds(
    ui.Paragraph paragraph,
    Uint16List units,
    Map<int, int> breaks,
  ) {
    var lineStart = 0;
    while (lineStart < units.length) {
      final lineEnd = _lineEnd(paragraph, lineStart);
      if (lineEnd <= lineStart) return;
      // A line that wrapped keeps the space it ended at, a forced one does
      // not.
      final spaceAt = switch (units[lineEnd - 1] == _space) {
        true => lineEnd - 1,
        false => lineEnd,
      };
      if (spaceAt < units.length && units[spaceAt] == _space) {
        breaks[spaceAt] = _newLine;
      }
      lineStart = _afterSpaces(units, lineEnd);
    }
  }

  /// The text of [script] as code units.
  static Uint16List _unitsOf(ParagraphScript script) =>
      Uint16List.fromList(script.plainText.codeUnits);

  /// The offset of the space before the first word that starts a line
  /// partway, after other words, and does not fit a line, `-1` when there is
  /// none or the word does not follow a space.
  static int _wordStartedAfterContent(
    ui.Paragraph paragraph,
    Uint16List units,
  ) {
    var lineStart = 0;
    while (lineStart < units.length) {
      final lineEnd = _lineEnd(paragraph, lineStart);
      if (lineEnd <= lineStart) return -1;
      if (_cutsWord(units, lineEnd)) {
        final start = _wordStart(units, lineEnd);
        final startsLine = start <= lineStart;
        if (!startsLine && units[start - 1] == _space) return start - 1;
      }
      lineStart = _afterSpaces(units, lineEnd);
    }
    return -1;
  }

  /// The first word the text engine cut across two lines, as its start and
  /// end, or `null` when no line ends inside a word.
  static (int, int)? _brokenWord(ui.Paragraph paragraph, Uint16List units) {
    var lineStart = 0;
    while (lineStart < units.length) {
      final lineEnd = _lineEnd(paragraph, lineStart);
      if (lineEnd <= lineStart) return null;
      if (_cutsWord(units, lineEnd)) {
        var end = lineEnd;
        while (end < units.length && _isWordUnit(units[end])) {
          end++;
        }
        return (_wordStart(units, lineEnd), end);
      }
      lineStart = _afterSpaces(units, lineEnd);
    }
    return null;
  }

  /// Where the next line starts after one that ends at [lineEnd]: a line's
  /// boundary leaves out the spaces and breaks that end it, and a word stood
  /// in for has no line of its own to look at.
  static int _afterSpaces(Uint16List units, int lineEnd) {
    var at = lineEnd;
    while (at < units.length && _isBlank(units[at])) {
      at++;
    }
    return at;
  }

  static bool _isBlank(int unit) =>
      unit == _space || unit == _newLine || unit == _zeroWidth;

  static int _lineEnd(ui.Paragraph paragraph, int from) =>
      paragraph.getLineBoundary(ui.TextPosition(offset: from)).end;

  static bool _cutsWord(Uint16List units, int lineEnd) =>
      lineEnd < units.length &&
      _isWordUnit(units[lineEnd - 1]) &&
      _isWordUnit(units[lineEnd]);

  static int _wordStart(Uint16List units, int inside) {
    var start = math.max(inside - 1, 0);
    while (start > 0 && _isWordUnit(units[start - 1])) {
      start--;
    }
    return start;
  }

  /// Whether [unit] is a letter or digit of a script whose words break only
  /// where the text engine finds a break point between them.
  static bool _isWordUnit(int unit) =>
      (unit >= 0x30 && unit <= 0x39) ||
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A) ||
      unit == 0x5F ||
      (unit >= 0xC0 && unit <= 0x24F && unit != 0xD7 && unit != 0xF7) ||
      (unit >= 0x370 && unit <= 0x52F);
}
