import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/line_geometry.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';
import 'package:fluffy_render/src/text/text_style_builder.dart';

/// One line a decorating box draws along a stretch of text on one line of
/// a paragraph: underline, overline or line-through, from [left] to
/// [right], standing on [baseline].
typedef DecorationSegment = ({
  ComputedStyle box,
  ComputedStyle text,
  int line,
  double baseline,
  double left,
  double right,
  bool crossesInk,
});

/// The text decorations of a paragraph, drawn as Chrome draws them rather
/// than as the text engine would: each decorating box draws its lines in
/// its own color, thickness and style across all the text inside it, at
/// the place its own font gives, and underlines and overlines break around
/// the glyphs they cross. Underlines and overlines are drawn under the
/// text, line-throughs over it.
final class TextDecorations {
  TextDecorations._(this._styles, this._segments, this._shadowPass);

  final TextStyleBuilder _styles;
  final List<DecorationSegment> _segments;
  final TextShadowPassColor? _shadowPass;

  /// The decorations of the text of [script], laid in [lines] and boxed by
  /// [boxesOf], drawn with the paragraph at [left], [top]; [outer] are the
  /// decorating boxes around the block, outermost first, each drawing its
  /// lines from a baseline as far below the paragraph's as [outerDrops]
  /// says. With [startsLine], which says whether a line starts at an
  /// offset, spaces that hang at the end of a line are left undecorated,
  /// as Chrome leaves them. `null` when no text is decorated.
  static TextDecorations? of(
    ParagraphScript script,
    LineGeometry lines,
    List<ui.TextBox> Function(int start, int end) boxesOf, {
    required double left,
    required double top,
    List<ComputedStyle> outer = const [],
    List<double> outerDrops = const [],
    double Function(double baseline)? snap,
    TextShadowPassColor? shadowPass,
    bool Function(int offset)? startsLine,
  }) {
    final stretches = script.decoratedStretches;
    final anyBox =
        outer.isNotEmpty || stretches.any((each) => each.boxes.isNotEmpty);
    if (!anyBox || lines.count == 0) return null;
    final text = script.plainText;
    final segments = <DecorationSegment>[];
    // Where each decorating box's last segment is, to join the next to it.
    final lastOf = Map<ComputedStyle, int>.identity();
    // How far below the paragraph's baseline the boxes around it draw
    // theirs, where it is the text of a box raised or lowered off them.
    final drops = Map<ComputedStyle, double>.identity();
    for (var index = 0; index < outerDrops.length; index++) {
      if (index < outer.length) drops[outer[index]] = outerDrops[index];
    }
    for (final stretch in stretches) {
      final boxes = switch (outer.isEmpty) {
        true => stretch.boxes,
        false => [...outer, ...stretch.boxes],
      };
      if (boxes.isEmpty || !stretch.text.isVisible) continue;
      final ink = _mayCrossInk(text, stretch.start, stretch.end);
      final drawn = [
        for (final (start, end) in _unhung(
          text,
          stretch.start,
          stretch.end,
          startsLine,
        ))
          ...boxesOf(start, end),
      ];
      for (final box in drawn) {
        if (box.right <= box.left) continue;
        final line = lines.lineAtPoint(
          (box.left + box.right) / 2,
          (box.top + box.bottom) / 2,
        );
        final own = top + lines.baselineOf(line);
        final from = left + box.left;
        final to = left + box.right;
        for (final decorating in boxes) {
          final drop = drops[decorating] ?? 0;
          final baseline = switch (snap) {
            final snapped? => snapped(own + drop),
            null => (own + drop).roundToDouble(),
          };
          // Off the text's own baseline the line may cross any glyph.
          final crosses = ink || drop != 0;
          final index = lastOf[decorating];
          final last = switch (index) {
            final at? => segments[at],
            null => null,
          };
          final joins =
              index != null &&
              last != null &&
              identical(last.text, stretch.text) &&
              last.line == line &&
              (last.right - from).abs() < 0.01;
          if (joins) {
            segments[index] = (
              box: decorating,
              text: stretch.text,
              line: line,
              baseline: baseline,
              left: last.left,
              right: to,
              crossesInk: last.crossesInk || crosses,
            );
            continue;
          }
          lastOf[decorating] = segments.length;
          segments.add((
            box: decorating,
            text: stretch.text,
            line: line,
            baseline: baseline,
            left: from,
            right: to,
            crossesInk: crosses,
          ));
        }
      }
    }
    if (segments.isEmpty) return null;
    return TextDecorations._(script.styles, segments, shadowPass);
  }

  /// The stretches of [start] up to [end] in [text] left when the spaces
  /// that end a line, where [startsLine] says the next one starts, are
  /// taken out.
  static List<(int, int)> _unhung(
    String text,
    int start,
    int end,
    bool Function(int offset)? startsLine,
  ) {
    if (startsLine == null) return [(start, end)];
    final kept = <(int, int)>[];
    var from = start;
    var index = start;
    final last = math.min(end, text.length);
    while (index < last) {
      if (text.codeUnitAt(index) != 0x20) {
        index++;
        continue;
      }
      final spaces = index;
      while (index < last && text.codeUnitAt(index) == 0x20) {
        index++;
      }
      final hangs = index < text.length && startsLine(index);
      if (!hangs) continue;
      if (spaces > from) kept.add((from, spaces));
      from = index;
    }
    if (end > from) kept.add((from, end));
    return kept;
  }

  /// Whether glyphs of the text from [start] up to [end] may reach below
  /// the baseline or above the ascent, where underlines and overlines
  /// stand: letters with descenders, brackets and anything past ASCII.
  static bool _mayCrossInk(String text, int start, int end) {
    for (var index = start; index < end && index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      if (unit >= 0x80 || _inked.contains(unit)) return true;
    }
    return false;
  }

  static final Set<int> _inked = {
    for (final char in 'gjpqyQJ,;()[]{}|@\$_/\\'.codeUnits) char,
  };

  /// Draws the underlines and overlines, which go under the text; [text]
  /// draws the glyphs they break around.
  void paintUnder(ui.Canvas canvas, void Function(ui.Canvas canvas) text) {
    // Lines that break around glyphs are drawn in a layer of their own, so
    // the glyphs cut only them.
    ui.Rect? reach;
    for (final segment in _segments) {
      if (!_skipsInk(segment)) continue;
      final metrics = DecorationMetrics.of(_styles, segment.box);
      final around = ui.Rect.fromLTRB(
        segment.left,
        segment.baseline - metrics.ascent - 3 * metrics.thickness - 2,
        segment.right,
        segment.baseline + metrics.descent + 6 * metrics.thickness + 4,
      ).inflate(metrics.thickness + 2);
      reach = reach?.expandToInclude(around) ?? around;
    }
    // Lines that do not break are drawn first, outside the layer.
    for (final segment in _segments) {
      if (!_skipsInk(segment)) _paintOver(canvas, segment);
    }
    if (reach == null) return;
    canvas.saveLayer(reach, ui.Paint());
    final skips = <(ui.Rect, double)>[];
    for (final segment in _segments) {
      if (!_skipsInk(segment)) continue;
      skips.addAll(_paintOver(canvas, segment));
    }
    _skipInk(canvas, skips, text);
    canvas.restore();
  }

  /// Draws the underline and overline of [segment]; returns their bands.
  List<(ui.Rect, double)> _paintOver(
    ui.Canvas canvas,
    DecorationSegment segment,
  ) {
    final lines = segment.box.decorationLine;
    final bands = <(ui.Rect, double)>[];
    for (final kind in const [
      DecorationLine.underline,
      DecorationLine.overline,
    ]) {
      if (lines & kind == 0) continue;
      if (_paint(canvas, segment, kind) case final band?) bands.add(band);
    }
    return bands;
  }

  /// Whether [segment] has underlines or overlines that may break around
  /// glyphs.
  static bool _skipsInk(DecorationSegment segment) {
    final box = segment.box;
    final linesOver =
        box.decorationLine &
        (DecorationLine.underline | DecorationLine.overline);
    if (linesOver == 0) return false;
    if (box.keywordOf(Prop.textDecorationSkipInk) == Kw.none) return false;
    return segment.crossesInk ||
        box.kindOf(Prop.textUnderlineOffset) == ValueKind.length;
  }

  /// Draws the line-throughs, which go over the text.
  void paintThrough(ui.Canvas canvas) {
    for (final segment in _segments) {
      if (segment.box.decorationLine & DecorationLine.lineThrough == 0) {
        continue;
      }
      _paint(canvas, segment, DecorationLine.lineThrough);
    }
  }

  /// The underlines and overlines drawn so far, cut where the glyphs [text]
  /// draws cross their [bands]: across the whole band wherever a glyph
  /// crosses any of it, and further by the margin each band carries, as
  /// Chrome cuts them.
  void _skipInk(
    ui.Canvas canvas,
    List<(ui.Rect, double)> bands,
    void Function(ui.Canvas canvas) text,
  ) {
    for (final (band, margin) in bands) {
      final reach = band.inflate(margin);
      canvas
        ..saveLayer(
          reach,
          ui.Paint()
            ..blendMode = ui.BlendMode.dstOut
            ..imageFilter = ui.ImageFilter.compose(
              outer: ui.ImageFilter.dilate(
                radiusX: margin,
                radiusY: band.height,
              ),
              inner: const ui.ColorFilter.matrix(_opaqueInk),
            ),
        )
        ..clipRect(band);
      text(canvas);
      canvas.restore();
    }
  }

  /// Makes faint glyph edges count as ink.
  static const List<double> _opaqueInk = [
    0, 0, 0, 0, 0, //
    0, 0, 0, 0, 0, //
    0, 0, 0, 0, 0, //
    0, 0, 0, 4, 0, //
  ];

  /// Draws [kind] of [segment]; returns the band it covers and the margin
  /// its breaks around glyphs take, or `null` when it draws nothing.
  (ui.Rect, double)? _paint(
    ui.Canvas canvas,
    DecorationSegment segment,
    int kind,
  ) {
    final color = _colorOf(segment);
    if (color >> 24 == 0) return null;
    // Worked out and drawn in the screen's pixels, as Chrome snaps them.
    final scale = _styles.deviceScale;
    canvas
      ..save()
      ..scale(1 / scale);
    final (band, margin) = _paintScaled(
      canvas,
      segment,
      kind,
      ui.Paint()..color = ui.Color(color),
      scale,
    );
    canvas.restore();
    return (
      ui.Rect.fromLTRB(
        band.left / scale,
        band.top / scale,
        band.right / scale,
        band.bottom / scale,
      ),
      margin / scale,
    );
  }

  static const double _widestMargin = 13;

  (ui.Rect, double) _paintScaled(
    ui.Canvas canvas,
    DecorationSegment segment,
    int kind,
    ui.Paint paint,
    double scale,
  ) {
    final box = segment.box;
    final metrics = DecorationMetrics.of(_styles, box, scale);
    final thickness = metrics.thickness;
    final drawn = metrics.drawn;
    final baseline = (segment.baseline * scale).roundToDouble();
    final top = switch (kind) {
      DecorationLine.underline => metrics.underlineTop(baseline),
      DecorationLine.overline => baseline - metrics.ascent - drawn,
      _ => (baseline - metrics.ascent / 3 - thickness / 2).floorAndHalf(),
    };
    final left = segment.left * scale;
    final right = segment.right * scale;
    final lineStyle = box.keywordOf(Prop.textDecorationStyle);
    // Chrome widens each gap around a glyph by the line's thickness, up to
    // 13 pixels.
    final margin = math.min(thickness, _widestMargin);
    switch (lineStyle) {
      case Kw.wavy:
        final center = switch (kind) {
          DecorationLine.underline => top + thickness + 1.5,
          DecorationLine.overline => top - thickness - 0.5,
          _ => top + 0.5,
        };
        final reach = DecorationMetrics.waveReach(thickness);
        _wave(canvas, paint, left, right, center, thickness);
        return (
          ui.Rect.fromLTRB(left, center - reach, right, center + reach),
          margin,
        );
      case Kw.doubleLine:
        final apart = thickness + 1;
        final second = switch (kind) {
          DecorationLine.overline => (top - apart).floorAndHalf(),
          _ => (top + apart).floorAndHalf(),
        };
        canvas
          ..drawRect(ui.Rect.fromLTRB(left, top, right, top + drawn), paint)
          ..drawRect(
            ui.Rect.fromLTRB(left, second, right, second + drawn),
            paint,
          );
        return (
          ui.Rect.fromLTRB(
            left,
            math.min(top, second),
            right,
            math.max(top, second) + drawn,
          ),
          margin,
        );
      case Kw.dotted || Kw.dashed:
        _dashes(canvas, paint, left, right, top, drawn, lineStyle);
      default:
        canvas.drawRect(ui.Rect.fromLTRB(left, top, right, top + drawn), paint);
    }
    return (ui.Rect.fromLTRB(left, top, right, top + drawn), margin);
  }

  int _colorOf(DecorationSegment segment) {
    if (_shadowPass case final shadow?) return shadow(segment.text);
    final box = segment.box;
    return switch (box.kindOf(Prop.textDecorationColor)) {
      ValueKind.color => box.numberOf(Prop.textDecorationColor).toInt(),
      _ => box.color,
    };
  }

  /// A dashed or dotted line [thickness] tall from [left] to [right], its
  /// top at [top]: dashes three times as long as they are thick and gaps
  /// twice, or twice and once from 3 pixels on, dots as long as they are
  /// thick, square up to 3 pixels and round past that, the gaps stretched
  /// so the line starts and ends with a whole dash or dot, as Chrome lays
  /// out the dashes of a stroke.
  static void _dashes(
    ui.Canvas canvas,
    ui.Paint paint,
    double left,
    double right,
    double top,
    double thickness,
    int lineStyle,
  ) {
    final length = right - left;
    final round = lineStyle == Kw.dotted && thickness > 3;
    final (dash, gap) = switch ((lineStyle, thickness >= 3)) {
      (Kw.dotted, _) => (thickness, thickness),
      (_, true) => (thickness * 2, thickness),
      _ => (thickness * 3, thickness * 2),
    };
    final tooShort = switch (round) {
      true => length < 2 * thickness,
      false => length <= 2 * dash + gap,
    };
    if (tooShort) {
      canvas.drawRect(
        ui.Rect.fromLTRB(left, top, right, top + thickness),
        paint,
      );
      return;
    }
    final apart = bestDashGap(length, dash, gap);
    if (round) {
      final radius = thickness / 2;
      for (
        var x = left + radius;
        x <= right - radius + 0.01;
        x += dash + apart
      ) {
        canvas.drawCircle(ui.Offset(x, top + radius), radius, paint);
      }
      return;
    }
    for (var x = left; x < right - 0.01; x += dash + apart) {
      canvas.drawRect(
        ui.Rect.fromLTRB(x, top, math.min(right, x + dash), top + thickness),
        paint,
      );
    }
  }

  /// The gap between dashes [dash] long that fills [length] with whole
  /// dashes at both ends, nearest to [gap] of the two counts of dashes
  /// around what fits.
  static double bestDashGap(double length, double dash, double gap) {
    final fewest = ((length + gap) / (dash + gap)).floorToDouble();
    final most = fewest + 1;
    final fewerGap = switch (fewest > 1) {
      true => (length - fewest * dash) / (fewest - 1),
      false => double.infinity,
    };
    final moreGap = (length - most * dash) / (most - 1);
    final takesFewer =
        moreGap <= 0 || (fewerGap - gap).abs() < (moreGap - gap).abs();
    return switch (takesFewer) {
      true => fewerGap,
      false => moreGap,
    };
  }

  /// A wavy line from [left] to [right] around [center], [thickness] wide:
  /// waves of `1 + 2 * round(2 * thickness + 0.5)` pixels, each a cubic
  /// curve down and back up with its control points `3 * thickness + 1.5`
  /// off the middle, starting down from the middle at [left].
  static void _wave(
    ui.Canvas canvas,
    ui.Paint paint,
    double left,
    double right,
    double center,
    double thickness,
  ) {
    final wavelength = DecorationMetrics.wavelength(thickness);
    final control = 3 * thickness + 1.5;
    // The waves run on from before [left], where the clip cuts them, so
    // the line starts with the stroke of a wave coming down to the middle
    // rather than with the square end of one starting there.
    final start = left - wavelength;
    final path = ui.Path()..moveTo(start, center);
    for (var x = start; x < right; x += wavelength) {
      path.cubicTo(
        x + wavelength / 2,
        center + control,
        x + wavelength / 2,
        center - control,
        x + wavelength,
        center,
      );
    }
    final reach = DecorationMetrics.waveReach(thickness);
    canvas
      ..save()
      ..clipRect(ui.Rect.fromLTRB(left, center - reach, right, center + reach))
      ..drawPath(
        path,
        ui.Paint()
          ..color = paint.color
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = thickness,
      )
      ..restore();
  }
}

/// The color the text of a style takes in a text shadow pass, which its
/// decorations take too.
typedef TextShadowPassColor = int Function(ComputedStyle text);

/// How thick a decorating box's lines are and where they stand, as Chrome
/// works them out from its font.
final class DecorationMetrics {
  const DecorationMetrics._({
    required this.thickness,
    required this.drawn,
    required this.ascent,
    required this.descent,
    required this.offset,
    required this.under,
  });

  /// The metrics of the lines of [box], in pixels of a screen [scale]
  /// times as fine as CSS pixels.
  static DecorationMetrics of(
    TextStyleBuilder styles,
    ComputedStyle box, [
    double scale = 1,
  ]) {
    final font = styles.boxes.fontAt(box, scale);
    final size = box.fontSize * scale;
    final auto = math.max(1.0, size / 10);
    final thickness = switch (box.kindOf(Prop.textDecorationThickness)) {
      ValueKind.length => math.max(
        1.0,
        (box.lengthOf(Prop.textDecorationThickness, box.fontSize) * scale)
            .roundToDouble(),
      ),
      _ when box.keywordOf(Prop.textDecorationThickness) == Kw.fromFont =>
        switch (styles.underlineThicknessOf(box)) {
          final ems? => math.max(1.0, ems * size),
          null => auto,
        },
      _ => auto,
    };
    final offset = switch (box.kindOf(Prop.textUnderlineOffset)) {
      ValueKind.length =>
        (box.lengthOf(Prop.textUnderlineOffset, box.fontSize) * scale)
            .roundToDouble(),
      _ => null,
    };
    return DecorationMetrics._(
      thickness: thickness,
      drawn: math.max(1, thickness.truncateToDouble()),
      ascent: font.ascent,
      descent: font.descent,
      offset: offset,
      under: box.keywordOf(Prop.textUnderlinePosition) == Kw.under,
    );
  }

  /// How thick the lines are.
  final double thickness;

  /// How thick a straight line is drawn: whole pixels, cut down.
  final double drawn;

  /// The box's font's ascent and descent, in whole pixels.
  final double ascent;
  final double descent;

  /// The `text-underline-offset` in whole pixels, `null` for `auto`.
  final double? offset;

  /// Whether underlines go below the descenders.
  final bool under;

  /// Where the top of an underline stands below [baseline]: a gap of half
  /// its thickness, at least a pixel, or the offset the page gives; below
  /// the descent for `text-underline-position: under`.
  double underlineTop(double baseline) {
    if (under) return baseline + descent + (offset ?? 0);
    final gap = offset ?? math.max(1.0, (thickness / 2).ceilToDouble());
    return (baseline + gap).floorAndHalf();
  }

  /// How long one wave of a wavy line [thickness] wide is.
  static double wavelength(double thickness) =>
      1 + 2 * (2 * thickness + 0.5).roundToDouble();

  /// How far a wavy line [thickness] wide reaches above and below its
  /// middle.
  static double waveReach(double thickness) =>
      (3 * thickness + 1.5) * 0.3 + thickness;
}

extension on double {
  /// Rounded to a whole pixel, halves up, as Chrome snaps the lines.
  double floorAndHalf() => (this + 0.5).floorToDouble();
}
