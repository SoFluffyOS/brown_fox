import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';

import 'package:fluffy_render/src/layout/bidi_line_order.dart';
import 'package:fluffy_render/src/layout/ellipsis_cut.dart';
import 'package:fluffy_render/src/layout/line_geometry.dart';
import 'package:fluffy_render/src/layout/line_seams.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/layout/text_decorations.dart';
import 'package:fluffy_render/src/layout/upright_glyphs.dart';

/// A paragraph whose lines stand where [LineGeometry] puts them rather than
/// where the text engine stacked them: the engine breaks and shapes the
/// lines, and every answer about where something is vertically is moved by
/// how far its line's baseline was moved. Draw it with [paint], never with
/// `Canvas.drawParagraph`.
final class LaidParagraph implements ui.Paragraph {
  LaidParagraph(this.native, this._measure, this.script)
    : lines = _measure(native);

  /// What the paragraph was built from.
  final ParagraphScript script;

  /// The paragraph's text, a replacement character standing for each box.
  late final String text = script.plainText;

  /// The text engine's paragraph.
  final ui.Paragraph native;

  final LineGeometry Function(ui.Paragraph paragraph) _measure;

  /// Where the lines stand.
  LineGeometry lines;

  Float64List? _engineBaselines;
  Float64List? _bands;

  /// Where the pieces of lines with boxes move to stand in the order the
  /// bidirectional algorithm gives them; read once asked for.
  BidiLineOrder? _order;
  var _orderKnown = false;

  BidiLineOrder? get _bidi {
    if (_orderKnown) return _order;
    _orderKnown = true;
    return _order = BidiLineOrder.of(script, native);
  }

  /// How far every line moves, when all move alike; `null` until known, and
  /// NaN when they do not.
  double? _sharedShift;

  /// The shift all lines share, or `null` when they move by different
  /// amounts. Lines of the root box alone stand one pitch apart in the text
  /// engine too, so the first and last lines tell without reading the rest.
  double? get _shared {
    final known = _sharedShift ??= _readSharedShift();
    return switch (known.isNaN) {
      true => null,
      false => known,
    };
  }

  double _readSharedShift() {
    final count = lines.count;
    if (count == 0) return 0;
    final first = _drawnBaseline(0);
    final shift = lines.baselineOf(0) - first;
    if (count == 1) return shift;
    if (!lines.uniform) {
      final baselines = _baselines;
      for (var line = 1; line < count; line++) {
        final moved = lines.baselineOf(line) - baselines[line];
        if ((moved - shift).abs() > 0.001) return double.nan;
      }
      return shift;
    }
    final last = _drawnBaseline(count - 1);
    final lastShift = lines.baselineOf(count - 1) - last;
    return switch ((lastShift - shift).abs() <= 0.001) {
      true => shift,
      false => double.nan,
    };
  }

  /// The baseline the text engine gave each line.
  Float64List get _baselines => _engineBaselines ??= _readBaselines();

  Float64List _readBaselines() {
    final count = lines.count;
    final baselines = Float64List(count);
    for (var line = 0; line < count; line++) {
      baselines[line] = _drawnBaseline(line);
    }
    return baselines;
  }

  /// Where the text engine draws the glyphs of line [line]. It draws them
  /// on the whole pixel nearest the first line's alphabetic baseline,
  /// which the baseline its line metrics report misses on lines with boxes
  /// raised and lowered (by up to a pixel), and the lines below as far
  /// from it as their metrics say.
  double _drawnBaseline(int line) {
    final reported = native.getLineMetricsAt(line)?.baseline ?? 0;
    final first = _firstReported ??= native.getLineMetricsAt(0)?.baseline ?? 0;
    final drawn = _firstDrawn ??= (native.alphabeticBaseline + 0.5)
        .floorToDouble();
    return drawn + reported - first;
  }

  double? _firstReported;
  double? _firstDrawn;

  /// How far line [line] moves from where the text engine put it.
  double shiftOf(int line) {
    if (lines.count == 0) return 0;
    if (_shared case final shift?) return shift;
    return lines.baselineOf(line) - _baselines[line];
  }

  /// Where the text engine's line [line] gives way to the next, halfway
  /// between the two as they stand there.
  Float64List get _engineBands => _bands ??= _readBands();

  Float64List _readBands() {
    final count = lines.count;
    final bands = Float64List(count > 0 ? count - 1 : 0);
    for (var line = 0; line + 1 < count; line++) {
      final bottom = _baselines[line] + lines.descentOf(line);
      final nextTop = _baselines[line + 1] - lines.ascentOf(line + 1);
      bands[line] = (bottom + nextTop) / 2;
    }
    return bands;
  }

  /// The cuts that follow the glyphs between the text engine's lines that
  /// stand closer there than once laid out, by the line above each; none
  /// where a cut at the line's band keeps each line whole.
  Map<int, Float64List> get _seams => _lineSeams ??= _readSeams();

  Map<int, Float64List>? _lineSeams;

  Map<int, Float64List> _readSeams() {
    final count = lines.count;
    final baselines = _baselines;
    final bands = _engineBands;
    Map<int, Float64List>? seams;
    for (var line = 0; line + 1 < count; line++) {
      final pitch = baselines[line + 1] - baselines[line];
      final laid = lines.descentOf(line) + lines.ascentOf(line + 1);
      if (laid <= pitch + _seamSlack) continue;
      double drawnShift(int of) =>
          baselines[of] - (native.getLineMetricsAt(of)?.baseline ?? 0);
      (seams ??= {})[line] = LineSeams.of(
        native,
        text,
        line,
        bands[line],
        aboveShift: drawnShift(line),
        belowShift: drawnShift(line + 1),
      );
    }
    return seams ?? const {};
  }

  /// How much taller two lines may stand laid out than the text engine set
  /// them before their glyphs may cross the band between them.
  static const double _seamSlack = 0.5;

  /// The line of the text engine's paragraph [y] falls in.
  int _engineLineAt(double y) {
    final bands = _engineBands;
    var low = 0;
    var high = bands.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (bands[middle] <= y) {
        low = middle + 1;
        continue;
      }
      high = middle;
    }
    return low;
  }

  /// [y] at [x] in the lines as laid, moved back to the text engine's
  /// paragraph.
  double _engineY(double x, double y) {
    if (lines.count == 0) return y;
    if (_shared case final shift?) return y - shift;
    return y - shiftOf(lines.lineAtPoint(x, y));
  }

  /// The shift of the box of the text engine's paragraph from [top] to
  /// [bottom].
  double _shiftAt(double top, double bottom) {
    if (_shared case final shift?) return shift;
    return shiftOf(_engineLineAt((top + bottom) / 2));
  }

  ui.TextBox _moved(ui.TextBox box, double shift, [double across = 0]) =>
      ui.TextBox.fromLTRBD(
        box.left + across,
        box.top + shift,
        box.right + across,
        box.bottom + shift,
        box.direction,
      );

  /// [box] of the text engine's paragraph, moved to where its line stands.
  ui.TextBox _laidBox(ui.TextBox box) {
    if (_bidi case final order?) {
      final line = _engineLineAt((box.top + box.bottom) / 2);
      final across = order.shiftAt(line, (box.left + box.right) / 2);
      if (across != 0) box = _moved(box, 0, across);
    }
    final shift = _shiftAt(box.top, box.bottom);
    if (!lines.movesAcross) return _moved(box, shift);
    final line = _engineLineAt((box.top + box.bottom) / 2);
    // A line moved back past the missing glyph of its break leaves the
    // break, which has no width, where the glyphs it moved start.
    final across = switch (box.right == box.left) {
      true => _acrossOf(line) + lines.breakGlyphOf(line),
      false => _acrossOf(line),
    };
    return _moved(box, shift, across);
  }

  /// How far right of where the text engine put it line [line] stands.
  double _acrossOf(int line) => switch (line >= 0 && line < lines.count) {
    true => lines.leftOf(line),
    false => 0,
  };

  /// Draws the paragraph with its top left at [left], [top]. Each line's
  /// baseline lands on a whole pixel, as browsers draw text; lines the text
  /// engine spaced otherwise than they stand are each drawn on their own,
  /// clipped to their band.
  void paint(ui.Canvas canvas, double left, double top) {
    final decorations = TextDecorations.of(
      script,
      lines,
      getBoxesForRange,
      left: left,
      top: top,
      outer: outerDecorations,
      outerDrops: outerDrops,
      snap: snapBaseline,
      startsLine: (offset) =>
          native.getLineBoundary(ui.TextPosition(offset: offset)).start ==
          offset,
      shadowPass: switch (script.shadowPass) {
        final pass? => (text) => script.styles.shadows.colorIn(text, pass),
        null => null,
      },
    );
    final clamped = script.endsClamped;
    final ends = switch (clamped) {
      true => [(_clampedLine, _ellipsisCut)],
      false => overflowCuts,
    };
    final cuts = ends.any((end) => end.$2 != null);
    if (cuts) _clipToCuts(canvas, left, top, ends, toBottom: clamped);
    decorations?.paintUnder(
      canvas,
      (onto) => _paintText(onto, left, top),
    );
    _paintText(canvas, left, top);
    if (script.uprights.isNotEmpty) {
      UprightGlyphs.paint(canvas, this, script, left, top);
    }
    decorations?.paintThrough(canvas);
    if (cuts) canvas.restore();
    if (script.shadowPass == null) {
      for (final (line, cut) in ends) {
        _paintEllipsis(canvas, left, top, line, cut);
      }
    }
  }

  /// The ellipsis drawn after the last line a line clamp keeps, or where a
  /// line of a `text-overflow: ellipsis` block is cut.
  ui.Paragraph? _ellipsis;

  /// The width of the line box the lines stand in as the run was last laid
  /// out, which may differ from the width the script was built for, as for
  /// a box measured unbounded before it was sized.
  double get boxWidth => _boxWidth;
  late double _boxWidth = script.lineWidth;
  set boxWidth(double width) {
    if (width == _boxWidth) return;
    _boxWidth = width;
    _overflowCuts = null;
  }

  List<(int, double?)>? _overflowCuts;

  /// The lines of a block whose `text-overflow: ellipsis` cuts the text that
  /// overflows its line box ([boxWidth]), each with where it is cut, by the
  /// rule of a clamped last line, as Chrome cuts each such line of a
  /// `nowrap` block; a line that fits is not cut. None for text read from
  /// the right.
  List<(int, double?)> get overflowCuts =>
      _overflowCuts ??= _readOverflowCuts();

  List<(int, double?)> _readOverflowCuts() {
    if (!script.cutsOverflow) return const [];
    if (script.blockStyle.keywordOf(Prop.direction) == Kw.rtl) return const [];
    final width = (_ellipsis ??= script.buildEllipsis()).maxIntrinsicWidth;
    final cuts = <(int, double?)>[];
    for (var line = 0; line < native.numberOfLines; line++) {
      final metrics = native.getLineMetricsAt(line);
      if (metrics == null) continue;
      if (metrics.left + metrics.width <= _boxWidth + _overflowSlack) continue;
      if (EllipsisCut.of(native, line, _boxWidth, width) case final cut?) {
        cuts.add((line, cut));
      }
    }
    return cuts;
  }

  /// How far past its line box a line may end and still fit, for widths
  /// the layout rounded.
  static const double _overflowSlack = 0.01;

  int get _clampedLine => math.min(script.clampLines, native.numberOfLines) - 1;

  /// Where the clamped last line is cut for its ellipsis, read once.
  late final double? _ellipsisCut = switch (script.blockStyle.keywordOf(
    Prop.direction,
  )) {
    Kw.rtl => null,
    _ => EllipsisCut.of(
      native,
      _clampedLine,
      script.lineWidth,
      (_ellipsis ??= script.buildEllipsis()).maxIntrinsicWidth,
    ),
  };

  /// The ellipsis a line clamp ends the paragraph's last kept line in: that
  /// line and its text range, the x its text ends at, the x the ellipsis
  /// stands at (the cut, else the text's end) and its width; `null` when
  /// the paragraph ends in none, or reads from the right. The text engine
  /// draws the ellipsis itself after a line a break ends.
  ({
    int line,
    int start,
    int end,
    double lineEnd,
    double left,
    double width,
  })?
  get clampEllipsis {
    final drawn = script.endsClamped;
    final byEngine =
        !drawn && script.clampLines > 0 && native.didExceedMaxLines;
    if (!drawn && !byEngine) return null;
    if (script.blockStyle.keywordOf(Prop.direction) == Kw.rtl) return null;
    final line = _clampedLine;
    if (line < 0) return null;
    final metrics = native.getLineMetricsAt(line);
    if (metrics == null) return null;
    final range = native.getLineBoundary(
      native.getPositionForOffset(ui.Offset(metrics.left, metrics.baseline)),
    );
    // A line the text engine ends in its ellipsis is as wide as both.
    var lineEnd = metrics.left + metrics.width;
    if (byEngine) {
      lineEnd = metrics.left;
      for (final box in native.getBoxesForRange(range.start, range.end)) {
        lineEnd = math.max(lineEnd, box.right);
      }
    }
    final left = switch (drawn) {
      true => _ellipsisCut ?? lineEnd,
      false => lineEnd,
    };
    return (
      line: line,
      start: range.start,
      end: range.end,
      lineEnd: lineEnd,
      left: left,
      width: (_ellipsis ??= script.buildEllipsis()).maxIntrinsicWidth,
    );
  }

  /// Clips what is drawn of each line of [ends] that is cut to before its
  /// cut, the other lines whole; with [toBottom] the band of a cut line
  /// reaches down to the clip's bottom, as below a clamped last line.
  void _clipToCuts(
    ui.Canvas canvas,
    double left,
    double top,
    List<(int, double?)> ends, {
    required bool toBottom,
  }) {
    final bounds = canvas.getLocalClipBounds();
    final path = ui.Path();
    var from = bounds.top;
    for (final (line, cut) in ends) {
      if (cut == null) continue;
      final lineTop = math.max(from, top + lines.topOf(line));
      final lineBottom = switch (toBottom) {
        true => bounds.bottom,
        false => math.max(lineTop, top + lines.topOf(line + 1)),
      };
      path
        ..addRect(ui.Rect.fromLTRB(bounds.left, from, bounds.right, lineTop))
        ..addRect(
          ui.Rect.fromLTRB(bounds.left, lineTop, left + cut, lineBottom),
        );
      from = lineBottom;
    }
    if (from < bounds.bottom) {
      path.addRect(
        ui.Rect.fromLTRB(bounds.left, from, bounds.right, bounds.bottom),
      );
    }
    canvas
      ..save()
      ..clipPath(path);
  }

  void _paintEllipsis(
    ui.Canvas canvas,
    double left,
    double top,
    int line,
    double? cut,
  ) {
    final metrics = native.getLineMetricsAt(line);
    if (metrics == null) return;
    final ellipsis = _ellipsis ??= script.buildEllipsis();
    canvas.drawParagraph(
      ellipsis,
      ui.Offset(
        left + (cut ?? metrics.left + metrics.width),
        top + lines.baselineOf(line) - ellipsis.alphabeticBaseline,
      ),
    );
  }

  /// The decorating boxes around the block whose lines run through its
  /// text too, outermost first: decorations reach into blocks in the flow.
  List<ComputedStyle> outerDecorations = const [];

  /// How far below the paragraph's baseline each of [outerDecorations]
  /// draws its lines: the text of a box `vertical-align` raises or lowers
  /// is decorated from the baseline of the boxes around it, as Chrome
  /// draws it.
  List<double> outerDrops = const [];

  void _paintText(ui.Canvas canvas, double left, double top) {
    final order = _bidi;
    if (lines.textShifts.isEmpty && order == null) {
      _paintLines(canvas, left, top);
      return;
    }
    // Text an inline box moves off the baseline, and pieces of a line the
    // bidirectional order moves along it, are cut out of the paragraph and
    // drawn again moved, within their own boxes.
    final textCuts = _shiftedCuts(left, top);
    final pieceCuts = _orderedCuts(left, top);
    canvas.save();
    for (final (rect, _, _) in textCuts) {
      canvas.clipRect(rect, clipOp: ui.ClipOp.difference);
    }
    for (final (rect, _) in pieceCuts) {
      canvas.clipRect(rect, clipOp: ui.ClipOp.difference);
    }
    _paintLines(canvas, left, top);
    canvas.restore();
    for (final (rect, across) in pieceCuts) {
      canvas
        ..save()
        ..clipRect(rect.shift(ui.Offset(across, 0)));
      for (final (text, _, _) in textCuts) {
        canvas.clipRect(
          text.shift(ui.Offset(across, 0)),
          clipOp: ui.ClipOp.difference,
        );
      }
      _paintLines(canvas, left + across, top);
      canvas.restore();
    }
    for (final (rect, across, drop) in textCuts) {
      canvas
        ..save()
        ..clipRect(rect.shift(ui.Offset(across, drop)));
      _paintLines(canvas, left + across, top + drop);
      canvas.restore();
    }
  }

  /// Where each stretch of text drawn off the baseline stands when the
  /// paragraph is drawn at [left], [top]: across its boxes in the text
  /// engine's paragraph, down the band of its line, with how far it moves
  /// across and down.
  List<(ui.Rect, double, double)> _shiftedCuts(double left, double top) {
    final shifts = lines.textShifts;
    final order = _bidi;
    final cuts = <(ui.Rect, double, double)>[];
    for (var index = 0; index + 2 < shifts.length; index += 3) {
      final start = shifts[index].toInt();
      final end = shifts[index + 1].toInt();
      final drop = shifts[index + 2];
      for (final box in native.getBoxesForRange(start, end)) {
        final line = _engineLineAt((box.top + box.bottom) / 2);
        if (line >= lines.count) continue;
        final lineTop = top + lines.topOf(line);
        final across = lines.leftOf(line);
        final parts = switch (order) {
          final order? => order.partsOf(line, box.left, box.right),
          null => [(box.left, box.right, 0.0)],
        };
        for (final (partLeft, partRight, moved) in parts) {
          cuts.add((
            ui.Rect.fromLTRB(
              left + across + partLeft,
              lineTop,
              left + across + partRight,
              lineTop + lines.heightOf(line),
            ),
            moved,
            drop,
          ));
        }
      }
    }
    return cuts;
  }

  /// Where each piece the bidirectional order moves stands as the text
  /// engine draws it when the paragraph is drawn at [left], [top], down the
  /// band of its line, with how far right it moves.
  List<(ui.Rect, double)> _orderedCuts(double left, double top) {
    final order = _bidi;
    if (order == null) return const [];
    final cuts = <(ui.Rect, double)>[];
    final count = lines.count;
    for (final line in order.lines) {
      if (line >= count) continue;
      // The first and last lines reach as far as their glyphs may.
      final lineTop = switch (line) {
        0 => -1e9,
        _ => top + lines.topOf(line),
      };
      final lineBottom = switch (line == count - 1) {
        true => 1e9,
        false => top + lines.topOf(line) + lines.heightOf(line),
      };
      final across = left + lines.leftOf(line);
      final moves = order.movesOn(line);
      for (var index = 0; index + 2 < moves.length; index += 3) {
        cuts.add((
          ui.Rect.fromLTRB(
            across + moves[index],
            lineTop,
            across + moves[index + 1],
            lineBottom,
          ),
          moves[index + 2],
        ));
      }
    }
    return cuts;
  }

  void _paintLines(ui.Canvas canvas, double left, double top) {
    final count = lines.count;
    if (count == 0) {
      draws++;
      canvas.drawParagraph(native, ui.Offset(left, top));
      return;
    }
    if (!lines.anyInk) return;
    final across = lines.movesAcross;
    // With every line moved alike and whole pixels between baselines, one
    // rounding serves them all.
    if (_shared case final shift? when !across) {
      final pitchWhole = switch (lines.uniform) {
        true => _isWhole(lines.heightOf(0)),
        false => _wholeApart(),
      };
      if (pitchWhole) {
        final baseline = top + lines.baselineOf(0);
        draws++;
        canvas.drawParagraph(
          native,
          ui.Offset(left, snapBaseline(baseline) - baseline + top + shift),
        );
        return;
      }
    }
    double drop(int line) =>
        snapBaseline(top + lines.baselineOf(line)) - _baselines[line];
    final first = drop(0);
    var together = !across;
    for (var line = 1; line < count && together; line++) {
      together = (drop(line) - first).abs() < 0.001;
    }
    if (together) {
      draws++;
      canvas.drawParagraph(native, ui.Offset(left, first));
      return;
    }
    // Each draw of the paragraph walks all its lines, so lines are drawn
    // together where they move alike, and lines that draw nothing, or lie
    // outside what the canvas shows, are not drawn at all.
    final bands = _engineBands;
    final shown = canvas.getLocalClipBounds();
    var line = 0;
    while (line < count) {
      if (!lines.inked(line)) {
        line++;
        continue;
      }
      final y = drop(line);
      final x = lines.leftOf(line);
      var last = line;
      while (last + 1 < count &&
          lines.inked(last + 1) &&
          (drop(last + 1) - y).abs() < 0.001 &&
          lines.leftOf(last + 1) == x) {
        last++;
      }
      final from = switch (line) {
        0 => -1e9,
        _ => bands[line - 1] + y,
      };
      final to = switch (last == count - 1) {
        true => 1e9,
        false => bands[last] + y,
      };
      final group = line;
      line = last + 1;
      final outside = to < shown.top || from > shown.bottom;
      if (outside) continue;
      final seams = _seams;
      final upper = seams[group - 1];
      final lower = seams[last];
      canvas.save();
      if (upper == null && lower == null) {
        canvas.clipRect(ui.Rect.fromLTRB(-1e9, from, 1e9, to));
      } else {
        canvas.clipPath(
          LineSeams.between(
            upper,
            from - y,
            lower,
            to - y,
            left + x,
            y,
          ),
          doAntiAlias: false,
        );
      }
      canvas
        ..drawParagraph(native, ui.Offset(left + x, y))
        ..restore();
      draws++;
    }
  }

  /// Where a baseline laid out at [baseline] is drawn: on a whole pixel of
  /// the screen, which the layout already laid it out in.
  double snapBaseline(double baseline) {
    final scale = script.styles.deviceScale;
    if (scale == 1) return baseline.roundToDouble();
    return (baseline * scale).roundToDouble() / scale;
  }

  /// How many times laid paragraphs were handed to the canvas, for tests
  /// that keep the number down: each draw walks every line.
  static int draws = 0;

  /// Where within a pixel each line's baseline falls, without repeats,
  /// which with where the paragraph starts within a pixel is all that
  /// decides how [paint] rounds its lines (see
  /// [TextPictureCache.shiftBetween]): empty when it draws the text
  /// engine's paragraph as it lies, `null` when text an inline box moves is
  /// cut out at a place that depends on more.
  Float64List? get baselinePhases {
    if (lines.textShifts.isNotEmpty || _bidi != null) return null;
    final phases = <double>[];
    for (var line = 0; line < lines.count; line++) {
      final baseline = lines.baselineOf(line);
      final phase = baseline - baseline.floorToDouble();
      if (!phases.contains(phase)) phases.add(phase);
    }
    return Float64List.fromList(phases);
  }

  static bool _isWhole(double value) =>
      (value - value.roundToDouble()).abs() < 0.001;

  /// Whether every baseline stands a whole number of pixels below the
  /// first.
  bool _wholeApart() {
    final first = lines.baselineOf(0);
    for (var line = 1; line < lines.count; line++) {
      if (!_isWhole(lines.baselineOf(line) - first)) return false;
    }
    return true;
  }

  @override
  double get width => native.width;

  @override
  double get height => lines.height;

  @override
  double get longestLine => native.longestLine;

  @override
  double get minIntrinsicWidth => native.minIntrinsicWidth;

  @override
  double get maxIntrinsicWidth => native.maxIntrinsicWidth;

  @override
  double get alphabeticBaseline => lines.firstBaseline;

  @override
  double get ideographicBaseline => native.ideographicBaseline + shiftOf(0);

  @override
  bool get didExceedMaxLines => native.didExceedMaxLines;

  @override
  void layout(ui.ParagraphConstraints constraints) {
    native.layout(constraints);
    lines = _measure(native);
    _engineBaselines = null;
    _bands = null;
    _lineSeams = null;
    _sharedShift = null;
    _order = null;
    _orderKnown = false;
    _unclamped?.dispose();
    _unclamped = null;
  }

  @override
  List<ui.TextBox> getBoxesForRange(
    int start,
    int end, {
    ui.BoxHeightStyle boxHeightStyle = ui.BoxHeightStyle.tight,
    ui.BoxWidthStyle boxWidthStyle = ui.BoxWidthStyle.tight,
  }) {
    final forced = script.forcedBreaks;
    if (forced.isEmpty) {
      return _boxesOf(start, end, boxHeightStyle, boxWidthStyle);
    }
    // A space written as a line break to end its line has a box of no width
    // that Chrome does not list, so the ranges on either side are asked for.
    final out = <ui.TextBox>[];
    var from = start;
    for (final at in forced) {
      if (at < from) continue;
      if (at >= end) break;
      if (at > from) {
        out.addAll(_boxesOf(from, at, boxHeightStyle, boxWidthStyle));
      }
      from = at + 1;
    }
    if (from < end) {
      out.addAll(_boxesOf(from, end, boxHeightStyle, boxWidthStyle));
    }
    return out;
  }

  List<ui.TextBox> _boxesOf(
    int start,
    int end,
    ui.BoxHeightStyle boxHeightStyle,
    ui.BoxWidthStyle boxWidthStyle,
  ) {
    final boxes = native.getBoxesForRange(
      start,
      end,
      boxHeightStyle: boxHeightStyle,
      boxWidthStyle: boxWidthStyle,
    );
    final order = _bidi;
    if (order == null) return [for (final box in boxes) _laidBox(box)];
    // A box of the text engine's may hold pieces that part once ordered.
    return [
      for (final box in boxes)
        for (final (left, right, _) in order.partsOf(
          _engineLineAt((box.top + box.bottom) / 2),
          box.left,
          box.right,
        ))
          _laidBox(
            ui.TextBox.fromLTRBD(
              left,
              box.top,
              right,
              box.bottom,
              box.direction,
            ),
          ),
    ];
  }

  @override
  List<ui.TextBox> getBoxesForPlaceholders() {
    final boxes = native.getBoxesForPlaceholders();
    final tops = lines.placeholderTops;
    final placed = tops.length == boxes.length;
    final order = _bidi;
    double across(int line, ui.TextBox box) =>
        lines.leftOf(line) +
        switch (order) {
          null => 0,
          final order => order.shiftAt(line, (box.left + box.right) / 2),
        };
    // The boxes past the clamped lines stand on the lines they have
    // unclamped.
    final past = switch (script.hasBoxes) {
      true => unclamped,
      false => this,
    };
    if (identical(past, this)) return _placedBoxes(boxes, tops, placed, across);
    final whole = past.getBoxesForPlaceholders();
    return [
      ..._placedBoxes(boxes, tops, placed, across),
      for (var index = boxes.length; index < whole.length; index++)
        whole[index],
    ];
  }

  /// This paragraph laid out without its `-webkit-line-clamp`, for where
  /// what follows the clamped lines stands: Chrome lays every line out and
  /// reports them, and the block's height ends after the clamped ones.
  /// Made when first asked for; this paragraph itself when the clamp cut
  /// nothing.
  LaidParagraph get unclamped {
    if (script.clampEnd < 0 || !native.didExceedMaxLines) return this;
    if (_unclamped case final known?) return known;
    final whole = script.build(clamped: false)
      ..layout(ui.ParagraphConstraints(width: native.width));
    return _unclamped = LaidParagraph(whole, _measure, script);
  }

  LaidParagraph? _unclamped;

  List<ui.TextBox> _placedBoxes(
    List<ui.TextBox> boxes,
    Float64List tops,
    bool placed,
    double Function(int line, ui.TextBox box) across,
  ) {
    return [
      for (var index = 0; index < boxes.length; index++)
        switch (placed && lines.placeholderLines[index] >= 0) {
          true => ui.TextBox.fromLTRBD(
            boxes[index].left +
                across(lines.placeholderLines[index], boxes[index]),
            tops[index],
            boxes[index].right +
                across(lines.placeholderLines[index], boxes[index]),
            tops[index] + boxes[index].bottom - boxes[index].top,
            boxes[index].direction,
          ),
          false => _laidBox(boxes[index]),
        },
    ];
  }

  @override
  ui.TextPosition getPositionForOffset(ui.Offset offset) =>
      native.getPositionForOffset(_engineOffset(offset));

  /// [offset] in the lines as laid, moved back to the text engine's
  /// paragraph.
  ui.Offset _engineOffset(ui.Offset offset) {
    final across = switch (lines.movesAcross && lines.count > 0) {
      true => lines.leftOf(lines.lineAtPoint(offset.dx, offset.dy)),
      false => 0.0,
    };
    final x = switch (_bidi) {
      final order? when lines.count > 0 => order.engineX(
        lines.lineAtPoint(offset.dx, offset.dy),
        offset.dx - across,
      ),
      _ => offset.dx - across,
    };
    return ui.Offset(x, _engineY(offset.dx, offset.dy));
  }

  @override
  ui.GlyphInfo? getClosestGlyphInfoForOffset(ui.Offset offset) {
    final found = native.getClosestGlyphInfoForOffset(_engineOffset(offset));
    if (found == null) return null;
    return _movedGlyph(found);
  }

  @override
  ui.GlyphInfo? getGlyphInfoAt(int codeUnitOffset) {
    final found = native.getGlyphInfoAt(codeUnitOffset);
    if (found == null) return null;
    return _movedGlyph(found);
  }

  ui.GlyphInfo _movedGlyph(ui.GlyphInfo glyph) {
    final bounds = glyph.graphemeClusterLayoutBounds;
    final line = switch (_shared == null ||
        lines.movesAcross ||
        _bidi != null) {
      true =>
        native.getLineNumberAt(glyph.graphemeClusterCodeUnitRange.start) ??
            _engineLineAt(bounds.center.dy),
      false => 0,
    };
    final shift = switch (_shared) {
      final shared? => shared,
      null => shiftOf(line),
    };
    final ordered = switch (_bidi) {
      final order? => order.shiftAt(line, bounds.center.dx),
      null => 0.0,
    };
    final across =
        ordered +
        switch (bounds.width == 0) {
          true => _acrossOf(line) + lines.breakGlyphOf(line),
          false => _acrossOf(line),
        };
    return ui.GlyphInfo(
      bounds.shift(ui.Offset(across, shift)),
      glyph.graphemeClusterCodeUnitRange,
      glyph.writingDirection,
    );
  }

  @override
  ui.TextRange getWordBoundary(ui.TextPosition position) =>
      native.getWordBoundary(position);

  @override
  ui.TextRange getLineBoundary(ui.TextPosition position) =>
      native.getLineBoundary(position);

  @override
  List<ui.LineMetrics> computeLineMetrics() => [
    for (final line in native.computeLineMetrics()) _laidLine(line),
  ];

  @override
  ui.LineMetrics? getLineMetricsAt(int lineNumber) =>
      switch (native.getLineMetricsAt(lineNumber)) {
        null => null,
        final line => _laidLine(line),
      };

  ui.LineMetrics _laidLine(ui.LineMetrics line) {
    final number = line.lineNumber;
    if (number < 0 || number >= lines.count) return line;
    // A spacer of negative width starts the line before where the text
    // engine says it starts: left of it, or past its right end from the
    // right.
    final pulled = _pullbackOf(number);
    final readsLeft = script.blockStyle.keywordOf(Prop.direction) != Kw.rtl;
    return ui.LineMetrics(
      hardBreak: line.hardBreak,
      ascent: lines.ascentOf(number),
      descent: lines.descentOf(number),
      unscaledAscent: lines.ascentOf(number),
      height: lines.heightOf(number),
      width: line.width - pulled,
      left:
          lines.leftOf(number) +
          switch (readsLeft) {
            true => line.left + pulled,
            false => line.left,
          },
      baseline: lines.baselineOf(number),
      lineNumber: number,
    );
  }

  /// How far back of the text engine's start line [line] starts, as the
  /// negative width of the indent that starts it, or 0.
  double _pullbackOf(int line) {
    final pullbacks = script.pullbacks;
    if (pullbacks.isEmpty) return 0;
    for (final MapEntry(key: offset, value: width) in pullbacks.entries) {
      if (native.getLineNumberAt(offset) == line) return width;
    }
    return 0;
  }

  @override
  int get numberOfLines => native.numberOfLines;

  @override
  int? getLineNumberAt(int codeUnitOffset) =>
      native.getLineNumberAt(codeUnitOffset);

  @override
  void dispose() {
    _ellipsis?.dispose();
    _unclamped?.dispose();
    native.dispose();
  }

  @override
  bool get debugDisposed => native.debugDisposed;
}

/// Draws a paragraph of a run, laid out or as the text engine left it.
void paintParagraph(
  ui.Canvas canvas,
  ui.Paragraph paragraph,
  double left,
  double top,
) {
  if (paragraph is LaidParagraph) {
    paragraph.paint(canvas, left, top);
    return;
  }
  canvas.drawParagraph(paragraph, ui.Offset(left, top));
}
