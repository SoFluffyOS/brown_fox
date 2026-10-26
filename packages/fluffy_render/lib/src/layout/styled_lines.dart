import 'dart:math' as math;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/line_break_rules.dart';
import 'package:fluffy_render/src/layout/native_lines.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/layout/word_face.dart';

/// What breaking a paragraph into lines in Dart gave: the lines, their
/// height and first baseline, and the widths between which the same breaks
/// hold, each just past the nearest extent the breaker compared with the
/// width, below and above it.
typedef PlainLayout = ({
  int lines,
  double height,
  double baseline,
  double keepsAbove,
  double keepsBelow,
});

/// Where a greedy breaker ended its lines, and the extents nearest the width
/// it compared: the widest that fitted and the narrowest that did not.
typedef LineBreaks<T> = ({T ends, double fitted, double overflowed});

/// Breaks paragraphs whose text runs in several fonts into lines in Dart:
/// code spans, bold and italic words, links in another weight, and the
/// padding of inline boxes between them. A native paragraph shapes each
/// run on its own, so nothing kerns across a change of font or a spacer; a
/// word is the sum of its pieces in their fonts, and a space counts in the
/// font it was written in. A spacer stands as a word of its own, which a
/// native paragraph may break before or after. Each line stands as tall as
/// the block's strut and every run on it, aligned on one baseline.
final class StyledLines {
  StyledLines(this._faceFor, this._budget);

  final WordFace Function(ComputedStyle style) _faceFor;
  final WordBudget _budget;

  /// Whether the last paragraph refused was refused for knowing too few of
  /// its words, which holds until more words are learned.
  bool refusedForWords = false;

  /// Whether the last paragraph refused can never be answered in Dart: its
  /// text is not plain.
  bool refusedForText = false;

  /// How close a line may come to the width before the break is left to a
  /// native paragraph.
  static const double tolerance = 0.05;

  /// The lines of [runs] in a block of [block] laid out [width] wide, or
  /// `null` when only a native paragraph can tell them. With
  /// [keepsFraction], the height adds up the lines' own ascent and descent
  /// as layout reads them, each at least [fractionStrut]'s; otherwise each line is rounded as the native
  /// paragraph rounds it.
  PlainLayout? layout(
    ComputedStyle block,
    List<StyledRun> runs,
    double width, {
    required bool keepsFraction,
    ({double ascent, double descent})? fractionStrut,
  }) {
    refusedForWords = false;
    if (_mostlyNew(runs)) {
      refusedForWords = true;
      return null;
    }
    final units = _split(runs);
    refusedForText = units == null;
    if (units == null) return null;
    if (!_lookUp(units)) {
      refusedForWords = true;
      return null;
    }
    final breaks = _breakLines(units, width);
    if (breaks == null) return null;
    final ends = breaks.ends;
    final keepsAbove = breaks.fitted + tolerance;
    final keepsBelow = breaks.overflowed - tolerance;
    final strut = _faceFor(block).strut;
    if (strut.ascent.isNaN) return null;
    var start = 0;
    var rounded = 0.0;
    var fraction = 0.0;
    var firstBox = 0.0;
    var lastBox = 0.0;
    var baseline = 0.0;
    for (var line = 0; line < ends.length; line++) {
      final end = ends[line];
      final runs = _runExtent(units, start, end);
      if (runs == null) return null;
      // The strut raises the line and moves its baseline; the fractional
      // height counts it only where layout does.
      final ascent = math.max(strut.ascent, runs.ascent);
      final descent = math.max(strut.descent, runs.descent);
      final extent = ascent + descent;
      final strutAscent = strut.ascent > runs.ascent;
      final half = (extent - extent.floorToDouble() - 0.5).abs();
      // The strut's ascent comes from the font's metrics, a hair off what
      // the native paragraph sums, which only matters at a half pixel.
      if (strutAscent && half < 0.01) return null;
      final lineHeight = WordFace.lineHeight(extent);
      final box = NativeLines.extentWithStrut(
        runs.ascent,
        runs.descent,
        fractionStrut,
      );
      if (line == 0) {
        baseline = lineHeight - descent;
        firstBox = box;
      }
      lastBox = box;
      rounded += lineHeight;
      fraction += box;
      start = end;
    }
    if (!keepsFraction) {
      return (
        lines: ends.length,
        height: rounded,
        baseline: baseline,
        keepsAbove: keepsAbove,
        keepsBelow: keepsBelow,
      );
    }
    // Layout sums the lines unless the first and last match, then it takes
    // the first for every line.
    final sameEnds = (lastBox - firstBox).abs() < 0.01;
    final height = switch (sameEnds) {
      true => firstBox * ends.length,
      false => fraction,
    };
    return (
      lines: ends.length,
      height: height,
      baseline: baseline,
      keepsAbove: keepsAbove,
      keepsBelow: keepsBelow,
    );
  }

  /// The min-content and max-content widths of [runs], rounded up as the
  /// inline layout rounds a native paragraph's, or `null`.
  (double, double)? measure(List<StyledRun> runs) {
    refusedForWords = false;
    refusedForText = false;
    final last = runs.last.text;
    if (last.isNotEmpty && last.codeUnitAt(last.length - 1) == 0x20) {
      return null;
    }
    if (_mostlyNew(runs)) {
      refusedForWords = true;
      return null;
    }
    final units = _split(runs);
    refusedForText = units == null;
    if (units == null) return null;
    for (var position = 0; position < units.length; position++) {
      final unit = units[position];
      if (LineBreakRules.mayBreakInside(unit.text)) return null;
      if (position > 0 && !_breakable(units[position - 1], unit)) return null;
    }
    if (!_lookUp(units)) {
      refusedForWords = true;
      return null;
    }
    var widest = 0.0;
    var line = 0.0;
    for (final unit in units) {
      final body = unit.body;
      if (body > widest) widest = body;
      line += unit.lead + body;
    }
    if (_nearWhole(widest) || _nearWhole(line)) return null;
    return (widest.ceilToDouble(), line.ceilToDouble());
  }

  static bool _nearWhole(double value) {
    final off = (value - value.roundToDouble()).abs();
    return off > 0 && off < tolerance;
  }

  static bool _tooClose(double extent, double width) {
    final off = (extent - width).abs();
    return off > 0 && off <= tolerance;
  }

  /// The words and spacers of [runs], each word made of pieces in the fonts
  /// they were written in, or `null` when the text is not plain: it starts
  /// with a space, holds two in a row, or a character outside printable
  /// Latin-1.
  List<_Unit>? _split(List<StyledRun> runs) {
    final units = <_Unit>[];
    _Unit? word;
    WordFace? pendingSpace;
    var atStart = true;
    ({ComputedStyle style, WordFace face})? previous;
    for (final run in runs) {
      final style = run.style;
      if (run.spacer case final spacer?) {
        units.add(_Unit.spacer(pendingSpace, spacer));
        word = null;
        pendingSpace = null;
        previous = null;
        atStart = false;
        continue;
      }
      if (style == null) return null;
      final text = run.text;
      if (!LineBreakRules.isPlain(text)) return null;
      final face = _faceFor(style);
      // Runs in one font apart only in line height may be shaped as one
      // stretch, kerned across, which words in two faces are not.
      final sameFont =
          previous != null && ParagraphScript.sameFont(previous.style, style);
      if (sameFont && !identical(previous.face, face)) return null;
      previous = (style: style, face: face);
      var start = 0;
      for (var index = 0; index <= text.length; index++) {
        final atEnd = index == text.length;
        if (!atEnd && text.codeUnitAt(index) != 0x20) continue;
        if (index > start) {
          if (word == null) {
            word = _Unit.word(pendingSpace);
            units.add(word);
            pendingSpace = null;
          }
          word.add(face, text.substring(start, index));
          atStart = false;
        }
        if (!atEnd) {
          // A space at the start, or right after another, is not plain.
          if (atStart || pendingSpace != null) return null;
          if (units.isNotEmpty) units.last.after = face;
          word = null;
          pendingSpace = face;
        }
        start = index + 1;
      }
    }
    if (!units.any((unit) => !unit.isSpacer)) return null;
    return units;
  }

  /// Words looked at to judge a paragraph before splitting it.
  static const int _sample = 16;

  /// Whether a sample of the whole words of [runs], those with a space on
  /// both sides inside one run, shows too many new ones for the paragraph
  /// to be worth splitting, once the free budget is spent.
  bool _mostlyNew(List<StyledRun> runs) {
    final warm = _budget.shapedCount < WordFace.warmWords;
    if (warm && _shortest(runs)) return false;
    var sampled = 0;
    var missing = 0;
    for (final run in runs) {
      final style = run.style;
      if (style == null) continue;
      final text = run.text;
      final face = _faceFor(style);
      var start = text.indexOf(' ');
      while (start >= 0 && sampled < _sample) {
        final end = text.indexOf(' ', start + 1);
        if (end < 0) break;
        if (end > start + 1) {
          sampled++;
          if (face.known(text.substring(start + 1, end)) == null) missing++;
        }
        start = end;
      }
      if (sampled >= _sample) break;
    }
    return sampled >= _sample ~/ 2 && missing * 4 > sampled;
  }

  /// Whether [runs] hold few enough words to learn them all while the free
  /// budget lasts, counted by their spaces.
  static bool _shortest(List<StyledRun> runs) {
    var words = 1;
    for (final run in runs) {
      final text = run.text;
      for (var index = 0; index < text.length; index++) {
        if (text.codeUnitAt(index) == 0x20) words++;
      }
      if (words > WordFace.styledWarmPieces) return false;
    }
    return true;
  }

  /// Finds every piece's widths, measuring the unknown ones when the
  /// paragraph is worth it. Returns whether all are known.
  bool _lookUp(List<_Unit> units) {
    var pieces = 0;
    for (final unit in units) {
      pieces += unit.faces.length;
    }
    final allowed = WordFace.missingAllowed(_budget, pieces);
    var missingCount = 0;
    Map<WordFace, Set<String>>? missing;
    for (final unit in units) {
      for (var piece = 0; piece < unit.faces.length; piece++) {
        final face = unit.faces[piece];
        final index = face.known(unit.pieces[piece]);
        if (index != null) {
          unit.indices[piece] = index;
          continue;
        }
        if (face.unfit(unit.pieces[piece])) return false;
        final added = ((missing ??= {})[face] ??= {}).add(unit.pieces[piece]);
        if (added) missingCount++;
        // Too many new words: shaping the paragraph natively costs less.
        if (missingCount > allowed) return false;
      }
    }
    if (missing == null) return true;
    _budget.styledLearned++;
    WordFace.learnTogether(_budget, {
      for (final MapEntry(key: face, value: strings) in missing.entries)
        face: strings.toList(),
    });
    for (final unit in units) {
      for (var piece = 0; piece < unit.faces.length; piece++) {
        if (unit.indices[piece] >= 0) continue;
        final index = unit.faces[piece].known(unit.pieces[piece]);
        if (index == null) return false;
        unit.indices[piece] = index;
      }
    }
    return true;
  }

  /// Whether a native line may end between [left] and [right]: next to a
  /// spacer always, between words at the space unless the line breaking
  /// rules hold the two together.
  static bool _breakable(_Unit left, _Unit right) {
    if (left.isSpacer || right.isSpacer) return true;
    return !LineBreakRules.glued(left.text, right.text);
  }

  /// Where each line ends, as an index past its last unit, for the greedy
  /// breaks the native paragraph makes, or `null` when one is too close to
  /// call.
  LineBreaks<List<int>>? _breakLines(List<_Unit> units, double width) {
    final firstWidth = units.first.body;
    if (firstWidth > width || _tooClose(firstWidth, width)) return null;
    final ends = <int>[];
    var line = firstWidth;
    var fitted = firstWidth;
    var overflowed = double.infinity;
    for (var position = 1; position < units.length; position++) {
      final unit = units[position];
      final body = unit.body;
      final next = line + unit.lead + body;
      if (_tooClose(next, width)) return null;
      if (next <= width) {
        line = next;
        if (next > fitted) fitted = next;
        continue;
      }
      // The unit moves down whole only if nothing inside it may break, and
      // only if the line may end before it.
      if (LineBreakRules.mayBreakInside(unit.text)) return null;
      if (!_breakable(units[position - 1], unit)) return null;
      if (body > width || _tooClose(body, width)) return null;
      if (next < overflowed) overflowed = next;
      if (body > fitted) fitted = body;
      ends.add(position);
      line = body;
    }
    ends.add(units.length);
    return (ends: ends, fitted: fitted, overflowed: overflowed);
  }

  /// The ascent and descent the runs give the line holding units [start]
  /// to [end]: the most of every run with text on it. A space the line ends
  /// with hangs past it; when its font would change the line, the line is
  /// left to a native paragraph, as is a line of nothing but spacers.
  LineExtent? _runExtent(List<_Unit> units, int start, int end) {
    var ascent = double.negativeInfinity;
    var descent = double.negativeInfinity;
    void include(WordFace face) {
      final extent = face.run;
      ascent = math.max(ascent, extent.ascent);
      descent = math.max(descent, extent.descent);
    }

    for (var position = start; position < end; position++) {
      final unit = units[position];
      unit.faces.forEach(include);
      if (position > start) {
        if (unit.before case final space?) include(space);
      }
    }
    if (ascent.isNaN || descent.isNaN || ascent.isInfinite) return null;
    if (units[end - 1].after case final space?) {
      final extent = space.run;
      final changes = extent.ascent > ascent || extent.descent > descent;
      if (changes || extent.ascent.isNaN) return null;
    }
    return (ascent: ascent, descent: descent);
  }
}

/// A word between break opportunities, made of pieces in the fonts they
/// were written in, or a spacer; with the fonts of the spaces around it.
final class _Unit {
  _Unit.word(this.before) : spacer = 0, isSpacer = false;

  _Unit.spacer(this.before, this.spacer) : isSpacer = true;

  /// The font of the space before the unit, `null` when none is.
  final WordFace? before;

  /// The font of the space after it, `null` when none is.
  WordFace? after;

  final bool isSpacer;
  final double spacer;

  final List<WordFace> faces = [];
  final List<String> pieces = [];
  final List<int> indices = [];
  final StringBuffer _text = StringBuffer();

  String get text => _text.toString();

  void add(WordFace face, String piece) {
    // Text of one font on both sides of a change of style that does not
    // touch the font is one shaped stretch.
    if (faces.isNotEmpty && identical(faces.last, face)) {
      pieces.last = pieces.last + piece;
      _text.write(piece);
      return;
    }
    faces.add(face);
    pieces.add(piece);
    indices.add(-1);
    _text.write(piece);
  }

  /// The width the unit adds to a line, without the space before it: a
  /// word's pieces, the last kerned against a space after it in the same
  /// font.
  double get body {
    if (isSpacer) return spacer;
    var width = 0.0;
    final last = faces.length - 1;
    for (var piece = 0; piece <= last; piece++) {
      width += faces[piece].bare[indices[piece]];
    }
    if (identical(after, faces[last])) {
      width += faces[last].trail[indices[last]];
    }
    return width;
  }

  /// The width of the space before the unit: kerned against a word's first
  /// letter when both are in one font, its bare advance otherwise.
  double get lead {
    final space = before;
    if (space == null) return 0;
    if (!isSpacer && identical(space, faces.first)) {
      return space.lead[indices.first];
    }
    return space.spaceAdvance;
  }
}
