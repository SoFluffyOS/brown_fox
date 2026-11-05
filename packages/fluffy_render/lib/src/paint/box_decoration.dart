import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';

/// Backgrounds, rounded corners and borders of one box.
final class BoxDecorationPainter {
  final ui.Paint _fill = ui.Paint();
  final ui.Paint _stroke = ui.Paint()..style = ui.PaintingStyle.stroke;

  /// The border box of [style] as a rounded rectangle, with radii scaled
  /// down when neighbours would overlap, as CSS requires.
  ui.RRect roundedBox(
    ComputedStyle style,
    double x,
    double y,
    double w,
    double h,
  ) {
    final rect = ui.Rect.fromLTWH(x, y, w, h);
    final radii = _radii(style, w, h);
    if (radii == null) return ui.RRect.fromRectAndRadius(rect, ui.Radius.zero);
    return ui.RRect.fromRectAndCorners(
      rect,
      topLeft: radii[0],
      topRight: radii[1],
      bottomRight: radii[2],
      bottomLeft: radii[3],
    );
  }

  List<ui.Radius>? _radii(ComputedStyle style, double w, double h) {
    const props = [
      Prop.borderTopLeftRadius,
      Prop.borderTopRightRadius,
      Prop.borderBottomRightRadius,
      Prop.borderBottomLeftRadius,
    ];
    const verticalProps = [
      Prop.borderTopLeftRadiusY,
      Prop.borderTopRightRadiusY,
      Prop.borderBottomRightRadiusY,
      Prop.borderBottomLeftRadiusY,
    ];
    final horizontal = [for (final prop in props) style.lengthOf(prop, w)];
    // A circle's corner takes its one radius down the side as well.
    final vertical = [
      for (var index = 0; index < 4; index++)
        switch (style.kindOf(verticalProps[index])) {
          ValueKind.auto => style.lengthOf(props[index], h),
          _ => style.lengthOf(verticalProps[index], h),
        },
    ];
    if (horizontal.every((value) => value <= 0) &&
        vertical.every((value) => value <= 0)) {
      return null;
    }
    var scale = 1.0;
    double fit(double side, double first, double second) {
      final sum = first + second;
      return switch (sum > side && sum > 0) {
        true => side / sum,
        false => 1.0,
      };
    }

    scale = math.min(scale, fit(w, horizontal[0], horizontal[1]));
    scale = math.min(scale, fit(w, horizontal[3], horizontal[2]));
    scale = math.min(scale, fit(h, vertical[0], vertical[3]));
    scale = math.min(scale, fit(h, vertical[1], vertical[2]));
    return [
      for (var index = 0; index < 4; index++)
        ui.Radius.elliptical(
          math.max(0, horizontal[index] * scale),
          math.max(0, vertical[index] * scale),
        ),
    ];
  }

  void paintBackground(ui.Canvas canvas, ComputedStyle style, ui.RRect box) {
    final color = style.backgroundColor;
    if (color >> 24 == 0) return;
    _fill.color = ui.Color(color);
    if (box.tlRadius == ui.Radius.zero &&
        box.trRadius == ui.Radius.zero &&
        box.brRadius == ui.Radius.zero &&
        box.blRadius == ui.Radius.zero) {
      canvas.drawRect(box.outerRect, _fill);
      return;
    }
    canvas.drawRRect(box, _fill);
  }

  /// The padding box inside [box], the border box of [style]: its corners
  /// are the border radii less the border widths.
  ui.RRect paddingBox(ComputedStyle style, ui.RRect box) => box.deflate2(
    _width(style, Prop.borderLeftWidth),
    _width(style, Prop.borderTopWidth),
    _width(style, Prop.borderRightWidth),
    _width(style, Prop.borderBottomWidth),
  );

  static const int _nativeBorderColor = 0xFF767676;
  static const int _nativeDisabledColor = 0x4D767676;

  void paintBorders(ui.Canvas canvas, ComputedStyle style, ui.RRect box) {
    final top = _width(style, Prop.borderTopWidth);
    final right = _width(style, Prop.borderRightWidth);
    final bottom = _width(style, Prop.borderBottomWidth);
    final left = _width(style, Prop.borderLeftWidth);
    if (top + right + bottom + left == 0) return;
    final styles = [
      style.keywordOf(Prop.borderTopStyle),
      style.keywordOf(Prop.borderRightStyle),
      style.keywordOf(Prop.borderBottomStyle),
      style.keywordOf(Prop.borderLeftStyle),
    ];
    final colors = [
      style.numberOf(Prop.borderTopColor).toInt(),
      style.numberOf(Prop.borderRightColor).toInt(),
      style.numberOf(Prop.borderBottomColor).toInt(),
      style.numberOf(Prop.borderLeftColor).toInt(),
    ];
    final widths = [top, right, bottom, left];
    final nativeColor =
        colors[0] == _nativeBorderColor || colors[0] == _nativeDisabledColor;
    final native =
        nativeColor &&
        widths.every((value) => value == 2) &&
        colors.every((value) => value == colors[0]) &&
        (styles.every((value) => value == Kw.outset) ||
            styles.every((value) => value == Kw.inset));
    // The user-agent border of a button or text field takes 2px, as in
    // Chrome, which draws it as a thin grey line, fainter when disabled.
    if (native) {
      _fill.color = ui.Color(colors[0]);
      canvas.drawDRRect(box, box.deflate(1), _fill);
      return;
    }
    final rect = box.outerRect;
    final inner = box.deflate2(left, top, right, bottom);
    final uniform =
        styles.every((value) => value == styles[0]) &&
        colors.every((value) => value == colors[0]) &&
        widths.every((value) => value == widths[0]);
    if (uniform && styles[0] == Kw.solid) {
      _fill.color = ui.Color(colors[0]);
      canvas.drawDRRect(box, inner, _fill);
      return;
    }
    canvas.save();
    canvas.clipRRect(box);
    for (var side = 0; side < 4; side++) {
      if (widths[side] <= 0) continue;
      final lineStyle = styles[side];
      if (lineStyle == Kw.none || lineStyle == Kw.hidden) continue;
      _paintSide(canvas, rect, widths, side, lineStyle, colors[side]);
    }
    canvas.restore();
  }

  void _paintSide(
    ui.Canvas canvas,
    ui.Rect rect,
    List<double> widths,
    int side,
    int lineStyle,
    int color,
  ) {
    final top = widths[0];
    final right = widths[1];
    final bottom = widths[2];
    final left = widths[3];
    final width = widths[side];
    final shaded = _bevelColor(lineStyle, side, color);
    _fill.color = ui.Color(shaded);
    final isBevel = shaded != color || _isBevel(lineStyle);
    if (isBevel || lineStyle == Kw.solid || lineStyle == Kw.doubleLine) {
      final path = ui.Path();
      switch (side) {
        case 0:
          path
            ..moveTo(rect.left, rect.top)
            ..lineTo(rect.right, rect.top)
            ..lineTo(rect.right - right, rect.top + top)
            ..lineTo(rect.left + left, rect.top + top);
        case 1:
          path
            ..moveTo(rect.right, rect.top)
            ..lineTo(rect.right, rect.bottom)
            ..lineTo(rect.right - right, rect.bottom - bottom)
            ..lineTo(rect.right - right, rect.top + top);
        case 2:
          path
            ..moveTo(rect.left, rect.bottom)
            ..lineTo(rect.right, rect.bottom)
            ..lineTo(rect.right - right, rect.bottom - bottom)
            ..lineTo(rect.left + left, rect.bottom - bottom);
        default:
          path
            ..moveTo(rect.left, rect.top)
            ..lineTo(rect.left, rect.bottom)
            ..lineTo(rect.left + left, rect.bottom - bottom)
            ..lineTo(rect.left + left, rect.top + top);
      }
      path.close();
      if (isBevel || lineStyle == Kw.solid || width < 3) {
        canvas.drawPath(path, _fill);
        return;
      }
      canvas.save();
      canvas.clipPath(path);
      _strokeSideLine(canvas, rect, widths, side, width / 3, color);
      _strokeSideLine(canvas, rect, widths, side, width * 5 / 6, color);
      canvas.restore();
      return;
    }
    _stroke
      ..color = ui.Color(color)
      ..strokeWidth = width;
    final isDotted = lineStyle == Kw.dotted;
    final dash = switch (isDotted) {
      true => width,
      false => width * 3,
    };
    final gap = switch (isDotted) {
      true => width,
      false => width * 2,
    };
    final (start, end) = _centerLine(rect, widths, side);
    _dashedLine(canvas, start, end, dash, gap, round: isDotted);
  }

  static bool _isBevel(int lineStyle) =>
      lineStyle == Kw.inset ||
      lineStyle == Kw.outset ||
      lineStyle == Kw.groove ||
      lineStyle == Kw.ridge;

  /// The color of one side of an inset, outset, groove or ridge border: the
  /// lit sides keep the color and the others are darkened the way browsers
  /// do. Groove and ridge are drawn as inset and outset.
  static int _bevelColor(int lineStyle, int side, int color) {
    if (!_isBevel(lineStyle)) return color;
    final raised = lineStyle == Kw.outset || lineStyle == Kw.ridge;
    final lit = side == 0 || side == 3;
    if (lit == raised) return color;
    final red = (color >> 16) & 0xFF;
    final green = (color >> 8) & 0xFF;
    final blue = color & 0xFF;
    final peak = math.max(red, math.max(green, blue));
    if (peak == 0) return 0xFF545454;
    final value = peak / 255;
    final scale = math.max(0.0, (value - 0.33) / value);
    int channel(int component) => (component * scale).round();
    return (color & 0xFF000000) |
        (channel(red) << 16) |
        (channel(green) << 8) |
        channel(blue);
  }

  void _strokeSideLine(
    ui.Canvas canvas,
    ui.Rect rect,
    List<double> widths,
    int side,
    double position,
    int color,
  ) {
    final width = widths[side];
    _stroke
      ..color = ui.Color(color)
      ..strokeWidth = width / 3;
    final (start, end) = _lineAt(rect, widths, side, position - width / 6);
    canvas.drawLine(start, end, _stroke);
  }

  (ui.Offset, ui.Offset) _centerLine(
    ui.Rect rect,
    List<double> widths,
    int side,
  ) => _lineAt(rect, widths, side, widths[side] / 2);

  (ui.Offset, ui.Offset) _lineAt(
    ui.Rect rect,
    List<double> widths,
    int side,
    double inset,
  ) {
    switch (side) {
      case 0:
        return (
          ui.Offset(rect.left, rect.top + inset),
          ui.Offset(rect.right, rect.top + inset),
        );
      case 1:
        return (
          ui.Offset(rect.right - inset, rect.top),
          ui.Offset(rect.right - inset, rect.bottom),
        );
      case 2:
        return (
          ui.Offset(rect.left, rect.bottom - inset),
          ui.Offset(rect.right, rect.bottom - inset),
        );
    }
    return (
      ui.Offset(rect.left + inset, rect.top),
      ui.Offset(rect.left + inset, rect.bottom),
    );
  }

  void _dashedLine(
    ui.Canvas canvas,
    ui.Offset start,
    ui.Offset end,
    double dash,
    double gap, {
    required bool round,
  }) {
    final length = (end - start).distance;
    if (length <= 0) return;
    final direction = (end - start) / length;
    _stroke.strokeCap = switch (round) {
      true => ui.StrokeCap.round,
      false => ui.StrokeCap.butt,
    };
    var travelled = 0.0;
    while (travelled < length) {
      final segment = math.min(dash, length - travelled);
      canvas.drawLine(
        start + direction * travelled,
        start + direction * (travelled + segment),
        _stroke,
      );
      travelled += dash + gap;
    }
    _stroke.strokeCap = ui.StrokeCap.butt;
  }

  double _width(ComputedStyle style, int prop) => style.pxOf(prop);
}

extension on ui.RRect {
  ui.RRect deflate2(double left, double top, double right, double bottom) {
    final rect = ui.Rect.fromLTRB(
      outerRect.left + left,
      outerRect.top + top,
      math.max(outerRect.left + left, outerRect.right - right),
      math.max(outerRect.top + top, outerRect.bottom - bottom),
    );
    ui.Radius shrink(ui.Radius radius, double dx, double dy) =>
        ui.Radius.elliptical(
          math.max(0, radius.x - dx),
          math.max(0, radius.y - dy),
        );
    return ui.RRect.fromRectAndCorners(
      rect,
      topLeft: shrink(tlRadius, left, top),
      topRight: shrink(trRadius, right, top),
      bottomRight: shrink(brRadius, right, bottom),
      bottomLeft: shrink(blRadius, left, bottom),
    );
  }
}
