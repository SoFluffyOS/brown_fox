import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/text_decorations.dart';

/// A border or an outline: the ring between a rounded box and the box its
/// side widths leave inside, each side in its own style and color, drawn
/// as Chrome draws them.
abstract final class BorderRing {
  /// Draws the ring inside [outer] whose sides, top, right, bottom and left,
  /// are [widths] wide in [styles] and [colors], on a device [scale] pixels
  /// to the pixel, which sets how dashes and dots are drawn, as Chrome
  /// sizes them by the device pixels a side is thick.
  static void paint(
    ui.Canvas canvas,
    ui.RRect outer,
    List<double> widths,
    List<int> styles,
    List<int> colors, {
    double scale = 1,
  }) {
    final [top, right, bottom, left] = widths;
    final inner = deflated(outer, left, top, right, bottom);
    final shown = [
      for (var side = 0; side < 4; side++)
        widths[side] > 0 &&
            styles[side] != Kw.none &&
            styles[side] != Kw.hidden &&
            colors[side] >> 24 != 0,
    ];
    if (!shown.contains(true)) return;
    final paint = ui.Paint();
    final uniform =
        shown.every((each) => each) &&
        styles.every((each) => each == styles[0]) &&
        colors.every((each) => each == colors[0]) &&
        widths.every((each) => each == widths[0]);
    if (uniform && styles[0] == Kw.solid) {
      canvas.drawDRRect(outer, inner, paint..color = ui.Color(colors[0]));
      return;
    }
    final rounded = !outer.isRect;
    final dashes = styles[0] == Kw.dashed || styles[0] == Kw.dotted;
    if (uniform && rounded && dashes) {
      _roundDashes(canvas, outer, widths[0], styles[0], colors[0], scale);
      return;
    }
    canvas.save();
    switch (inner.outerRect.isEmpty) {
      case true:
        canvas.clipRRect(outer);
      case false:
        canvas.clipPath(
          ui.Path()
            ..fillType = ui.PathFillType.evenOdd
            ..addRRect(outer)
            ..addRRect(inner),
        );
    }
    for (var side = 0; side < 4; side++) {
      if (!shown[side]) continue;
      canvas
        ..save()
        // Not smoothed: two sides of a color would leave a seam on the
        // diagonal they share.
        ..clipPath(
          _trapezoid(outer.outerRect, inner, side),
          doAntiAlias: false,
        );
      _paintSide(
        canvas,
        outer,
        inner,
        widths,
        side,
        styles[side],
        colors[side],
        scale,
      );
      canvas.restore();
    }
    canvas.restore();
  }

  /// [box] with its sides moved in by the widths given, its corners less
  /// rounded by as much.
  static ui.RRect deflated(
    ui.RRect box,
    double left,
    double top,
    double right,
    double bottom,
  ) {
    final rect = ui.Rect.fromLTRB(
      box.left + left,
      box.top + top,
      math.max(box.left + left, box.right - right),
      math.max(box.top + top, box.bottom - bottom),
    );
    ui.Radius shrink(double x, double y, double dx, double dy) =>
        ui.Radius.elliptical(math.max(0, x - dx), math.max(0, y - dy));
    return ui.RRect.fromRectAndCorners(
      rect,
      topLeft: shrink(box.tlRadiusX, box.tlRadiusY, left, top),
      topRight: shrink(box.trRadiusX, box.trRadiusY, right, top),
      bottomRight: shrink(box.brRadiusX, box.brRadiusY, right, bottom),
      bottomLeft: shrink(box.blRadiusX, box.blRadiusY, left, bottom),
    );
  }

  /// The part of the ring side [side] owns: from the outer corners to the
  /// inner ones, so two sides meet on the line through their corner, and
  /// on past a rounded inner corner to the chord of its curve, as Chrome
  /// clips a side, so the whole of a rounded corner's ring is drawn.
  static ui.Path _trapezoid(ui.Rect outer, ui.RRect inner, int side) {
    final box = inner.outerRect;
    final topLeft = _reach(
      outer.topLeft,
      box.topLeft,
      inner.tlRadiusX,
      inner.tlRadiusY,
    );
    final topRight = _reach(
      outer.topRight,
      box.topRight,
      -inner.trRadiusX,
      inner.trRadiusY,
    );
    final bottomRight = _reach(
      outer.bottomRight,
      box.bottomRight,
      -inner.brRadiusX,
      -inner.brRadiusY,
    );
    final bottomLeft = _reach(
      outer.bottomLeft,
      box.bottomLeft,
      inner.blRadiusX,
      -inner.blRadiusY,
    );
    final (a, b, c, d) = switch (side) {
      0 => (outer.topLeft, outer.topRight, topRight, topLeft),
      1 => (outer.topRight, outer.bottomRight, bottomRight, topRight),
      2 => (outer.bottomRight, outer.bottomLeft, bottomLeft, bottomRight),
      _ => (outer.bottomLeft, outer.topLeft, topLeft, bottomLeft),
    };
    return ui.Path()
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy)
      ..lineTo(c.dx, c.dy)
      ..lineTo(d.dx, d.dy)
      ..close();
  }

  /// Where the line from [outerCorner] through [innerCorner] meets the
  /// chord of the inner corner's curve, [dx] across and [dy] down from
  /// it; the inner corner itself when it is square or the line runs
  /// along the chord.
  static ui.Offset _reach(
    ui.Offset outerCorner,
    ui.Offset innerCorner,
    double dx,
    double dy,
  ) {
    if (dx == 0 || dy == 0) return innerCorner;
    final direction = innerCorner - outerCorner;
    // The chord: points p with (p.x - c.x) / dx + (p.y - c.y) / dy = 1.
    final along = direction.dx / dx + direction.dy / dy;
    if (along.abs() < 1e-9) return innerCorner;
    return innerCorner + direction * (1 / along);
  }

  static void _paintSide(
    ui.Canvas canvas,
    ui.RRect outer,
    ui.RRect inner,
    List<double> widths,
    int side,
    int lineStyle,
    int color,
    double scale,
  ) {
    final width = widths[side];
    final paint = ui.Paint();
    final [top, right, bottom, left] = widths;
    switch (lineStyle) {
      case Kw.doubleLine when width >= 3:
        // Stripes of whole pixels of the screen: a third, rounded, outside,
        // and the rest of two thirds inside, as Chrome splits them.
        double outside(double each) =>
            ((each * scale + 1) / 3).floorToDouble() / scale;
        double inside(double each) =>
            each - ((each * scale * 2 + 1) / 3).floorToDouble() / scale;
        paint.color = ui.Color(color);
        canvas
          ..drawDRRect(
            outer,
            deflated(
              outer,
              outside(left),
              outside(top),
              outside(right),
              outside(bottom),
            ),
            paint,
          )
          ..drawDRRect(
            deflated(
              outer,
              left - inside(left),
              top - inside(top),
              right - inside(right),
              bottom - inside(bottom),
            ),
            inner,
            paint,
          );
      // Thinner than 2 pixels of the screen, a groove or ridge is drawn
      // solid, as Chrome draws it.
      case Kw.groove || Kw.ridge when width * scale >= 2:
        final middle = deflated(
          outer,
          left / 2,
          top / 2,
          right / 2,
          bottom / 2,
        );
        final sunk = lineStyle == Kw.groove;
        canvas
          ..drawDRRect(
            outer,
            middle,
            paint..color = ui.Color(shaded(color, side, sunk: sunk)),
          )
          ..drawDRRect(
            middle,
            inner,
            paint..color = ui.Color(shaded(color, side, sunk: !sunk)),
          );
      case Kw.inset || Kw.outset:
        paint.color = ui.Color(
          shaded(color, side, sunk: lineStyle == Kw.inset),
        );
        canvas.drawRect(outer.outerRect, paint);
      case Kw.dashed || Kw.dotted:
        _sideDashes(
          canvas,
          outer.outerRect,
          widths,
          side,
          lineStyle,
          color,
          scale,
        );
      default:
        paint.color = ui.Color(color);
        canvas.drawRect(outer.outerRect, paint);
    }
  }

  /// The dashes or dots of one straight side, laid along its whole outer
  /// length from corner to corner.
  static void _sideDashes(
    ui.Canvas canvas,
    ui.Rect outer,
    List<double> widths,
    int side,
    int lineStyle,
    int color,
    double scale,
  ) {
    final width = widths[side];
    final across = side == 0 || side == 2;
    final length = switch (across) {
      true => outer.width,
      false => outer.height,
    };
    final paint = ui.Paint()..color = ui.Color(color);
    final pattern = DashPattern.of(width, lineStyle, length, scale: scale);
    // A side's dashes run along it, left to right or top to bottom.
    ui.Rect band(double from, double to) => switch (side) {
      0 => ui.Rect.fromLTRB(
        outer.left + from,
        outer.top,
        outer.left + to,
        outer.top + width,
      ),
      1 => ui.Rect.fromLTRB(
        outer.right - width,
        outer.top + from,
        outer.right,
        outer.top + to,
      ),
      2 => ui.Rect.fromLTRB(
        outer.left + from,
        outer.bottom - width,
        outer.left + to,
        outer.bottom,
      ),
      _ => ui.Rect.fromLTRB(
        outer.left,
        outer.top + from,
        outer.left + width,
        outer.top + to,
      ),
    };
    if (lineStyle == Kw.dotted) {
      final dots = ThinDots.along(length * scale, width * scale);
      if (dots != null) {
        for (final (from, to) in dots) {
          canvas.drawRect(band(from / scale, to / scale), paint);
        }
        return;
      }
    }
    if (pattern == null) {
      canvas.drawRect(band(0, length), paint);
      return;
    }
    for (final from in pattern.starts(length)) {
      final piece = band(from, math.min(length, from + pattern.dash));
      if (pattern.round) {
        canvas.drawOval(piece, paint);
        continue;
      }
      canvas.drawRect(piece, paint);
    }
  }

  /// A rounded ring of one width, style and color, dashed or dotted along
  /// the line through its middle all the way round, from where its top side
  /// leaves the top left corner, clockwise, as Chrome strokes it.
  static void _roundDashes(
    ui.Canvas canvas,
    ui.RRect outer,
    double width,
    int lineStyle,
    int color,
    double scale,
  ) {
    final middle = deflated(outer, width / 2, width / 2, width / 2, width / 2);
    final metrics = _clockwise(middle).computeMetrics().toList();
    final paint = ui.Paint()
      ..color = ui.Color(color)
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = width;
    for (final metric in metrics) {
      final length = metric.length;
      // Chrome spaces the dashes by the whole device pixels the line is
      // long.
      final pattern = DashPattern.of(
        width,
        lineStyle,
        (length * scale).floorToDouble() / scale,
        closed: true,
        scale: scale,
      );
      if (pattern == null) {
        canvas.drawPath(metric.extractPath(0, length), paint);
        continue;
      }
      for (final from in pattern.starts(length)) {
        // A round dot is a round cap on a dash of no length, centred where
        // the dash starts.
        if (pattern.round) {
          final at = metric.getTangentForOffset(from);
          if (at == null) continue;
          canvas.drawCircle(
            at.position,
            width / 2,
            ui.Paint()..color = ui.Color(color),
          );
          continue;
        }
        canvas.drawPath(
          metric.extractPath(from, math.min(length, from + pattern.dash)),
          paint,
        );
      }
    }
  }

  /// The outline of [box] from the end of its top left corner on its top
  /// side, clockwise.
  static ui.Path _clockwise(ui.RRect box) {
    final path = ui.Path()..moveTo(box.left + box.tlRadiusX, box.top);
    // Each corner of [box] in turn: its point, its radii, and which way its
    // centre lies from that point, and where its arc starts.
    final corners = [
      (box.right, box.top, box.trRadiusX, box.trRadiusY, -1.0, 1.0, -0.5),
      (box.right, box.bottom, box.brRadiusX, box.brRadiusY, -1.0, -1.0, 0.0),
      (box.left, box.bottom, box.blRadiusX, box.blRadiusY, 1.0, -1.0, 0.5),
      (box.left, box.top, box.tlRadiusX, box.tlRadiusY, 1.0, 1.0, 1.0),
    ];
    for (final (x, y, rx, ry, towardsX, towardsY, from) in corners) {
      final round = rx > 0 && ry > 0;
      if (!round) {
        path.lineTo(x, y);
        continue;
      }
      path.arcTo(
        ui.Rect.fromCenter(
          center: ui.Offset(x + towardsX * rx, y + towardsY * ry),
          width: rx * 2,
          height: ry * 2,
        ),
        from * math.pi,
        math.pi / 2,
        false,
      );
    }
    return path..close();
  }

  /// The color side [side] of a [sunk] or raised border in [color] takes:
  /// the top and left sides darker and the others lighter when sunk, the
  /// other way when raised, as Chrome shades them.
  static int shaded(int color, int side, {required bool sunk}) {
    final darker = (side == 0 || side == 3) == sunk;
    // A color near black is shaded as black is: lightened first, its dark
    // side drawn in that and its light side lightened again. One near white
    // keeps its own color on its light side. Near is no further from black
    // or white than #202020 or #EBEBEB is, as Chrome measures it.
    if (_distance(color, 0x000000) <= _distance(0x202020, 0x000000)) {
      final base = _lighter(color);
      return switch (darker) {
        true => base,
        false => _lighter(base),
      };
    }
    if (darker) return _darker(color);
    if (_distance(color, 0xFFFFFF) <= _distance(0xEBEBEB, 0xFFFFFF)) {
      return color;
    }
    return _lighter(color);
  }

  /// The square of how far apart the RGB channels of [one] and [other] are.
  static int _distance(int one, int other) {
    final dr = ((one >> 16) & 0xFF) - ((other >> 16) & 0xFF);
    final dg = ((one >> 8) & 0xFF) - ((other >> 8) & 0xFF);
    final db = (one & 0xFF) - (other & 0xFF);
    return dr * dr + dg * dg + db * db;
  }

  /// [color] darkened as Chrome darkens a 3D border: its brightest channel
  /// down by a third of the range, the others in proportion.
  static int _darker(int color) {
    final peak = _peak(color);
    return _scaled(color, math.max(0.0, (peak - 0.33) / peak));
  }

  /// [color] lightened as Chrome lightens a 3D border: its brightest
  /// channel up by a third of the range, the others in proportion; black
  /// becomes #545454.
  static int _lighter(int color) {
    if (color & 0xFFFFFF == 0) return (color & 0xFF000000) | 0x545454;
    final peak = _peak(color);
    return _scaled(color, math.min(1.0, peak + 0.33) / peak);
  }

  static double _peak(int color) =>
      math.max(
        (color >> 16) & 0xFF,
        math.max((color >> 8) & 0xFF, color & 0xFF),
      ) /
      255;

  static int _scaled(int color, double factor) {
    int channel(int value) =>
        math.min(255, (value / 255 * factor * _scale).floor());
    return (color & 0xFF000000) |
        (channel((color >> 16) & 0xFF) << 16) |
        (channel((color >> 8) & 0xFF) << 8) |
        channel(color & 0xFF);
  }

  /// Just under 256, which Chrome scales channels by.
  static const double _scale = 255.99998;
}

/// The dots of a straight dotted side at most 3 device pixels thick, as
/// Chrome lays them: square dots as long as the side is thick with gaps as
/// long, both whole device pixels, from the side's start, and a whole dot
/// at each end. Where the length doesn't come out even, the first dot is
/// drawn alone and the rest start a pixel nearer or further, and the last
/// dot alone a pixel short of the rest, by the length left over (and at
/// 3px, where the length is a multiple of 6, both end dots a pixel longer).
/// A side no longer than 3 dots has two dashes stretched over it, and one no
/// longer than 2 is drawn whole.
abstract final class ThinDots {
  /// The dots, from and to in device pixels, along a side [length] device
  /// pixels long and [thick] device pixels thick, or `null` where the side
  /// is too thick (or too thin) for square dots.
  static List<(double, double)>? along(double length, double thick) {
    final width = thick.round();
    if (width < 1 || width > 3) return null;
    final total = length.round();
    if (total <= 0) return const [];
    // The dash pattern Chrome strokes with, by the whole length.
    final (double, double)? pattern = switch (total) {
      _ when total <= 2 * width => null,
      _ when total <= 3 * width => (
        width * total / (3 * width),
        width * total / (3 * width),
      ),
      _ => (width.toDouble(), width.toDouble()),
    };
    final mod4 = total % 4;
    final mod6 = total % 6;
    var startDot = false;
    var startGrowth = 0;
    var startOffset = 0;
    var endDot = false;
    var endGrowth = 0;
    if ((width == 1 && total.isEven) || (width == 3 && mod6 == 0)) {
      startDot = true;
      startGrowth = 1;
      startOffset = 1;
    }
    if ((width == 2 && (mod4 == 0 || mod4 == 1)) ||
        (width == 3 && (mod6 == 1 || mod6 == 2))) {
      startDot = true;
      startOffset = -1;
    }
    if ((width == 2 && mod4 == 0) || (width == 3 && mod6 == 1)) {
      endDot = true;
    }
    if ((width == 2 && mod4 == 3) || (width == 3 && (mod6 == 4 || mod6 == 5))) {
      startDot = true;
      startOffset = 1;
    }
    if (width == 3 && mod6 == 5) {
      endDot = true;
    } else if (width == 3 && mod6 == 0) {
      endDot = true;
      endGrowth = 1;
    }
    final pieces = <(double, double)>[];
    var from = 0.0;
    var to = total.toDouble();
    if (startDot) {
      pieces.add((0, (width + startGrowth).toDouble()));
      from = (2 * width + startOffset).toDouble();
    }
    if (endDot) {
      pieces.add(((total - width - endGrowth).toDouble(), total.toDouble()));
      to = (total - (width + endGrowth + 1)).toDouble();
    }
    // The line from [from] to [to], dashed from its start; it runs
    // backwards where the end dots leave it no room.
    final forward = to >= from;
    final span = (to - from).abs();
    if (pattern == null) {
      if (span > 0) pieces.add((math.min(from, to), math.max(from, to)));
      return pieces;
    }
    final (dash, gap) = pattern;
    for (var at = 0.0; at < span; at += dash + gap) {
      final end = math.min(span, at + dash);
      pieces.add(switch (forward) {
        true => (from + at, from + end),
        false => (from - end, from - at),
      });
    }
    return pieces;
  }
}

/// How dashes or dots [width] thick lie along a line: dashes three times as
/// long as they are thick and gaps twice, or twice and once from 3 pixels
/// on, dots as long as they are thick, square up to 3 pixels and round
/// beyond, the gaps stretched so the line starts and ends with a whole dash
/// or dot (or, round a closed line, so they come out even), as Chrome lays
/// out the dashes of a stroke.
final class DashPattern {
  const DashPattern._(this.dash, this.gap, {required this.round});

  /// The pattern along a line [length] long, or `null` where there is no
  /// room for it and the line is drawn whole. Its shape follows the device
  /// pixels the line is thick, [scale] to the pixel.
  static DashPattern? of(
    double width,
    int lineStyle,
    double length, {
    bool closed = false,
    double scale = 1,
  }) {
    final thick = width * scale;
    final round = lineStyle == Kw.dotted && thick > 3;
    final (dash, gap) = switch ((lineStyle, thick >= 3)) {
      (Kw.dotted, _) => (width, width),
      (_, true) => (width * 2, width),
      _ => (width * 3, width * 2),
    };
    final tooShort = switch (round) {
      true => length < 2 * width,
      false => length <= 2 * dash + gap,
    };
    if (tooShort) return null;
    final stretched = switch (closed) {
      true => _closedGap(length, dash, gap),
      false => TextDecorations.bestDashGap(length, dash, gap),
    };
    return DashPattern._(dash, stretched, round: round);
  }

  static double _closedGap(double length, double dash, double gap) {
    final fewest = math.max(1.0, (length / (dash + gap)).floorToDouble());
    final most = fewest + 1;
    final fewerGap = (length - fewest * dash) / fewest;
    final moreGap = (length - most * dash) / most;
    final takesFewer =
        moreGap <= 0 || (fewerGap - gap).abs() < (moreGap - gap).abs();
    return switch (takesFewer) {
      true => fewerGap,
      false => moreGap,
    };
  }

  final double dash;
  final double gap;
  final bool round;

  /// Where each dash starts along a line [length] long.
  Iterable<double> starts(double length) sync* {
    for (var from = 0.0; from < length - 0.01; from += dash + gap) {
      yield from;
    }
  }
}
