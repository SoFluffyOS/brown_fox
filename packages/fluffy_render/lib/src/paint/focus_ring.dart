import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';

/// Draws `outline-style: auto` as Chrome on Linux draws a focus ring: a
/// 2px band in the outline colour over a band in the colour of the page
/// behind it, white in a light scheme and near black in a dark one, which
/// shows as a 1px edge outside. Its width does not follow `outline-width`.
abstract final class FocusRing {
  /// The width of each band.
  static const double band = 2;

  /// The radius of the ring's corners where nothing else rounds them: the
  /// width Chrome strokes the whole ring with.
  static const double defaultRadius = 3;

  /// The edge drawn outside the ring in a light scheme and a dark one.
  static const int _lightEdge = 0xFFFFFFFF;
  static const int _darkEdge = 0xFF101010;

  /// Paints the ring around each of [boxes], border boxes with their
  /// corners, whose [style] asks for it: the pieces of an inline box on its
  /// lines are ringed together, every edge first, so none covers another's
  /// band. [controlRadius] is the radius of the ring around a control drawn
  /// by the user agent, [circular] rings a round one; [dark] says whether
  /// the element is in a dark scheme; [scale] is the screen's pixels per
  /// CSS pixel, whose grid the ring's edges keep.
  static void paint(
    ui.Canvas canvas,
    ComputedStyle style,
    List<ui.RRect> boxes,
    ui.Paint paint, {
    required bool dark,
    double? controlRadius,
    bool circular = false,
    double scale = 1,
  }) {
    final color = switch (style.kindOf(Prop.outlineColor)) {
      ValueKind.currentColor => style.color,
      _ => style.numberOf(Prop.outlineColor).toInt(),
    };
    final centers = [
      for (final box in boxes)
        _centerLine(style, box, controlRadius, circular, scale),
    ];
    paint
      ..color = ui.Color(switch (dark) {
        true => _darkEdge,
        false => _lightEdge,
      })
      ..maskFilter = null
      ..style = ui.PaintingStyle.fill;
    for (final center in centers) {
      _band(canvas, _grow(center, 1), paint);
    }
    paint.color = ui.Color(color);
    for (final center in centers) {
      _band(canvas, center, paint);
    }
  }

  /// The line the coloured band is centred on: the border box moved out by
  /// `outline-offset`, less the pixel of a border the ring takes over, with
  /// the corners the ring is drawn with.
  static ui.RRect _centerLine(
    ComputedStyle style,
    ui.RRect box,
    double? controlRadius,
    bool circular,
    double scale,
  ) {
    double snap(double value) => (value * scale).roundToDouble() / scale;
    final outer = box.outerRect;
    final rect = ui.Rect.fromLTRB(
      snap(outer.left),
      snap(outer.top),
      snap(outer.right),
      snap(outer.bottom),
    );
    final thinnest = [
      Prop.borderTopWidth,
      Prop.borderRightWidth,
      Prop.borderBottomWidth,
      Prop.borderLeftWidth,
    ].map(style.pxOf).reduce(math.min);
    final offset =
        style.pxOf(Prop.outlineOffset).truncateToDouble() -
        switch (thinnest >= 1) {
          true => 1,
          false => 0,
        };
    final grown = rect.inflate(offset);
    if (circular) {
      return ui.RRect.fromRectAndRadius(
        grown,
        ui.Radius.circular(grown.shortestSide / 2),
      );
    }
    final rounded =
        box.tlRadiusX > 0 ||
        box.trRadiusX > 0 ||
        box.brRadiusX > 0 ||
        box.blRadiusX > 0;
    if (controlRadius == null && rounded) {
      ui.Radius corner(double x, double y) => ui.Radius.elliptical(
        math.max(defaultRadius, x + offset),
        math.max(defaultRadius, y + offset),
      );
      return ui.RRect.fromRectAndCorners(
        grown,
        topLeft: corner(box.tlRadiusX, box.tlRadiusY),
        topRight: corner(box.trRadiusX, box.trRadiusY),
        bottomRight: corner(box.brRadiusX, box.brRadiusY),
        bottomLeft: corner(box.blRadiusX, box.blRadiusY),
      );
    }
    return ui.RRect.fromRectAndRadius(
      grown,
      ui.Radius.circular(controlRadius ?? defaultRadius),
    );
  }

  /// Fills the band [band] wide centred on [line].
  static void _band(ui.Canvas canvas, ui.RRect line, ui.Paint paint) {
    canvas.drawDRRect(_grow(line, band / 2), _grow(line, -band / 2), paint);
  }

  /// [line] moved out by [amount], its corners with it.
  static ui.RRect _grow(ui.RRect line, double amount) {
    ui.Radius corner(double x, double y) => switch (x > 0 && y > 0) {
      true => ui.Radius.elliptical(
        math.max(0, x + amount),
        math.max(0, y + amount),
      ),
      false => ui.Radius.zero,
    };
    return ui.RRect.fromRectAndCorners(
      line.outerRect.inflate(amount),
      topLeft: corner(line.tlRadiusX, line.tlRadiusY),
      topRight: corner(line.trRadiusX, line.trRadiusY),
      bottomRight: corner(line.brRadiusX, line.brRadiusY),
      bottomLeft: corner(line.blRadiusX, line.blRadiusY),
    );
  }
}
