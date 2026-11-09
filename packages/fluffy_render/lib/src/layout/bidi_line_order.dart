import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/text/bidi/bidi.dart';

/// Where the pieces of a paragraph's lines stand once its boxes are ordered
/// as the Unicode Bidirectional Algorithm orders them, as Chrome orders
/// them. The text engine sets every box (an inline block, an image, a form
/// control) as if it read from the left whatever the text around it, so in
/// a line that reads from the right a box keeps its logical place while
/// the text beside it is reversed around it. Each line with a box is cut
/// into pieces, a stretch of text of one level or a single box, and the
/// pieces are laid again in the order rule L2 gives their levels; each
/// keeps the width and the glyphs the text engine shaped it with.
final class BidiLineOrder {
  BidiLineOrder._(this._moves);

  /// The pieces that move on each line, three numbers each: where the
  /// piece's left and right stand in the text engine's paragraph and how
  /// far right it moves; `null` for a line where nothing moves.
  final Map<int, Float64List> _moves;

  /// The order of [native], laid out from [script], or `null` when every
  /// box stands where the algorithm puts it.
  static BidiLineOrder? of(ParagraphScript script, ui.Paragraph native) {
    if (!script.mayMisorderBoxes) return _hangingMarks(script, native);
    final text = script.bidiText;
    final boxes = native.getBoxesForPlaceholders();
    final placeholders = <int>[];
    for (var index = 0; index < text.length; index++) {
      if (text.codeUnitAt(index) == _objectReplacement) placeholders.add(index);
    }
    // The text holds a replacement character of its own.
    if (placeholders.length != boxes.length) return null;
    final paragraphLevel = switch (script.readsRight) {
      true => 1,
      false => 0,
    };
    final levels = BidiLevels.withBoxes(text, paragraphLevel, script.boxTexts);
    if (paragraphLevel == 0 && !levels.anyOdd) return null;
    final moves = <int, Float64List>{};
    var index = 0;
    while (index < placeholders.length) {
      final at = placeholders[index];
      final line = native.getLineNumberAt(at);
      final range = native.getLineBoundary(ui.TextPosition(offset: at));
      // The boxes of the same line.
      var last = index;
      while (last + 1 < placeholders.length &&
          placeholders[last + 1] < range.end) {
        last++;
      }
      final orderable = line != null && range.start <= at && at < range.end;
      if (orderable) {
        final units = _unitsOn(script, range.start, range.end);
        final lineMoves = switch (units) {
          null => null,
          _ => _orderLine(
            native,
            levels,
            range.start,
            range.end,
            placeholders,
            boxes,
            index,
            units,
          ),
        };
        if (lineMoves != null) moves[line] = lineMoves;
      }
      index = last + 1;
    }
    if (moves.isEmpty) return null;
    return BidiLineOrder._(moves);
  }

  static const int _objectReplacement = 0xFFFC;

  static const int _zeroWidthSpace = 0x200B;

  /// The order of the lines of [native] with no box that end in a space
  /// followed by the zero-width space a line wraps at before a mark
  /// (`LineBreakRules.markSpaceWraps`), or `null` when none needs one. The
  /// text engine takes such a space for one inside the run before it, not
  /// for the whitespace a line ends with, which rule L1 sends to the end of
  /// the line at the paragraph's level: in a paragraph that reads from the
  /// right the space stood between a run of Latin words and the Arabic
  /// before it and moved the words its width aside, where Chrome lets it
  /// hang at the line's end.
  static BidiLineOrder? _hangingMarks(
    ParagraphScript script,
    ui.Paragraph native,
  ) {
    final text = script.bidiText;
    if (!text.contains('\u200B')) return null;
    final readsRight = script.readsRight;
    if (!readsRight && !BidiClass.mayReadRight(text)) return null;
    final levels = BidiLevels.resolve(text, switch (readsRight) {
      true => 1,
      false => 0,
    });
    if (!readsRight && !levels.anyOdd) return null;
    final moves = <int, Float64List>{};
    var at = 0;
    while (at < text.length) {
      final range = native.getLineBoundary(ui.TextPosition(offset: at));
      if (range.end <= at) break;
      final line = native.getLineNumberAt(at);
      if (line != null) {
        final lineMoves = _hangLine(
          native,
          text,
          levels,
          range.start,
          range.end,
          readsRight: readsRight,
        );
        if (lineMoves != null) moves[line] = lineMoves;
      }
      at = range.end;
    }
    if (moves.isEmpty) return null;
    return BidiLineOrder._(moves);
  }

  /// The moves that lay the runs of the line from [start] to [end] side by
  /// side in the order of their levels, with the whitespace the line ends
  /// in, a marked wrap among it, hanging past the line's end; `null` when
  /// the line does not end so or its runs already touch.
  static Float64List? _hangLine(
    ui.Paragraph native,
    String text,
    BidiLevels levels,
    int start,
    int end, {
    required bool readsRight,
  }) {
    final spaces = levels.trailingSpaces(start, end);
    if (spaces == 0) return null;
    final stop = end - spaces;
    if (stop <= start) return null;
    var marked = false;
    for (var index = stop; index < end; index++) {
      if (text.codeUnitAt(index) == _zeroWidthSpace) marked = true;
    }
    if (!marked) return null;
    final lineLevels = levels.lineLevels(start, end);
    final pieceLevels = <int>[];
    final lefts = <double>[];
    final rights = <double>[];
    (double, double) extent(int from, int to) {
      var left = double.infinity;
      var right = double.negativeInfinity;
      for (final piece in native.getBoxesForRange(from, to)) {
        if (piece.right <= piece.left) continue;
        if (piece.left < left) left = piece.left;
        if (piece.right > right) right = piece.right;
      }
      return (left, right);
    }

    var from = start;
    while (from < stop) {
      final level = lineLevels[from - start];
      var to = from + 1;
      while (to < stop && lineLevels[to - start] == level) {
        to++;
      }
      final (left, right) = extent(from, to);
      pieceLevels.add(level);
      lefts.add(left);
      rights.add(right);
      from = to;
    }
    var lineLeft = double.infinity;
    var lineRight = double.negativeInfinity;
    var widths = 0.0;
    for (var piece = 0; piece < lefts.length; piece++) {
      final left = lefts[piece];
      final right = rights[piece];
      if (right <= left) continue;
      widths += right - left;
      if (left < lineLeft) lineLeft = left;
      if (right > lineRight) lineRight = right;
    }
    if (widths == 0) return null;
    // Runs that touch leave nothing to close.
    if (lineRight - lineLeft - widths <= _slack) return null;
    final (spaceLeft, spaceRight) = extent(stop, end);
    if (spaceRight <= spaceLeft) return null;
    // The gap is the space, nothing else.
    final gap = lineRight - lineLeft - widths;
    if ((gap - (spaceRight - spaceLeft)).abs() > _slack) return null;
    final visual = BidiLevels.visualOrder(pieceLevels);
    final moves = <double>[];
    var x = switch (readsRight) {
      true => math.max(lineRight, spaceRight) - widths,
      false => math.min(lineLeft, spaceLeft),
    };
    for (final piece in visual) {
      final left = lefts[piece];
      final right = rights[piece];
      if (right <= left) continue;
      final shift = x - left;
      if (shift.abs() > _still) moves.addAll([left, right, shift]);
      x += right - left;
    }
    if (moves.isEmpty) return null;
    return Float64List.fromList(moves);
  }

  /// The boxes of [script] that order their text with controls of their
  /// own and stand whole on the line from [start] to [end], four offsets
  /// each as [ParagraphScript.controlledBoxes] holds them, innermost first;
  /// `null` when the line holds an edge of another box or a tab, which goes
  /// with the text beside it in a way a piece of its own cannot say, so the
  /// line keeps the text engine's order.
  static List<int>? _unitsOn(ParagraphScript script, int start, int end) {
    final edges = script.edgeSpacers;
    var any = false;
    for (final spacer in edges) {
      if (spacer >= start && spacer < end) any = true;
    }
    if (!any) return const [];
    final controlled = script.controlledBoxes;
    final units = <int>[];
    final claimed = <int>{};
    for (var at = 0; at + 3 < controlled.length; at += 4) {
      final left = controlled[at];
      final right = controlled[at + 1];
      final from = controlled[at + 2];
      final to = controlled[at + 3];
      bool onLine(int offset) => offset >= start && offset < end;
      final touches =
          onLine(left) || onLine(right) || (from < end && to > start);
      if (!touches) continue;
      final whole =
          (left < 0 || onLine(left)) &&
          (right < 0 || onLine(right)) &&
          from >= start &&
          to <= end;
      if (!whole) return null;
      units.addAll([left, right, from, to]);
      if (left >= 0) claimed.add(left);
      if (right >= 0) claimed.add(right);
    }
    for (final spacer in edges) {
      if (spacer >= start && spacer < end && !claimed.contains(spacer)) {
        return null;
      }
    }
    return units;
  }

  /// How far apart the pieces of a line may stand from touching, summed,
  /// for them to be laid again: pieces the text engine set apart or over
  /// each other are left where they are.
  static const double _slack = 0.5;

  static Float64List? _orderLine(
    ui.Paragraph native,
    BidiLevels levels,
    int start,
    int end,
    List<int> placeholders,
    List<ui.TextBox> boxes,
    int firstBox,
    List<int> units,
  ) {
    final stop = end - levels.trailingSpaces(start, end);
    if (stop <= start) return null;
    final lineLevels = levels.lineLevels(start, end);
    final pieceLevels = <int>[];
    final pieceStarts = <int>[];
    final lefts = <double>[];
    final rights = <double>[];
    var box = firstBox;
    var from = start;
    bool unitBound(int offset) {
      for (var at = 0; at + 3 < units.length; at += 4) {
        if (units[at + 2] == offset || units[at + 3] == offset) return true;
      }
      return false;
    }

    while (from < stop) {
      final isBox = box < placeholders.length && placeholders[box] == from;
      pieceStarts.add(from);
      if (isBox) {
        pieceLevels.add(lineLevels[from - start]);
        lefts.add(boxes[box].left);
        rights.add(boxes[box].right);
        box++;
        from++;
        continue;
      }
      final level = lineLevels[from - start];
      var to = from + 1;
      while (to < stop &&
          lineLevels[to - start] == level &&
          !(box < placeholders.length && placeholders[box] == to) &&
          !unitBound(to)) {
        to++;
      }
      var left = double.infinity;
      var right = double.negativeInfinity;
      for (final piece in native.getBoxesForRange(from, to)) {
        // Controls and breaks have boxes of no width wherever they fall.
        if (piece.right <= piece.left) continue;
        if (piece.left < left) left = piece.left;
        if (piece.right > right) right = piece.right;
      }
      pieceLevels.add(level);
      lefts.add(left);
      rights.add(right);
      from = to;
    }
    var anyOdd = false;
    for (final level in pieceLevels) {
      if (level.isOdd) anyOdd = true;
    }
    if (!anyOdd) return null;
    var lineLeft = double.infinity;
    var lineRight = double.negativeInfinity;
    var widths = 0.0;
    for (var piece = 0; piece < lefts.length; piece++) {
      final left = lefts[piece];
      final right = rights[piece];
      if (right <= left) continue;
      widths += right - left;
      if (left < lineLeft) lineLeft = left;
      if (right > lineRight) lineRight = right;
    }
    if (widths == 0) return null;
    if ((lineRight - lineLeft - widths).abs() > _slack) return null;
    final visual = BidiLevels.visualOrder(pieceLevels);
    final order = switch (units.isEmpty) {
      true => visual,
      false => _withEdges(visual, pieceStarts, units),
    };
    if (order == null) return null;
    final moves = <double>[];
    var x = lineLeft;
    for (final piece in order) {
      final left = lefts[piece];
      final right = rights[piece];
      if (right <= left) continue;
      final shift = x - left;
      if (shift.abs() > _still) moves.addAll([left, right, shift]);
      x += right - left;
    }
    if (moves.isEmpty) return null;
    return Float64List.fromList(moves);
  }

  /// [visual], the pieces in the order their levels give, with the edges
  /// of each of [units] taken out and put back on the sides they name of
  /// what the box holds, innermost box first; `null` when what a box holds
  /// is not laid side by side.
  static List<int>? _withEdges(
    List<int> visual,
    List<int> pieceStarts,
    List<int> units,
  ) {
    final order = List<int>.of(visual);
    final unitCount = units.length ~/ 4;
    final byWidth = List<int>.generate(unitCount, (unit) => unit)
      ..sort(
        (a, b) => (units[a * 4 + 3] - units[a * 4 + 2]).compareTo(
          units[b * 4 + 3] - units[b * 4 + 2],
        ),
      );
    int pieceAt(int offset) => pieceStarts.indexOf(offset);
    for (final unit in byWidth) {
      final at = unit * 4;
      final leftPiece = pieceAt(units[at]);
      final rightPiece = pieceAt(units[at + 1]);
      final from = units[at + 2];
      final to = units[at + 3];
      bool holds(int piece) {
        final pieceStart = pieceStarts[piece];
        return pieceStart >= from && pieceStart < to;
      }

      // An empty box keeps its edges together where the levels put them.
      if (!order.any(holds)) continue;
      order
        ..remove(leftPiece)
        ..remove(rightPiece);
      var first = -1;
      var last = -1;
      var count = 0;
      for (var place = 0; place < order.length; place++) {
        if (!holds(order[place])) continue;
        if (first < 0) first = place;
        last = place;
        count++;
      }
      if (last - first + 1 != count) return null;
      if (rightPiece >= 0) order.insert(last + 1, rightPiece);
      if (leftPiece >= 0) order.insert(first, leftPiece);
    }
    return order;
  }

  /// How little a piece may move and stay where it is.
  static const double _still = 0.001;

  /// Whether nothing on line [line] moves.
  bool stillOn(int line) => !_moves.containsKey(line);

  /// The lines on which something moves.
  Iterable<int> get lines => _moves.keys;

  /// The pieces that move on line [line], three numbers each (see
  /// [_moves]).
  Float64List movesOn(int line) => _moves[line] ?? _none;

  static final Float64List _none = Float64List(0);

  /// How far right a point at [x] in the text engine's line [line] moves.
  double shiftAt(int line, double x) {
    final moves = _moves[line];
    if (moves == null) return 0;
    for (var index = 0; index + 2 < moves.length; index += 3) {
      if (x >= moves[index] && x < moves[index + 1]) return moves[index + 2];
    }
    return 0;
  }

  /// Where a point at [x] on line [line] as laid stands in the text
  /// engine's paragraph.
  double engineX(int line, double x) {
    final moves = _moves[line];
    if (moves == null) return x;
    for (var index = 0; index + 2 < moves.length; index += 3) {
      final shift = moves[index + 2];
      if (x >= moves[index] + shift && x < moves[index + 1] + shift) {
        return x - shift;
      }
    }
    return x;
  }

  /// The stretch from [left] to [right] of the text engine's line [line],
  /// cut where its pieces part, with how far right each part moves.
  List<(double, double, double)> partsOf(int line, double left, double right) {
    final moves = _moves[line];
    if (moves == null || right <= left) {
      return [(left, right, shiftAt(line, left))];
    }
    final parts = <(double, double, double)>[];
    var x = left;
    while (x < right) {
      var shift = 0.0;
      var end = right;
      var inside = false;
      for (var index = 0; index + 2 < moves.length; index += 3) {
        final pieceLeft = moves[index];
        final pieceRight = moves[index + 1];
        if (x >= pieceLeft && x < pieceRight) {
          shift = moves[index + 2];
          if (pieceRight < end) end = pieceRight;
          inside = true;
          break;
        }
      }
      if (!inside) {
        // Up to the next piece that moves.
        for (var index = 0; index + 2 < moves.length; index += 3) {
          final pieceLeft = moves[index];
          if (pieceLeft > x && pieceLeft < end) end = pieceLeft;
        }
      }
      parts.add((x, end, shift));
      x = end;
    }
    return parts;
  }
}
