import 'dart:math' as math;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/line_break_rules.dart';
import 'package:fluffy_render/src/layout/line_geometry.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/layout/word_face.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';

/// What breaking a paragraph into lines in Dart gave: the lines, their
/// height and the baselines of the first and the last, and the widths
/// between which the same breaks hold, each just past the nearest extent
/// the breaker compared with the width, below and above it.
typedef PlainLayout = ({
  int lines,
  double height,
  double baseline,
  double lastBaseline,
  double keepsAbove,
  double keepsBelow,
});

/// Where a greedy breaker ended its lines, and the extents nearest the width
/// it compared: the widest that fitted, with how far above it the same
/// breaks are certain, and the narrowest that did not.
typedef LineBreaks<T> = ({
  T ends,
  double fitted,
  double fitMargin,
  double overflowed,
});

/// Breaks paragraphs whose text runs in several fonts into lines in Dart:
/// code spans, bold and italic words, links in another weight, and the
/// padding of inline boxes between them. A native paragraph shapes each
/// run on its own, so nothing kerns across a change of font or a spacer; a
/// word is the sum of its pieces in their fonts, and a space counts in the
/// font it was written in. A spacer stands as a word of its own, which a
/// native paragraph may break before or after. Each line stands as tall as
/// the root inline box and the inline boxes of every run on it reach, as
/// [LineGeometry] stacks the lines of a native paragraph.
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

  /// The lines of [runs] laid out [width] wide on lines that hold at least
  /// [root] when there is one, or `null` when only a native paragraph can
  /// tell them.
  PlainLayout? layout(BoxExtent? root, List<StyledRun> runs, double width) {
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
    final ascents = <double>[];
    final descents = <double>[];
    var start = 0;
    for (final end in ends) {
      final reach = _lineReach(units, start, end, root);
      ascents.add(reach.ascent);
      descents.add(reach.descent);
      start = end;
    }
    final lines = LineGeometry.lines(ascents, descents);
    return (
      lines: ends.length,
      height: lines.height,
      baseline: lines.firstBaseline,
      lastBaseline: lines.lastBaseline,
      keepsAbove: breaks.fitted + breaks.fitMargin,
      keepsBelow: breaks.overflowed - tolerance,
    );
  }

  /// The min-content and max-content widths of [runs], rounded up to a
  /// sixty-fourth as a native paragraph's are, or `null`.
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
      final glued = position > 0 && _edgeGlued(units[position - 1], unit);
      if (glued) continue;
      if (position > 0 && !_breakable(units[position - 1], unit)) return null;
    }
    if (!_lookUp(units)) {
      refusedForWords = true;
      return null;
    }
    var widest = 0.0;
    var line = 0.0;
    var group = 0.0;
    for (var position = 0; position < units.length; position++) {
      final unit = units[position];
      final body = unit.body;
      // A box's edge and the text it touches are one piece to break by.
      final glued = position > 0 && _edgeGlued(units[position - 1], unit);
      group = switch (glued) {
        true => group + unit.lead + body,
        false => body,
      };
      if (group > widest) widest = group;
      line += unit.lead + body;
    }
    final minimum = LayoutUnit.ceilSum(widest);
    final maximum = LayoutUnit.ceilSum(line);
    if (minimum == null || maximum == null) return null;
    return (minimum, maximum);
  }

  static bool _tooClose(double extent, double width) {
    final off = (extent - width).abs();
    return off > 0 && off <= tolerance;
  }

  /// How far under the width a paragraph's one line must end to fit for
  /// certain: as far as a sum in Dart may lie from the text engine's, which
  /// a width measured in Dart and rounded up leaves at least, so text laid
  /// out at its own max-content width stays one line.
  static const double oneLineMargin = LayoutUnit.sumNoise;

  /// Whether a paragraph's only line, [extent] wide, fits [width] for
  /// certain though it is too close to call for a line that may break.
  static bool fitsAsOneLine(double extent, double width) =>
      extent <= width - oneLineMargin;

  /// The words and spacers of [runs], each word made of pieces in the fonts
  /// they were written in, or `null` when the text is not plain: it starts
  /// with a space, holds two in a row, or a character outside printable
  /// Latin-1.
  List<_Unit>? _split(List<StyledRun> runs) {
    final units = <_Unit>[];
    _Unit? word;
    WordFace? pendingSpace;
    BoxExtent? pendingReach;
    // The ends of boxes hanging after the pending space, which the space
    // before the next unit takes in.
    var pendingEdges = 0.0;
    var atStart = true;
    ({ComputedStyle style, WordFace face})? previous;
    for (final run in runs) {
      final style = run.style;
      if (run.spacer case final spacer? when run.hangs) {
        if (pendingSpace == null) return null;
        pendingEdges += spacer;
        continue;
      }
      if (run.spacer case final spacer?) {
        units.add(
          _Unit.spacer(pendingSpace, pendingReach, spacer, run.reach)
            ..edges = pendingEdges,
        );
        word = null;
        pendingSpace = null;
        pendingReach = null;
        pendingEdges = 0;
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
            word = _Unit.word(pendingSpace, pendingReach)..edges = pendingEdges;
            units.add(word);
            pendingSpace = null;
            pendingReach = null;
            pendingEdges = 0;
          }
          word.add(face, text.substring(start, index), run.reach);
          atStart = false;
        }
        if (!atEnd) {
          // A space at the start, or right after another, is not plain.
          if (atStart || pendingSpace != null) return null;
          if (units.isNotEmpty) {
            units.last
              ..after = face
              ..afterReach = run.reach;
          }
          word = null;
          pendingSpace = face;
          pendingReach = run.reach;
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
  /// spacer only at a space, as the edge of a box stays with the text it
  /// touches, between words at the space unless the line breaking rules hold
  /// the two together.
  static bool _breakable(_Unit left, _Unit right) {
    if (left.isSpacer || right.isSpacer) return right.before != null;
    return !LineBreakRules.glued(left.text, right.text);
  }

  /// Whether the edge of a box and the text it touches are [left] and
  /// [right], with no space between them.
  static bool _edgeGlued(_Unit left, _Unit right) =>
      (left.isSpacer || right.isSpacer) && right.before == null;

  /// Where each line ends, as an index past its last unit, for the greedy
  /// breaks the native paragraph makes, or `null` when one is too close to
  /// call.
  LineBreaks<List<int>>? _breakLines(List<_Unit> units, double width) {
    final firstWidth = units.first.body;
    final last = units.length - 1;
    var fitMargin = tolerance;
    if (firstWidth > width) return null;
    if (_tooClose(firstWidth, width)) {
      if (last > 0 || !fitsAsOneLine(firstWidth, width)) return null;
      fitMargin = oneLineMargin;
    }
    final ends = <int>[];
    var lineStart = 0;
    var line = firstWidth;
    var fitted = firstWidth;
    var overflowed = double.infinity;
    for (var position = 1; position <= last; position++) {
      final unit = units[position];
      final body = unit.body;
      final next = line + unit.lead + body;
      if (_tooClose(next, width)) {
        final oneLine =
            ends.isEmpty && position == last && fitsAsOneLine(next, width);
        if (!oneLine) return null;
        fitMargin = oneLineMargin;
      }
      if (next <= width) {
        line = next;
        if (next > fitted) fitted = next;
        continue;
      }
      // The unit moves down whole, with the units it is glued to, only if
      // nothing inside them may break, and only if the line may end before
      // them.
      var first = position;
      while (first > 0 && _edgeGlued(units[first - 1], units[first])) {
        first--;
      }
      if (first <= lineStart) return null;
      if (!_breakable(units[first - 1], units[first])) return null;
      var moved = units[first].body;
      for (var glued = first; glued <= position; glued++) {
        if (LineBreakRules.mayBreakInside(units[glued].text)) return null;
        if (glued > first) moved += units[glued].lead + units[glued].body;
      }
      if (moved > width || _tooClose(moved, width)) return null;
      if (next < overflowed) overflowed = next;
      if (moved > fitted) fitted = moved;
      ends.add(first);
      lineStart = first;
      line = moved;
    }
    ends.add(units.length);
    return (
      ends: ends,
      fitted: fitted,
      fitMargin: fitMargin,
      overflowed: overflowed,
    );
  }

  /// How far the line holding units [start] to [end] reaches above and
  /// below its baseline: the root box and the boxes of every run with text
  /// on it, the spaces between its units and the one it ends with, which
  /// hangs at its end, included.
  static BoxExtent _lineReach(
    List<_Unit> units,
    int start,
    int end,
    BoxExtent? root,
  ) {
    var ascent = root?.ascent ?? double.negativeInfinity;
    var descent = root?.descent ?? double.negativeInfinity;
    void include(BoxExtent? reach) {
      if (reach == null) return;
      ascent = math.max(ascent, reach.ascent);
      descent = math.max(descent, reach.descent);
    }

    for (var position = start; position < end; position++) {
      final unit = units[position];
      include(unit.reach);
      if (position > start) include(unit.beforeReach);
    }
    include(units[end - 1].afterReach);
    return (
      ascent: switch (ascent.isFinite) {
        true => ascent,
        false => 0.0,
      },
      descent: switch (descent.isFinite) {
        true => descent,
        false => 0.0,
      },
    );
  }
}

/// A word between break opportunities, made of pieces in the fonts they
/// were written in, or a spacer; with the fonts of the spaces around it.
final class _Unit {
  _Unit.word(this.before, this.beforeReach) : spacer = 0, isSpacer = false;

  _Unit.spacer(this.before, this.beforeReach, this.spacer, this.reach)
    : isSpacer = true;

  /// The font of the space before the unit, `null` when none is, and how far
  /// the boxes that space is in reach.
  final WordFace? before;
  final BoxExtent? beforeReach;

  /// How wide the ends of boxes are that hang after the space before the
  /// unit, which the space takes in.
  double edges = 0;

  /// The font of the space after it, `null` when none is, and its reach.
  WordFace? after;
  BoxExtent? afterReach;

  /// How far the boxes of the unit's text reach, or a spacer's.
  BoxExtent? reach;

  final bool isSpacer;
  final double spacer;

  final List<WordFace> faces = [];
  final List<String> pieces = [];
  final List<int> indices = [];
  final StringBuffer _text = StringBuffer();

  String get text => _text.toString();

  void add(WordFace face, String piece, BoxExtent? pieceReach) {
    reach = switch ((reach, pieceReach)) {
      (null, _) => pieceReach,
      (final known?, null) => known,
      (final known?, final added?) => (
        ascent: math.max(known.ascent, added.ascent),
        descent: math.max(known.descent, added.descent),
      ),
    };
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
    // An edge between the space and the word stops them kerning.
    if (!isSpacer && edges == 0 && identical(space, faces.first)) {
      return space.lead[indices.first];
    }
    return space.spaceAdvance + edges;
  }
}
