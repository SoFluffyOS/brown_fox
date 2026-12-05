import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/line_break_rules.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/text/text_style_builder.dart';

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

  /// How much narrower than its line the widest word is when no word may
  /// be cut, leaving room for the text engine rounding its widths.
  static const double _fitSlack = 0.5;

  static const int _space = 0x20;
  static const int _newLine = 0x0A;
  static const int _zeroWidth = 0x200B;
  static const int _joiner = 0x2060;
  static const int _box = 0xFFFC;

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
  /// moves, as it is when every word fits a line: the lines are only read
  /// when one may not.
  static ui.Paragraph moved(
    ParagraphScript script,
    ui.Paragraph first,
    double width,
  ) {
    // Reading a line's ends costs the text engine the fonts of every run,
    // which most paragraphs, with no word wider than their lines, never
    // need.
    if (first.minIntrinsicWidth <= width - _fitSlack) return first;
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
    script.justifiedSpaces = const {};
    final units = _unitsOf(script);
    // The edges of inline boxes glued to a word are of it.
    final rooms = script.gluedRoomOffsets;
    final changes = <int, int>{};
    final emptied = <int>{};
    final breaks = <int, int>{};
    var settled = false;
    for (var pass = 0; pass < _passes && !settled; pass++) {
      // Every line is read, past those a line clamp keeps.
      final trial = script.build(
        rewritten: changes,
        emptied: emptied,
        clamped: false,
      )..layout(ui.ParagraphConstraints(width: width));
      final word = _brokenWord(trial, units, rooms);
      if (word == null) {
        // The text is laid out wider, so every line ends where it does here.
        forceLineEnds(trial, units, breaks);
        trial.dispose();
        settled = pass > 0;
        break;
      }
      trial.dispose();
      final (start, end) = word;
      final spaceBefore = start > 0 && units[start - 1] == _space;
      final spaceAfter = end < units.length && units[end] == _space;
      // A word after the indent the paragraph starts with starts its line.
      final startsLine =
          start == 0 ||
          units[start - 1] == _newLine ||
          (start == 1 && script.leadingIndent > 0);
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
        if (units[at] == _box) {
          emptied.add(at);
          continue;
        }
        changes[at] = _zeroWidth;
      }
      for (final MapEntry(:key, :value) in changes.entries) {
        units[key] = value;
      }
    }
    if (!settled) return null;
    script.forcedBreaks = _sorted(script, breaks);
    if (TextStyleBuilder.textAlign(script.blockStyle.textAlign) ==
        ui.TextAlign.justify) {
      _justify(script, breaks, width, layoutWidth);
    }
    return script.build(rewritten: breaks)
      ..layout(ui.ParagraphConstraints(width: layoutWidth));
  }

  /// Sets [ParagraphScript.justifiedSpaces] of [script] so each line that
  /// ends at one of [breaks] is [width] wide in the paragraph laid out
  /// [layoutWidth] wide, as Chrome justifies every line it wraps: the text
  /// engine justifies no line ended by a break. A line with no space, such
  /// as the wide word's, is left as it is. The spaces are set twice: a stretched space is shaped apart from the letters
  /// around it, which loses their kerning, so the line laid out with them
  /// is not quite as wide as the sum of its pieces.
  static void _justify(
    ParagraphScript script,
    Map<int, int> breaks,
    double width,
    double layoutWidth,
  ) {
    final text = script.plainText;
    final stretches = <int, double>{};
    for (var pass = 0; pass < 2; pass++) {
      script.justifiedSpaces = stretches;
      final laid = script.build(rewritten: breaks, justify: false)
        ..layout(ui.ParagraphConstraints(width: layoutWidth));
      var start = 0;
      while (start < text.length) {
        final end = _lineEnd(laid, start);
        if (end < start) break;
        final line = laid.getLineNumberAt(start);
        final laidWidth = switch (line) {
          final line? => laid.getLineMetricsAt(line)?.width,
          null => null,
        };
        if (laidWidth != null && breaks.containsKey(end)) {
          var last = end;
          while (last > start && _isStretchable(text.codeUnitAt(last - 1))) {
            last--;
          }
          final spaces = [
            for (var at = start; at < last; at++)
              if (_isStretchable(text.codeUnitAt(at))) at,
          ];
          final extra = switch (spaces.isEmpty) {
            true => 0.0,
            false => (width - laidWidth) / spaces.length,
          };
          final stretched = switch (pass) {
            0 => extra > _slack,
            _ => spaces.isNotEmpty && stretches.containsKey(spaces.first),
          };
          if (stretched) {
            for (final at in spaces) {
              stretches[at] = math.max((stretches[at] ?? 0) + extra, 0);
            }
          }
        }
        start = end + 1;
      }
      laid.dispose();
      if (stretches.isEmpty) break;
    }
    script.justifiedSpaces = switch (stretches.isEmpty) {
      true => const {},
      false => stretches,
    };
  }

  static bool _isStretchable(int unit) => unit == _space || unit == 0xA0;

  /// How far a line may fall short of its width and count as justified.
  static const double _slack = 0.01;

  /// The breaks [changes] forces, with those [script] ends lines beside
  /// floats at.
  static List<int> _sorted(ParagraphScript script, Map<int, int> changes) =>
      script.withRewrites({...?script.floatPlan?.breaks, ...changes.keys})
        ..sort();

  /// Adds to [breaks] a new line for each space [paragraph] ends a line at.
  static void forceLineEnds(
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
  static (int, int)? _brokenWord(
    ui.Paragraph paragraph,
    Uint16List units,
    Set<int> rooms,
  ) {
    var lineStart = 0;
    while (lineStart < units.length) {
      final lineEnd = _lineEnd(paragraph, lineStart);
      if (lineEnd <= lineStart) return null;
      if (_cutsWord(units, lineEnd) || _cutsGlued(units, lineEnd, rooms)) {
        // Punctuation that closes a word or opens one is no place to break
        // either: `WordPress:`, `(word` and `rock'n'roll` are words whole.
        var end = lineEnd;
        while (end < units.length && _inPunctuatedWord(units, end, rooms)) {
          end++;
        }
        var start = lineEnd;
        while (start > 0 && _inPunctuatedWord(units, start - 1, rooms)) {
          start--;
        }
        return (start, end);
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

  /// Whether a line ending at [lineEnd] parts a box set apart from the
  /// text it is glued to by a word joiner (see `GluedLines`), which Chrome
  /// lays out with that text as one word, or the room of an inline box's
  /// edge, at [rooms], from the word it touches.
  static bool _cutsGlued(
    Uint16List units,
    int lineEnd, [
    Set<int> rooms = const {},
  ]) =>
      lineEnd > 0 &&
      lineEnd < units.length &&
      _inWord(units, lineEnd - 1, rooms) &&
      _inWord(units, lineEnd, rooms) &&
      (_isGlue(units, lineEnd - 1, rooms) || _isGlue(units, lineEnd, rooms));

  /// Whether the unit at [at] belongs to a word: a letter or digit, a word
  /// joiner or a box one stands beside, an edge's room at [rooms], or a
  /// Hangul, kana or CJK letter a word joiner stands beside, as
  /// `word-break: keep-all` keeps such letters one word
  /// (`LineBreakRules.keepWords`).
  static bool _inWord(
    Uint16List units,
    int at, [
    Set<int> rooms = const {},
  ]) =>
      _isWordUnit(units[at]) ||
      _isGlue(units, at, rooms) ||
      _isKeptLetter(units, at);

  /// Whether the unit at [at] is a Hangul, kana or CJK letter with a word
  /// joiner beside it.
  static bool _isKeptLetter(Uint16List units, int at) {
    if (!LineBreakRules.isIdeographic(units[at])) return false;
    return (at > 0 && units[at - 1] == _joiner) ||
        (at + 1 < units.length && units[at + 1] == _joiner);
  }

  static bool _isGlue(
    Uint16List units,
    int at, [
    Set<int> rooms = const {},
  ]) => switch (units[at]) {
    _joiner => true,
    _box =>
      rooms.contains(at) ||
          (at > 0 && units[at - 1] == _joiner) ||
          (at + 1 < units.length && units[at + 1] == _joiner),
    _ => false,
  };

  /// The widest word of [script] that holds a box glued to its text, as
  /// [unwrapped], the script laid out on one line, sets it: the text engine
  /// breaks on either side of the box, so its narrowest width leaves such
  /// a word out. Zero when there is none.
  static double widestGlued(ParagraphScript script, ui.Paragraph unwrapped) {
    if (!script.gluesBoxes) return 0;
    return widestGluedIn(script.plainText, unwrapped);
  }

  /// [widestGlued] for the paragraph [unwrapped] of [text].
  static double widestGluedIn(String text, ui.Paragraph unwrapped) {
    final units = Uint16List.fromList(text.codeUnits);
    var widest = 0.0;
    var at = 0;
    while (at < units.length) {
      if (!_inWord(units, at)) {
        at++;
        continue;
      }
      final start = at;
      var glued = false;
      while (at < units.length && _inWord(units, at)) {
        glued = glued || _isGlue(units, at);
        at++;
      }
      if (!glued) continue;
      // The pieces' widths, summed: text read the other way may set them
      // apart on the line.
      var wide = 0.0;
      for (final box in unwrapped.getBoxesForRange(start, at)) {
        wide += box.right - box.left;
      }
      widest = math.max(widest, wide);
    }
    return widest;
  }

  static bool _inPunctuatedWord(
    Uint16List units,
    int at, [
    Set<int> rooms = const {},
  ]) => _inWord(units, at, rooms) || _closes(units[at]) || _opens(units[at]);

  /// Whether a line may not break before [unit], which closes what comes
  /// before it.
  static bool _closes(int unit) => switch (unit) {
    0x21 || 0x22 || 0x25 || 0x27 || 0x29 || 0x2C || 0x2E => true,
    0x3A || 0x3B || 0x3F || 0x5D || 0x7D || 0x2019 || 0x201D => true,
    _ => false,
  };

  /// Whether a line may not break after [unit], which opens what follows.
  static bool _opens(int unit) => switch (unit) {
    0x22 || 0x27 || 0x28 || 0x5B || 0x7B || 0x2018 || 0x201C => true,
    _ => false,
  };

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
