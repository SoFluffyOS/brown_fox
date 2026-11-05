import 'dart:typed_data';
import 'dart:ui' as ui;

/// Where the text engine's paragraph is cut between two of its lines when
/// they are drawn apart, along the line rather than at one height.
///
/// The text engine stacks its lines closer than they stand once laid out
/// where a line holds text much taller than the rest, so the glyphs of the
/// tall run reach down past the top of the next line's glyphs. A cut at one
/// height then takes the top of the next line into the tall one's draw,
/// shown as a sliver under it, and out of its own. Cut instead below the
/// glyphs of each line where they stand, by the boxes of their runs, which
/// span their fonts' ascents and descents, each line keeps its own.
abstract final class LineSeams {
  /// The cut between line [line] and the next, three numbers per stretch
  /// from left to right: where the stretch starts and ends across and how
  /// far down the cut runs there, in the text engine's paragraph. [flat] is
  /// where a cut at one height runs, kept where no glyph is near it.
  /// [aboveShift] and [belowShift] move the boxes of the two lines to where
  /// their glyphs are drawn.
  static Float64List of(
    ui.Paragraph native,
    String text,
    int line,
    double flat, {
    required double aboveShift,
    required double belowShift,
  }) {
    final above = _textBoxes(native, text, line, aboveShift);
    final below = _textBoxes(native, text, line + 1, belowShift);
    final edges = <double>{};
    for (final box in [...above, ...below]) {
      edges
        ..add(box.left)
        ..add(box.right);
    }
    final sorted = edges.toList()..sort();
    final out = <double>[];
    void add(double from, double to, double y) {
      final count = out.length;
      if (count >= 3 && out[count - 1] == y && out[count - 2] == from) {
        out[count - 2] = to;
        return;
      }
      out.addAll([from, to, y]);
    }

    var from = -_far;
    for (final edge in [...sorted, _far]) {
      if (edge <= from) continue;
      final middle = switch ((from == -_far, edge == _far)) {
        (true, _) => edge - 1,
        (_, true) => from + 1,
        _ => (from + edge) / 2,
      };
      add(from, edge, _cutAt(middle, above, below, flat));
      from = edge;
    }
    return Float64List.fromList(out);
  }

  static const double _far = 1e9;

  /// How far down the cut runs at [x], between the bottoms of the boxes of
  /// the line [above] and the tops of those [below].
  static double _cutAt(
    double x,
    List<ui.Rect> above,
    List<ui.Rect> below,
    double flat,
  ) {
    var bottom = double.negativeInfinity;
    for (final box in above) {
      if (x >= box.left && x < box.right && box.bottom > bottom) {
        bottom = box.bottom;
      }
    }
    var top = double.infinity;
    for (final box in below) {
      if (x >= box.left && x < box.right && box.top < top) top = box.top;
    }
    final hasAbove = bottom.isFinite;
    final hasBelow = top.isFinite;
    return switch ((hasAbove, hasBelow)) {
      (true, true) when bottom <= top => flat.clamp(bottom, top),
      (true, true) => (bottom + top) / 2,
      (true, false) when bottom > flat => bottom,
      (false, true) when top < flat => top,
      _ => flat,
    };
  }

  /// The boxes of the text on line [line], moved down [shift], without the
  /// boxes and edges set in it, which the paragraph does not draw.
  static List<ui.Rect> _textBoxes(
    ui.Paragraph native,
    String text,
    int line,
    double shift,
  ) {
    final range = _rangeOf(native, line);
    final out = <ui.Rect>[];
    var from = range.start;
    void flush(int to) {
      if (to <= from) return;
      for (final box in native.getBoxesForRange(from, to)) {
        if (box.right <= box.left) continue;
        out.add(
          ui.Rect.fromLTRB(
            box.left,
            box.top + shift,
            box.right,
            box.bottom + shift,
          ),
        );
      }
    }

    final end = range.end < text.length ? range.end : text.length;
    for (var index = range.start; index < end; index++) {
      if (text.codeUnitAt(index) != _objectReplacement) continue;
      flush(index);
      from = index + 1;
    }
    flush(end);
    return out;
  }

  static const int _objectReplacement = 0xFFFC;

  static ui.TextRange _rangeOf(ui.Paragraph native, int line) {
    final metrics = native.getLineMetricsAt(line);
    if (metrics == null) return ui.TextRange.empty;
    // Any offset in the line gives its range: the one at its middle is in
    // it whichever way it reads.
    final position = native.getPositionForOffset(
      ui.Offset(metrics.left + metrics.width / 2, metrics.baseline),
    );
    return native.getLineBoundary(position);
  }

  /// The area from the cut [top] down to the cut [bottom], either `null`
  /// for no cut, moved [dx] across and [dy] down.
  static ui.Path between(
    Float64List? top,
    double topFlat,
    Float64List? bottom,
    double bottomFlat,
    double dx,
    double dy,
  ) {
    final xs = <double>{-_far, _far};
    for (final cut in [top, bottom]) {
      if (cut == null) continue;
      for (var at = 0; at + 2 < cut.length; at += 3) {
        xs
          ..add(cut[at])
          ..add(cut[at + 1]);
      }
    }
    final sorted = xs.toList()..sort();
    final path = ui.Path();
    for (var index = 0; index + 1 < sorted.length; index++) {
      final from = sorted[index];
      final to = sorted[index + 1];
      final middle = switch ((from == -_far, to == _far)) {
        (true, _) => to - 1,
        (_, true) => from + 1,
        _ => (from + to) / 2,
      };
      final upper = _yAt(top, topFlat, middle);
      final lower = _yAt(bottom, bottomFlat, middle);
      if (lower <= upper) continue;
      path.addRect(
        ui.Rect.fromLTRB(from + dx, upper + dy, to + dx, lower + dy),
      );
    }
    return path;
  }

  static double _yAt(Float64List? cut, double flat, double x) {
    if (cut == null) return flat;
    for (var at = 0; at + 2 < cut.length; at += 3) {
      if (x >= cut[at] && x < cut[at + 1]) return cut[at + 2];
    }
    return flat;
  }
}
