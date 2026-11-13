import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/edge_line_ends.dart';
import 'package:fluffy_render/src/layout/last_line_align.dart';
import 'package:fluffy_render/src/layout/line_plan.dart';
import 'package:fluffy_render/src/layout/line_start_spacing.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/layout/wide_lines.dart';
import 'package:fluffy_render/src/text/inline_metrics.dart';
import 'package:fluffy_render/src/text/system_fonts/emoji_presentation.dart';

/// Where the lines of a paragraph stand, as Chrome stacks them: each line
/// box reaches as far above its baseline as the most any inline box on it
/// does, and as far below, whatever the text engine rounded its own lines
/// to. Tops are in the paragraph, from its first line's top.
final class LineGeometry {
  /// [count] lines alike, each [ascent] above and [descent] below its
  /// baseline.
  LineGeometry.uniform(int count, double ascent, double descent)
    : _ascents = Float64List(count)..fillRange(0, count, ascent),
      _descents = Float64List(count)..fillRange(0, count, descent),
      _uniform = true,
      placeholderTops = Float64List(0),
      placeholderLines = Int32List(0),
      textShifts = _noShifts,
      _ink = null {
    _stack();
  }

  /// Lines of the ascents and descents given, with the tops of the
  /// placeholders on them, in the paragraph's order.
  LineGeometry.lines(
    List<double> ascents,
    List<double> descents, {
    Float64List? placeholderTops,
    Int32List? placeholderLines,
    Float64List? textShifts,
    Uint8List? ink,
  }) : _ascents = Float64List.fromList(ascents),
       _descents = Float64List.fromList(descents),
       _uniform = false,
       placeholderTops = placeholderTops ?? Float64List(0),
       placeholderLines = placeholderLines ?? Int32List(0),
       textShifts = textShifts ?? _noShifts,
       _ink = ink {
    _stack();
  }

  static final Float64List _noShifts = Float64List(0);

  final Float64List _ascents;
  final Float64List _descents;
  Float64List _tops = _noShifts;

  final bool _uniform;

  /// Whether every line is the root box alone, one pitch below the last.
  bool get uniform => _uniform && !_gapped;

  /// How far right of where the text engine put it each line stands, or
  /// `null` when none moves across.
  Float64List? _lefts;

  /// Whether a line moved down from under the line before it.
  var _gapped = false;

  /// Whether a line moved up above the line before it, to the top of a
  /// column of a multi-column container: the lines then no longer stack
  /// down the paragraph, and a point finds its line across as well.
  var _columned = false;

  /// Whether some line stands right or left of where the text engine put
  /// it, beside a float.
  bool get movesAcross => _lefts != null;

  /// How wide the missing glyph is of the break each line ends in, that
  /// the line was moved back by, or `null` when no line was.
  Float64List? _breakGlyphs;

  /// How far right of the rest of line [line] the break ending it stands:
  /// the text engine puts it where the glyphs it moved start.
  double breakGlyphOf(int line) => switch (_breakGlyphs) {
    final glyphs? when line >= 0 && line < glyphs.length => glyphs[line],
    _ => 0,
  };

  /// How far right of where the text engine put it line [line] stands.
  double leftOf(int line) => switch (_lefts) {
    null => 0,
    final lefts => lefts[line],
  };

  /// The top of each placeholder's box and its line, in placeholder order.
  final Float64List placeholderTops;
  final Int32List placeholderLines;

  /// Text drawn off its line's baseline, as the glyphs of an inline box
  /// that `vertical-align: middle` moves: the start and end of each stretch
  /// in the paragraph and how far down it is drawn, three numbers each.
  final Float64List textShifts;

  /// Which lines draw anything, one byte each, or `null` when every line
  /// may. A line of placeholders and spaces alone, as between inline
  /// blocks, draws nothing of the paragraph's own.
  final Uint8List? _ink;

  /// Whether line [line] may draw something.
  bool inked(int line) => switch (_ink) {
    null => true,
    final ink => ink[line] != 0,
  };

  /// Whether any line may draw something.
  bool get anyInk {
    final ink = _ink;
    if (ink == null) return true;
    for (var line = 0; line < ink.length; line++) {
      if (ink[line] != 0) return true;
    }
    return false;
  }

  void _stack() {
    final count = _ascents.length;
    _tops = Float64List(count + 1);
    for (var line = 0; line < count; line++) {
      _tops[line + 1] = _tops[line] + _ascents[line] + _descents[line];
    }
  }

  /// Moves the lines across and down as [perLine] has them, two numbers a
  /// line (see [LinePlan.perLine]).
  void _place(Float64List perLine) {
    var across = false;
    var drop = 0.0;
    final drops = Float64List(count);
    for (var line = 0; line < count; line++) {
      across = across || perLine[line * 2] != 0;
      if (perLine[line * 2 + 1] < 0) _columned = true;
      drop += perLine[line * 2 + 1];
      drops[line] = drop;
      _tops[line] += drop;
    }
    _tops[count] += drop;
    _gapped = drop != 0;
    if (across) {
      final lefts = Float64List(count);
      for (var line = 0; line < count; line++) {
        lefts[line] = perLine[line * 2];
      }
      _lefts = lefts;
    }
    for (var index = 0; index < placeholderTops.length; index++) {
      final line = placeholderLines[index];
      if (line < 0 || line >= count) continue;
      placeholderTops[index] += drops[line];
    }
  }

  /// Moves back the lines ended by the breaks at [breaks] in text read from
  /// the right: the text engine shapes the break that ends such a line in
  /// the text's font, whose missing glyph stands at the line's left and
  /// moves its glyphs right of where the line's metrics put them. With
  /// [readsRight] only a break after a box that reads from the right is
  /// looked at.
  static void _undoBreakGlyphs(
    Iterable<int> breaks,
    ui.Paragraph paragraph,
    Float64List perLine, {
    bool readsRight = true,
    Float64List? undone,
  }) {
    for (final at in breaks) {
      if (at <= 0) continue;
      if (readsRight) {
        final before = paragraph.getBoxesForRange(at - 1, at);
        if (before.isEmpty || before.last.direction != ui.TextDirection.rtl) {
          continue;
        }
      }
      final line = paragraph.getLineNumberAt(at - 1);
      if (line == null || line * 2 >= perLine.length) continue;
      final metrics = paragraph.getLineMetricsAt(line);
      if (metrics == null) continue;
      final start = paragraph
          .getLineBoundary(ui.TextPosition(offset: at - 1))
          .start;
      var leftmost = double.infinity;
      for (final box in paragraph.getBoxesForRange(start, at)) {
        leftmost = math.min(leftmost, box.left);
      }
      final moved = leftmost - metrics.left;
      if (moved > _breakGlyphSlack && moved.isFinite) {
        perLine[line * 2] -= moved;
        undone?[line] = moved;
      }
    }
  }

  /// How far right of its metrics a line's glyphs must stand to be moved.
  static const double _breakGlyphSlack = 0.5;

  int get count => _ascents.length;

  /// The height of all the lines.
  double get height => _tops[count];

  double topOf(int line) => _tops[line];
  double heightOf(int line) => _tops[line + 1] - _tops[line];
  double ascentOf(int line) => _ascents[line];
  double descentOf(int line) => _descents[line];
  double baselineOf(int line) => _tops[line] + _ascents[line];

  /// The first line's baseline, or 0 with no line.
  double get firstBaseline => switch (count) {
    0 => 0,
    _ => baselineOf(0),
  };

  /// The last line's baseline, or 0 with no line.
  double get lastBaseline => switch (count) {
    0 => 0,
    _ => baselineOf(count - 1),
  };

  /// The line [y] falls in, the first or last past either end.
  int lineAt(double y) {
    if (_columned) return lineAtPoint(0, y);
    var low = 0;
    var high = count - 1;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (_tops[middle] <= y) {
        low = middle;
        continue;
      }
      high = middle - 1;
    }
    return math.max(0, low);
  }

  /// The line the point [x], [y] falls in: the one [y] falls in, or, in
  /// columns, of the lines across from it the one whose column starts
  /// nearest left of [x]; the nearest line when none is across from it.
  int lineAtPoint(double x, double y) {
    if (!_columned) return lineAt(y);
    var found = -1;
    var foundLeft = double.negativeInfinity;
    var nearest = 0;
    var nearestGap = double.infinity;
    for (var line = 0; line < count; line++) {
      final top = _tops[line];
      final bottom = top + _ascents[line] + _descents[line];
      final left = leftOf(line);
      if (y >= top && y < bottom) {
        final better =
            found < 0 ||
            (left <= x && (foundLeft > x || left > foundLeft)) ||
            (foundLeft > x && left < foundLeft);
        if (better) {
          found = line;
          foundLeft = left;
        }
        continue;
      }
      final gap =
          math.min((y - top).abs(), (y - bottom).abs()) +
          math.max(0.0, left - x);
      if (gap < nearestGap) {
        nearestGap = gap;
        nearest = line;
      }
    }
    return switch (found) {
      < 0 => nearest,
      _ => found,
    };
  }

  /// Whether [other] stacks the same lines at the same places.
  bool sameAs(LineGeometry other) {
    if (other.count != count) return false;
    for (var line = 0; line <= count; line++) {
      if ((other._tops[line] - _tops[line]).abs() > 0.001) return false;
    }
    for (var line = 0; line < count; line++) {
      if (other.leftOf(line) != leftOf(line)) return false;
    }
    if (other.textShifts.length != textShifts.length) return false;
    for (var index = 0; index < textShifts.length; index++) {
      if (other.textShifts[index] != textShifts[index]) return false;
    }
    return count == 0 || (other.firstBaseline - firstBaseline).abs() <= 0.001;
  }

  /// The lines of [script] as [paragraph] broke them.
  static LineGeometry measure(ParagraphScript script, ui.Paragraph paragraph) {
    final count = paragraph.numberOfLines;
    final root = script.root;
    final geometry = switch (script.linesAreUniform) {
      true => LineGeometry.uniform(count, root.ascent, root.descent),
      false => (_LineWalk(script, paragraph, count)..walk()).finish(),
    };
    final plan = script.floatPlan;
    final rtlBreaks = script.rtlBreaks;
    final edgeEnds = script.edgeEnds;
    final spaced = LineStartSpacing.mayDiffer(script);
    final columns = script.columnPlan;
    // Lines beside floats stand in the room the floats leave them.
    final lastSide = switch (plan) {
      null => LastLineAlign.sideOf(script.blockStyle),
      _ => null,
    };
    // The lines of a paragraph laid out wider than its line box stand in
    // the line box.
    final wideSide = switch ((plan, columns, lastSide)) {
      (null, null, null) => WideLines.sideOf(script, paragraph),
      _ => null,
    };
    if (plan == null &&
        rtlBreaks.isEmpty &&
        edgeEnds.isEmpty &&
        !spaced &&
        columns == null &&
        lastSide == null &&
        wideSide == null) {
      return geometry;
    }
    final perLine = switch (plan) {
      null => Float64List(count * 2),
      final planned => planned.perLine(paragraph, count),
    };
    final undone = Float64List(count);
    if (plan != null) {
      _undoBreakGlyphs(plan.breaks, paragraph, perLine, undone: undone);
    }
    _undoBreakGlyphs(
      rtlBreaks,
      paragraph,
      perLine,
      readsRight: false,
      undone: undone,
    );
    if (edgeEnds.isNotEmpty) {
      _undoBreakGlyphs(
        edgeEnds.keys.where(script.isForcedBreak),
        paragraph,
        perLine,
        undone: undone,
      );
      EdgeLineEnds.shift(script, paragraph, perLine);
    }
    if (spaced) LineStartSpacing.shift(script, paragraph, perLine);
    if (wideSide != null) {
      WideLines.shift(script, paragraph, perLine, wideSide);
    }
    if (lastSide != null) {
      LastLineAlign.shift(script, paragraph, perLine, lastSide);
    }
    if (columns != null) {
      final shared = math.min(columns.length, perLine.length);
      for (var index = 0; index < shared; index++) {
        perLine[index] += columns[index];
      }
    }
    geometry
      .._place(perLine)
      .._breakGlyphs = undone;
    return geometry;
  }
}

/// Walks a script against the lines its paragraph broke into, lifting each
/// line to the inline boxes on it. In standards mode every line holds the
/// root box and every inline box it passes through, text or none; in quirks
/// mode only the boxes that hold text of their own on it do, the root box
/// for text of the block's own.
final class _LineWalk implements ScriptVisitor {
  _LineWalk(this.script, this.paragraph, this.count)
    : _metrics = script.metrics,
      _quirks = script.quirks,
      ascents = List.filled(count, double.negativeInfinity),
      descents = List.filled(count, double.negativeInfinity),
      _ink = Uint8List(count) {
    if (!_quirks) {
      ascents.fillRange(0, count, script.root.ascent);
      descents.fillRange(0, count, script.root.descent);
    }
  }

  final ParagraphScript script;
  final ui.Paragraph paragraph;
  final int count;
  final InlineMetrics _metrics;
  final bool _quirks;
  final List<double> ascents;
  final List<double> descents;
  final Uint8List _ink;

  /// The inline boxes open, innermost last: each one's style and own
  /// extent, how far it and those around it reach, and whether anything was
  /// put in it.
  final List<ComputedStyle?> _styles = [];
  final List<BoxExtent?> _own = [];
  final List<BoxExtent> _reach = [];
  final List<bool> _filled = [];

  /// How far down the text of each box open is drawn, those around it
  /// included.
  final List<double> _drops = [];

  /// The stretches of text drawn off the baseline, as [textShifts] keeps
  /// them.
  final List<double> _shifts = [];

  var _offset = 0;

  void walk() => script.visit(this);

  /// Placeholders in order: their line, alignment, height and offset.
  final List<int> _lines = [];
  final List<LineAlign> _aligns = [];
  final List<double> _heights = [];
  final List<double> _offsets = [];

  static const BoxExtent _nothing = (
    ascent: double.negativeInfinity,
    descent: double.negativeInfinity,
  );

  void _lift(int line, BoxExtent extent) {
    if (line < 0 || line >= count) return;
    if (extent.ascent > ascents[line]) ascents[line] = extent.ascent;
    if (extent.descent > descents[line]) descents[line] = extent.descent;
  }

  int? _lineOf(int offset) => paragraph.getLineNumberAt(offset);

  void _markFilled() {
    for (var depth = 0; depth < _filled.length; depth++) {
      _filled[depth] = true;
    }
  }

  /// The style of the innermost box open, the root's at the bottom.
  ComputedStyle? get _parentStyle {
    for (var depth = _styles.length - 1; depth >= 0; depth--) {
      if (_styles[depth] case final style?) return style;
    }
    return null;
  }

  @override
  void push(ComputedStyle? style) {
    final own = switch ((style, _parentStyle)) {
      (null, _) => null,
      (final known?, null) => _metrics.box(known),
      (final known?, final parent?) => script.inlineBox(known, parent),
    };
    final outerDrop = switch (_drops.isEmpty) {
      true => 0.0,
      false => _drops.last,
    };
    // A middle box moves down from the baseline its text would stand on.
    final drop = switch ((style, own)) {
      (final known?, final box?) => _metrics.box(known).ascent - box.ascent,
      _ => 0.0,
    };
    _drops.add(outerDrop + drop);
    _styles.add(style);
    final outer = switch (_reach.isEmpty) {
      true => _nothing,
      false => _reach.last,
    };
    _own.add(own);
    _reach.add(switch (own) {
      null => outer,
      final box => (
        ascent: math.max(outer.ascent, box.ascent),
        descent: math.max(outer.descent, box.descent),
      ),
    });
    _filled.add(false);
  }

  @override
  void pop() {
    if (_own.isEmpty) return;
    final reach = _reach.removeLast();
    _own.removeLast();
    _styles.removeLast();
    _drops.removeLast();
    final filled = _filled.removeLast();
    // An empty inline box still stands on its line in standards mode.
    if (filled || _quirks || _own.isEmpty) return;
    final offset = math.max(0, _offset - 1);
    if (_lineOf(offset) case final line?) _lift(line, reach);
  }

  @override
  void text(String text) {
    final length = text.length;
    if (length <= 0) return;
    final start = _offset;
    final first = _lineOf(start);
    // Text that runs past lines cut off by a line clamp reaches the last
    // line kept.
    final cutOff = switch (script.clampLines) {
      0 => first,
      _ when first == null => null,
      _ => count - 1,
    };
    final last = _lineOf(start + length - 1) ?? cutOff;
    _offset += length;
    _markFilled();
    if (first == null || last == null) return;
    final extent = switch (_quirks) {
      true => _innermost(),
      false => _reach.last,
    };
    // In quirks mode a line break lifts the line it ends only when nothing
    // else stood on it, as Chrome lets a <br> give its box the strut only
    // while the box has no height of its own.
    final quietBreak =
        _quirks &&
        text.codeUnitAt(0) == 0x0A &&
        ascents[first] != double.negativeInfinity;
    for (var line = first; line <= last; line++) {
      if (line == first && quietBreak) continue;
      _lift(line, extent);
    }
    if (_showsInk(text)) {
      _ink.fillRange(
        math.max(0, first),
        math.min(count, last + 1),
        1,
      );
    }
    if (script.hasUsedFonts) _liftUsedFonts(text, start);
    final drop = switch (_drops.isEmpty) {
      true => 0.0,
      false => _drops.last,
    };
    if (drop != 0) _shifts.addAll([start.toDouble(), _offset.toDouble(), drop]);
  }

  /// Whether [text] may draw on its lines: any glyph but a space or a
  /// control character does, and spaces do under a text decoration.
  bool _showsInk(String text) {
    for (var index = 0; index < text.length; index++) {
      if (text.codeUnitAt(index) > 0x20) return true;
    }
    if (script.blockStyle.decorationLine != 0) return true;
    for (final style in _styles) {
      if (style != null && style.decorationLine != 0) return true;
    }
    return false;
  }

  /// Lifts the lines that text in [text], from [start] in the paragraph,
  /// stands on where another font draws it and reaches further, as Chrome
  /// unites the fonts a text box used. A stretch of characters of one group
  /// is drawn by one font, so its first and last lines tell which lines it
  /// is on.
  void _liftUsedFonts(String text, int start) {
    final style = _parentStyle ?? script.blockStyle;
    final faced = script.hintedFaces.isNotEmpty;
    var runGroup = -1;
    String? runFace;
    var runForm = false;
    var runStart = 0;
    var runEnd = 0;
    var sampleEnd = 0;
    void flush() {
      if (runGroup < 0) return;
      final sample = text.substring(runStart, sampleEnd);
      final used = _metrics.usedFontBox(
        style,
        runGroup,
        sample,
        face: runFace,
        emoji: runForm,
      );
      runGroup = -1;
      if (used == null) return;
      final from = _lineOf(start + runStart);
      final to = _lineOf(start + runEnd - 1) ?? from;
      if (from == null || to == null) return;
      for (var line = from; line <= to; line++) {
        _lift(line, used);
      }
    }

    for (var index = 0; index < text.length; index++) {
      if (!InlineMetrics.mayFallBack(text.codeUnitAt(index))) {
        flush();
        continue;
      }
      final (codePoint, units) = ParagraphScript.codePointAt(text, index);
      final group = InlineMetrics.groupOf(codePoint);
      final face = switch (faced) {
        true => script.hintedFaceAt(start + index),
        false => null,
      };
      // An emoji is measured in the fonts it is drawn in: the color emoji
      // font ahead of the fallbacks of other text, as the paragraph draws
      // it, and ahead of every family for the form a selector asks for.
      final form = switch (face) {
        null => EmojiPresentation.of(codePoint),
        _ => script.emojiFormAt(start + index),
      };
      if (group != runGroup || face != runFace || form != runForm) {
        flush();
        runGroup = group;
        runFace = face;
        runForm = form;
        runStart = index;
        sampleEnd = index + units;
      }
      runEnd = index + units;
      index += units - 1;
    }
    flush();
  }

  /// In quirks mode text lifts its line only to the box it is in, the root
  /// box for text of the block's own.
  BoxExtent _innermost() {
    for (var depth = _own.length - 1; depth >= 0; depth--) {
      if (_own[depth] case final own?) return own;
    }
    return script.root;
  }

  @override
  void placeholder(
    double height,
    double baselineOffset,
    LineAlign align, {
    required bool spacer,
    bool raises = false,
  }) {
    final line = _lineOf(_offset) ?? -1;
    _offset += 1;
    _lines.add(line);
    _aligns.add(align);
    _heights.add(height);
    _offsets.add(baselineOffset);
    if (spacer) {
      if (!_quirks && _reach.isNotEmpty) _lift(line, _reach.last);
      if (raises) {
        _lift(line, (ascent: baselineOffset, descent: height - baselineOffset));
      }
      return;
    }
    _markFilled();
    if (!_quirks && _reach.isNotEmpty) _lift(line, _reach.last);
    if (align == LineAlign.baseline) {
      _lift(line, (ascent: baselineOffset, descent: height - baselineOffset));
    }
  }

  LineGeometry finish() {
    // A line nothing reached is as flat as an empty one.
    for (var line = 0; line < count; line++) {
      if (ascents[line] == double.negativeInfinity) ascents[line] = 0;
      if (descents[line] == double.negativeInfinity) descents[line] = 0;
    }
    // Boxes against the top or bottom of their line stretch it when taller,
    // downward from the top or upward from the bottom.
    for (var index = 0; index < _lines.length; index++) {
      final line = _lines[index];
      if (line < 0 || line >= count) continue;
      final height = _heights[index];
      switch (_aligns[index]) {
        case LineAlign.lineTop:
          descents[line] = math.max(descents[line], height - ascents[line]);
        case LineAlign.lineBottom:
          ascents[line] = math.max(ascents[line], height - descents[line]);
        case LineAlign.baseline:
          break;
      }
    }
    final geometry = LineGeometry.lines(ascents, descents);
    final tops = Float64List(_lines.length);
    final lines = Int32List(_lines.length);
    for (var index = 0; index < _lines.length; index++) {
      final line = _lines[index];
      lines[index] = line;
      if (line < 0 || line >= count) continue;
      tops[index] = switch (_aligns[index]) {
        LineAlign.baseline => geometry.baselineOf(line) - _offsets[index],
        LineAlign.lineTop => geometry.topOf(line),
        LineAlign.lineBottom =>
          geometry.topOf(line) + geometry.heightOf(line) - _heights[index],
      };
    }
    return LineGeometry.lines(
      ascents,
      descents,
      placeholderTops: tops,
      placeholderLines: lines,
      textShifts: switch (_shifts.isEmpty) {
        true => null,
        false => Float64List.fromList(_shifts),
      },
      ink: _ink,
    );
  }
}
