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
    if (!script.mayMisorderBoxes) return null;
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
        // The edge of an inline box goes with what the box holds, which a
        // piece of its own cannot say: such a line keeps the text engine's
        // order.
        final edged = script.edgeSpacers.any(
          (spacer) => spacer >= range.start && spacer < range.end,
        );
        final lineMoves = switch (edged) {
          true => null,
          false => _orderLine(
            native,
            levels,
            range.start,
            range.end,
            placeholders,
            boxes,
            index,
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
  ) {
    final stop = end - levels.trailingSpaces(start, end);
    if (stop <= start) return null;
    final lineLevels = levels.lineLevels(start, end);
    final pieceLevels = <int>[];
    final lefts = <double>[];
    final rights = <double>[];
    var box = firstBox;
    var from = start;
    while (from < stop) {
      final isBox = box < placeholders.length && placeholders[box] == from;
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
          !(box < placeholders.length && placeholders[box] == to)) {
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
    final order = BidiLevels.visualOrder(pieceLevels);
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
