import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/float_context.dart';
import 'package:fluffy_render/src/layout/line_geometry.dart';
import 'package:fluffy_render/src/layout/line_plan.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/layout/wrap_marks.dart';
import 'package:fluffy_render/src/text/text_style_builder.dart';

/// The room the floats of a block formatting context leave the lines of
/// one run, which starts [top] down the context and spans [width] from
/// [minX] across it.
final class FloatRoom {
  FloatRoom({
    required this.floats,
    required this.top,
    required this.minX,
    required this.width,
    required this.indentShift,
    required this.lineHeight,
    this.anchored = const [],
    this.place,
    this.outerWidth,
  });

  final FloatContext floats;
  final double top;
  final double minX;

  /// The width of the block's content.
  final double width;

  /// How much narrower than [width] the lines are laid out for a hanging
  /// `text-indent`.
  final double indentShift;

  /// The height a line is taken to have before it is laid out.
  final double lineHeight;

  /// The floats met between the run's items after its first content, each
  /// with the index of the item it stands before: each is placed as the
  /// line it stands on is laid out.
  final List<(int, int)> anchored;

  /// Places a float no higher than a y in the context's coordinates.
  final void Function(int child, double at)? place;

  /// The width of a float's margin box.
  final double Function(int child)? outerWidth;

  /// Where in the paragraph each float of [anchored] stands, once known.
  List<int> anchorOffsets = const [];

  /// The floats of [anchored] placed so far.
  final Set<int> placed = {};

  /// Whether a float of [anchored] is still to be placed.
  bool get placesMore => placed.length < anchored.length;

  /// The left and right of the room a line [height] tall leaves at [y] in
  /// the run, from the content's left edge.
  (double, double) spanAt(double y, double height) {
    final (left, right) = floats.span(top + y, height, minX, minX + width);
    return (left - minX, right - minX);
  }

  /// The first bottom edge of a float below [y] in the run, `null` when
  /// none is.
  double? nextBottomBelow(double y) => switch (floats.nextBottomBelow(
    top + y,
  )) {
    null => null,
    final bottom => bottom - top,
  };

  /// Places the float [child] at [y] in the run.
  void placeAt(int child, double y) {
    placed.add(child);
    place?.call(child, top + y);
  }
}

/// Breaks the lines of a paragraph where they stand beside floats, each in
/// the room the floats leave at its own height, as Chrome lays out a line
/// in the layout opportunity it starts in: lines beside a float are
/// shortened, lines below every float take the whole width, and a line
/// with no room for its first word beside a float moves down past it.
///
/// The text engine lays out a paragraph at one width, so the lines are
/// found by laying it out at each width the floats leave and ending each
/// line found there where it wrapped (see [LinePlan]); only lines that
/// wrap at a space can be ended so.
abstract final class FloatLines {
  /// The plan for the lines of [script] beside the floats of [room], or
  /// `null` when a line beside a float wraps somewhere other than at a
  /// space, which the plan cannot end it at.
  static LinePlan? plan(ParagraphScript script, FloatRoom room) {
    final text = script.plainText;
    final length = text.length;
    final edge = _edgeOf(script.blockStyle);
    final justified =
        TextStyleBuilder.textAlign(script.blockStyle.textAlign) ==
        ui.TextAlign.justify;
    final stretches = <int, double>{};
    final stretched = <({int start, double width})>[];
    final starts = <int>[];
    final shifts = <double>[];
    final gaps = <double>[];
    final breaks = <int>[];
    ui.Paragraph? trial;
    LineGeometry? geometry;
    var trialWidth = double.nan;
    var y = 0.0;
    var start = 0;
    var gap = 0.0;
    var planned = true;

    // The trial paragraph laid out [width] wide, the lines found so far
    // ended where they were.
    ui.Paragraph layOut(double width) {
      final known = trial;
      if (known != null && trialWidth == width) return known;
      known?.dispose();
      // A justified trial stands its lines as wide as they are, which is
      // what a line ended beside a float is stretched from.
      final built = script.build(
        rewritten: {for (final at in breaks) at: LinePlan.separator},
        justify: false,
      )..layout(ui.ParagraphConstraints(width: width));
      trial = built;
      trialWidth = width;
      geometry = LineGeometry.measure(script, built);
      return built;
    }

    for (var step = 0; step < _steps && start < length; step++) {
      final belowFloats = room.top + y >= room.floats.bottom;
      if (belowFloats && !room.placesMore) {
        // Below every float the rest of the lines take the whole width.
        if (starts.isNotEmpty || gap > 0) {
          starts.add(start);
          shifts.add(0);
          gaps.add(gap);
        }
        break;
      }
      var (left, right) = room.spanAt(y, room.lineHeight);
      var paragraph = layOut(math.max(right - left - room.indentShift, 0));
      var line = paragraph.getLineNumberAt(start);
      if (line == null) break;
      // The line is as tall as what is on it, which may reach floats the
      // first guess did not.
      final height = geometry?.heightOf(line) ?? room.lineHeight;
      final (tallLeft, tallRight) = room.spanAt(y, height);
      if (tallLeft != left || tallRight != right) {
        (left, right) = (tallLeft, tallRight);
        paragraph = layOut(math.max(right - left - room.indentShift, 0));
        line = paragraph.getLineNumberAt(start);
        if (line == null) break;
      }
      final available = trialWidth;
      var lineEnd = paragraph
          .getLineBoundary(ui.TextPosition(offset: start))
          .end;
      final width = paragraph.getLineMetricsAt(line)?.width ?? 0;
      final whole = right - left >= room.width - _slack;
      final lastLine = line + 1 >= paragraph.numberOfLines;
      // The text engine fills a line with the first letters of a word too
      // wide for the next; CSS moves the word to a line of its own.
      final cut = _cutsWord(text, lineEnd, start);
      final wordStart = switch (cut) {
        true => _wordStart(text, lineEnd),
        false => lineEnd,
      };
      final movesWord =
          cut && wordStart > start && text.codeUnitAt(wordStart - 1) == _space;
      var shortened = movesWord;
      if (movesWord) lineEnd = wordStart;
      final fits =
          whole || (width <= available + _slack && (!cut || movesWord));
      if (!fits) {
        if (room.nextBottomBelow(y) case final below?) {
          gap += below - y;
          y = below;
          continue;
        }
      }
      if (!shortened && !lastLine && lineEnd < length) {
        // Only a space or a mark can be written as a break, so a line that
        // wraps elsewhere, as after a slash, ends at its last space instead.
        final ender = text.codeUnitAt(_nextStart(text, lineEnd) - 1);
        if (!_endsLine(ender) && !_isBreak(ender)) {
          final space = text.lastIndexOf(' ', lineEnd - 1);
          if (space <= start) {
            planned = false;
            break;
          }
          lineEnd = space + 1;
          shortened = true;
        }
      }
      // A float met on the line stands at its top when the line has room
      // for it after what comes before it, and below the line otherwise.
      final after = <int>[];
      var moved = false;
      for (var index = 0; index < room.anchored.length; index++) {
        final (child, _) = room.anchored[index];
        if (room.placed.contains(child)) continue;
        final at = room.anchorOffsets[index];
        final onLine = at >= start && (at < lineEnd || lineEnd >= length);
        if (!onLine) continue;
        final before = _extent(paragraph, start, at);
        final outer = room.outerWidth?.call(child) ?? 0;
        if (before + outer <= right - left + _slack) {
          room.placeAt(child, y);
          moved = true;
          break;
        }
        after.add(child);
        room.placed.add(child);
      }
      if (moved) {
        // The line is laid out again in the room left beside the float.
        for (final child in after) {
          room.placed.remove(child);
        }
        trialWidth = double.nan;
        continue;
      }
      starts.add(start);
      shifts.add(_shiftOf(edge, left, right, room.width));
      gaps.add(gap);
      gap = 0;
      y += geometry?.heightOf(line) ?? room.lineHeight;
      for (final child in after) {
        room.placeAt(child, y);
      }
      if (cut && !movesWord) {
        // A word wider than the whole line is left to the text engine at
        // the full width.
        break;
      }
      final last = lastLine && !shortened;
      if (last || lineEnd >= length) break;
      final next = _nextStart(text, lineEnd);
      // A trial that broke elsewhere is laid out again from here.
      if (shortened) trialWidth = double.nan;
      final followed = shortened || paragraph.getLineNumberAt(next) == line + 1;
      if (!followed) {
        planned = false;
        break;
      }
      final ender = text.codeUnitAt(next - 1);
      if (_isBreak(ender)) {
        // A `<br>` that clears floats starts the next line below them.
        if (script.clearBreaks[next - 1] case final side?) {
          final clearTo = room.floats.clearBottom(side) - room.top;
          if (clearTo > y) {
            gap += clearTo - y;
            y = clearTo;
          }
        }
        start = next;
        continue;
      }
      if (!_endsLine(ender)) {
        planned = false;
        break;
      }
      if (justified) {
        _stretch(text, paragraph, start, lineEnd, available, stretches);
        stretched.add((start: start, width: available));
      }
      // A line that wraps at the mark after a space before punctuation
      // (`LineBreakRules.markSpaceWraps`) ends at that space, as a line
      // wrapped at a space does: written at the mark, the separator left
      // the space before it standing on a line of its own.
      final atSpaceMark =
          ender == WrapMarks.zeroWidth &&
          next - 2 > start &&
          text.codeUnitAt(next - 2) == _space;
      breaks.add(switch (atSpaceMark) {
        true => next - 2,
        false => next - 1,
      });
      start = next;
    }
    trial?.dispose();
    if (!planned) return null;
    final plan = LinePlan(
      starts: Int32List.fromList(starts),
      shifts: Float64List.fromList(shifts),
      gaps: Float64List.fromList(gaps),
      breaks: breaks,
      stretches: stretches,
    );
    if (stretched.isNotEmpty) _fitStretches(script, plan, stretched);
    return plan;
  }

  /// Sets the stretched spaces of each line [stretched] lists so the line
  /// is as wide as its room: a stretched space is shaped apart from the
  /// letters around it, which loses their kerning, so the line laid out
  /// with them is not quite as wide as the sum of its pieces, and one a
  /// little too wide wraps its last word.
  static void _fitStretches(
    ParagraphScript script,
    LinePlan plan,
    List<({int start, double width})> stretched,
  ) {
    final outer = script.floatPlan;
    script.floatPlan = plan;
    final laid = script.build(
      rewritten: {for (final at in plan.breaks) at: LinePlan.separator},
      justify: false,
    )..layout(const ui.ParagraphConstraints(width: double.infinity));
    script.floatPlan = outer;
    for (final (:start, :width) in stretched) {
      final line = laid.getLineNumberAt(start);
      if (line == null) continue;
      final laidWidth = laid.getLineMetricsAt(line)?.width;
      if (laidWidth == null) continue;
      final end = laid.getLineBoundary(ui.TextPosition(offset: start)).end;
      final spaces = [
        for (var at = start; at < end; at++)
          if (plan.stretches.containsKey(at)) at,
      ];
      if (spaces.isEmpty) continue;
      final off = (width - laidWidth) / spaces.length;
      for (final at in spaces) {
        final extra = (plan.stretches[at] ?? 0) + off;
        plan.stretches[at] = math.max(extra, 0);
      }
    }
    laid.dispose();
  }

  /// Notes in [stretches] how much wider each space of the line from
  /// [start] to [lineEnd] of [paragraph] stands to fill [available], as a
  /// justified line Chrome wraps beside a float does.
  static void _stretch(
    String text,
    ui.Paragraph paragraph,
    int start,
    int lineEnd,
    double available,
    Map<int, double> stretches,
  ) {
    var end = lineEnd;
    while (end > start && _isSpace(text.codeUnitAt(end - 1))) {
      end--;
    }
    final spaces = [
      for (var at = start; at < end; at++)
        if (_isSpace(text.codeUnitAt(at))) at,
    ];
    if (spaces.isEmpty) return;
    final extra = (available - _extent(paragraph, start, end)) / spaces.length;
    if (extra <= _slack) return;
    for (final at in spaces) {
      stretches[at] = extra;
    }
  }

  static bool _isSpace(int unit) => unit == _space || unit == 0xA0;

  /// How many lines are planned before the rest is left at the full width.
  static const int _steps = 4096;

  /// How far a width may be off and still count as the same.
  static const double _slack = 0.01;

  static const int _space = 0x20;
  static const int _newLine = 0x0A;

  /// Where the line after one ending at [lineEnd] starts: past the spaces
  /// the line wrapped at, or the one break that ended it.
  static int _nextStart(String text, int lineEnd) {
    var at = lineEnd;
    while (at < text.length && text.codeUnitAt(at) == _space) {
      at++;
    }
    // A line wrapped between two characters ends after the mark between
    // them.
    if (at == lineEnd &&
        at < text.length &&
        text.codeUnitAt(at) == WrapMarks.zeroWidth) {
      at++;
    }
    final broke = at > 0 && _isBreak(text.codeUnitAt(at - 1));
    if (!broke && at < text.length && _isBreak(text.codeUnitAt(at))) at++;
    return at;
  }

  /// Whether a line may be ended at [unit] by writing it as a separator:
  /// a space it wrapped at, or the mark between two characters it wrapped
  /// between.
  static bool _endsLine(int unit) =>
      unit == _space || unit == WrapMarks.zeroWidth;

  static bool _isBreak(int unit) =>
      unit == _newLine || unit == LinePlan.separator;

  /// Whether the text engine ended the line from [start] to [lineEnd]
  /// inside a word, as it does with a word wider than the line.
  static bool _cutsWord(String text, int lineEnd, int start) =>
      lineEnd > start &&
      lineEnd < text.length &&
      _isWordUnit(text.codeUnitAt(lineEnd - 1)) &&
      _isWordUnit(text.codeUnitAt(lineEnd));

  /// How wide the text from [start] to [end] on one line of [paragraph]
  /// stands.
  static double _extent(ui.Paragraph paragraph, int start, int end) {
    if (end <= start) return 0;
    var left = double.infinity;
    var right = double.negativeInfinity;
    for (final box in paragraph.getBoxesForRange(start, end)) {
      left = math.min(left, box.left);
      right = math.max(right, box.right);
    }
    return switch (right > left) {
      true => right - left,
      false => 0,
    };
  }

  /// Where the word [inside] ends in starts.
  static int _wordStart(String text, int inside) {
    var at = math.max(inside - 1, 0);
    while (at > 0 && _isWordUnit(text.codeUnitAt(at - 1))) {
      at--;
    }
    return at;
  }

  static bool _isWordUnit(int unit) =>
      (unit >= 0x30 && unit <= 0x39) ||
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A) ||
      (unit >= 0xC0 && unit <= 0x24F && unit != 0xD7 && unit != 0xF7) ||
      (unit >= 0x370 && unit <= 0x52F);

  /// Which edge of its width the text engine stands a line ended by a
  /// break against: -1 the left, 1 the right, 0 the middle.
  static int _edgeOf(ComputedStyle style) {
    final readsRight = style.keywordOf(Prop.direction) == Kw.rtl;
    return switch (TextStyleBuilder.textAlign(style.textAlign)) {
      ui.TextAlign.right => 1,
      ui.TextAlign.center => 0,
      ui.TextAlign.justify when readsRight => 1,
      _ => -1,
    };
  }

  /// How far right a line laid out against [edge] of the full [width]
  /// moves to stand in the room from [left] to [right].
  static double _shiftOf(int edge, double left, double right, double width) =>
      switch (edge) {
        -1 => left,
        1 => right - width,
        _ => (left + right - width) / 2,
      };
}
