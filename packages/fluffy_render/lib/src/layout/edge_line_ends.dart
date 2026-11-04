import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';

/// Lines that wrap right after the ends of inline boxes that close after a
/// space, as `<b>word </b>next`. The text engine hangs the space and the
/// ends past the line, as it hangs spaces; Chrome takes the space out of
/// the line, which collapses there, and counts the ends as the line's
/// content, past the line's edge if need be, for its alignment as well.
///
/// The space is written as a line break, which ends the line where it did
/// and takes no room, the ends written after it take no room at the start
/// of the next line, and the line is moved by what the ends add to it.
/// Spaces kept by `pre-wrap` hang as Chrome hangs them, before the ends,
/// which the line is moved by alone.
abstract final class EdgeLineEnds {
  /// [paragraph], laid out [width] wide, with the lines that end in boxes
  /// closed after a space written as above, or [paragraph] itself when
  /// none does.
  static ui.Paragraph hung(
    ParagraphScript script,
    ui.Paragraph paragraph,
    double width,
  ) {
    final edges = script.hangingEdges;
    if (edges.isEmpty || paragraph.numberOfLines < 2) return paragraph;
    final collapses = switch (script.blockStyle.whiteSpace) {
      Kw.normal || Kw.nowrap || Kw.preLine => true,
      Kw.preWrap => false,
      _ => null,
    };
    if (collapses == null) return paragraph;
    final text = script.plainText;
    final ends = <int, double>{};
    final rewritten = <int, int>{};
    final emptied = <int>{};
    var index = 0;
    while (index < edges.length) {
      // The ends of boxes closed one inside the other follow each other.
      var last = index;
      while (last + 1 < edges.length && edges[last + 1] == edges[last] + 1) {
        last++;
      }
      final first = edges[index];
      final after = edges[last] + 1;
      index = last + 1;
      final space = first - 1;
      if (space < 0 || after >= text.length) continue;
      if (text.codeUnitAt(space) != _space) continue;
      if (script.isForcedBreak(space)) continue;
      final line = paragraph.getLineNumberAt(space);
      if (line == null) continue;
      final wraps =
          paragraph.getLineNumberAt(after) == line + 1 &&
          text.codeUnitAt(after) != _newLine &&
          paragraph.getLineNumberAt(edges[last]) == line;
      if (!wraps) continue;
      var room = 0.0;
      for (var at = first; at < after; at++) {
        for (final box in paragraph.getBoxesForRange(at, at + 1)) {
          room += box.right - box.left;
        }
        if (!collapses) continue;
        // An end is a space set as wide as the end, or a spacer where no
        // size of the font gives that.
        rewritten[at] = _zeroWidth;
        emptied.add(at);
      }
      // Kept spaces hang where they are, and the ends after them, which
      // only the line's alignment counts.
      if (!collapses) {
        ends[first] = room;
        continue;
      }
      rewritten[space] = _lineSeparator;
      ends[space] = room;
    }
    if (ends.isEmpty) return paragraph;
    if (rewritten.isEmpty) {
      script.edgeEnds = ends;
      return paragraph;
    }
    final forced = {...script.forcedBreaks, ...ends.keys}.toList()..sort();
    final changes = {
      for (final offset in script.forcedBreaks)
        offset: script.breakUnitAt(offset),
      ...rewritten,
    };
    script.rewrites.addAll(rewritten);
    script.emptied.addAll(emptied);
    final rebuilt = script.build(rewritten: changes)
      ..layout(ui.ParagraphConstraints(width: width));
    paragraph.dispose();
    script
      ..forcedBreaks = forced
      ..edgeEnds = ends;
    return rebuilt;
  }

  /// How far right of where the text engine put it each line ended by one
  /// of [EdgeLineEnds] stands, as `LineGeometry` moves lines: the text
  /// engine aligned the line without the ends of the boxes on it, Chrome
  /// aligns it with them, at its start once they make it overflow.
  static void shift(
    ParagraphScript script,
    ui.Paragraph paragraph,
    List<double> perLine,
  ) {
    final width = paragraph.width;
    final readsRight = script.readsRight;
    final align = switch (script.blockStyle.textAlign) {
      Kw.start || Kw.left || Kw.webkitLeft => _left,
      Kw.end || Kw.right || Kw.webkitRight => _right,
      Kw.center || Kw.webkitCenter => _centre,
      _ => switch (readsRight) {
        true => _right,
        false => _left,
      },
    };
    for (final MapEntry(key: at, value: room) in script.edgeEnds.entries) {
      final line = paragraph.getLineNumberAt(math.max(0, at - 1));
      if (line == null || line * 2 >= perLine.length) continue;
      final metrics = paragraph.getLineMetricsAt(line);
      if (metrics == null) continue;
      final free = width - metrics.width;
      final overflows = room > free + _slack;
      // The ends stand at the left of a line read from the right.
      final moved = switch ((align, readsRight, overflows)) {
        (_left, false, _) => 0.0,
        (_right, false, false) => -room,
        (_centre, false, false) => -room / 2,
        (_, false, true) => -free * _sideOf(align),
        (_right, true, _) => 0.0,
        (_left, true, false) => room,
        (_centre, true, false) => room / 2,
        (_, true, true) => free * (1 - _sideOf(align)),
        _ => 0.0,
      };
      perLine[line * 2] += moved + _drift(script, paragraph, at, metrics);
    }
  }

  /// How far left of where its metrics end the text engine drew the glyphs
  /// of a line read from the right that ends at [at]: it puts them as far
  /// right as the spaces hanging at its end are wide.
  static double _drift(
    ParagraphScript script,
    ui.Paragraph paragraph,
    int at,
    ui.LineMetrics metrics,
  ) {
    // A line ended by a break is moved back as `LineGeometry` moves lines
    // ended by breaks after text read from the right.
    if (!script.readsRight || script.isForcedBreak(at)) return 0;
    final text = script.plainText;
    var end = math.min(at, text.length);
    while (end > 0 && text.codeUnitAt(end - 1) == _space) {
      end--;
    }
    final start = paragraph
        .getLineBoundary(ui.TextPosition(offset: math.max(0, end - 1)))
        .start;
    if (end <= start) return 0;
    var rightmost = double.negativeInfinity;
    for (final box in paragraph.getBoxesForRange(start, end)) {
      rightmost = math.max(rightmost, box.right);
    }
    final drift = metrics.left + metrics.width - rightmost;
    if (!drift.isFinite || drift.abs() <= _driftSlack) return 0;
    return drift;
  }

  /// How far a line's glyphs may stand from its metrics and be left there.
  static const double _driftSlack = 0.5;

  /// How much of the room left a line aligned [align] puts before it.
  static double _sideOf(int align) => switch (align) {
    _right => 1,
    _centre => 0.5,
    _ => 0,
  };

  static const int _left = 0;
  static const int _right = 1;
  static const int _centre = 2;

  /// How far past its room a line may reach and still fit it.
  static const double _slack = 0.01;

  static const int _space = 0x20;
  static const int _newLine = 0x0A;
  static const int _zeroWidth = 0x200B;
  static const int _lineSeparator = 0x2028;
}
