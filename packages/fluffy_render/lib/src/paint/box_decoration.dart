import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/paint/border_ring.dart';

/// Backgrounds, rounded corners and borders of one box.
final class BoxDecorationPainter {
  final ui.Paint _fill = ui.Paint();

  /// How many pixels of the screen one CSS pixel takes: backgrounds and
  /// borders fill whole pixels of it, as Chrome snaps a box's rect.
  double scale = 1;

  /// [box] with each edge of its rect on the nearest pixel of the screen
  /// and its corners kept.
  ui.RRect snapToScreen(ui.RRect box) {
    double snap(double value) => (value * scale).roundToDouble() / scale;
    final rect = ui.Rect.fromLTRB(
      snap(box.left),
      snap(box.top),
      snap(box.right),
      snap(box.bottom),
    );
    return ui.RRect.fromRectAndCorners(
      rect,
      topLeft: box.tlRadius,
      topRight: box.trRadius,
      bottomRight: box.brRadius,
      bottomLeft: box.blRadius,
    );
  }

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

  /// Fills [box] with the background colour of [style]; a native button's
  /// face takes the colour [themed] maps it to, as Chrome's theme draws it
  /// pressed or disabled.
  void paintBackground(
    ui.Canvas canvas,
    ComputedStyle style,
    ui.RRect box, {
    Map<int, int>? themed,
  }) {
    final color = themed?[style.backgroundColor] ?? style.backgroundColor;
    if (color >> 24 == 0) return;
    _fill.color = ui.Color(color);
    box = snapToScreen(box);
    // The theme's face stands inside its line, which a translucent one
    // shows.
    if (themed != null) box = box.deflate(1);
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

  /// The content box inside the padding box [padding], the given paddings
  /// in: its corners are the radii less the paddings.
  ui.RRect contentBox(
    ui.RRect padding,
    double left,
    double top,
    double right,
    double bottom,
  ) => padding.deflate2(left, top, right, bottom);

  /// The face and border colours of a native button, light and dark, and
  /// those Chrome's theme draws while it is pressed.
  static const Map<int, int> pressedColors = {
    0xFFEFEFEF: 0xFFF5F5F5,
    0xFF767676: 0xFF8D8D8D,
    0xFF6B6B6B: 0xFF616161,
  };

  /// The face and border colours the user-agent sheet gives a disabled
  /// button, light and dark, and those Chrome's theme draws: a light one
  /// translucent over what is behind it, a dark one opaque.
  static const Map<int, int> disabledColors = {
    0x4DEFEFEF: 0x70D8D8D8,
    0x4D767676: 0x75999999,
    0x4D6B6B6B: 0xFF363636,
  };

  /// Draws the border of [style] round [box], on a device [scale] pixels to
  /// the pixel. The 2px user-agent border of a control Chrome's theme draws
  /// ([nativeLine]) is a thin line, in the colour [themed] maps it to.
  void paintBorders(
    ui.Canvas canvas,
    ComputedStyle style,
    ui.RRect box, {
    double scale = 1,
    bool nativeLine = false,
    Map<int, int>? themed,
    Map<int, int>? sheetColors,
  }) {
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
    // An inset, outset, groove or ridge side whose color is currentcolor
    // is shaded from light gray, as Chrome paints it.
    final defaultShade = style.numberOf(Prop.borderDefaultShade).toInt();
    if (defaultShade != 0) {
      for (var side = 0; side < colors.length; side++) {
        if (defaultShade & (1 << side) != 0) colors[side] = _defaultShade;
      }
    }
    // A styled button's sheet border is drawn in the colours [sheetColors]
    // maps it to.
    if (sheetColors != null) {
      for (var side = 0; side < colors.length; side++) {
        colors[side] = sheetColors[colors[side]] ?? colors[side];
      }
    }
    final widths = [top, right, bottom, left];
    // The user-agent border of a button or field takes 2px, as in Chrome,
    // which draws it as a thin grey line, fainter when disabled.
    if (nativeLine) {
      box = snapToScreen(box);
      _fill.color = ui.Color(themed?[colors[0]] ?? colors[0]);
      canvas.drawDRRect(box, box.deflate(1), _fill);
      return;
    }
    if (!box.isRect) {
      BorderRing.paint(canvas, box, widths, styles, colors, scale: scale);
      return;
    }
    // A square border is drawn on whole device pixels, as Chrome snaps it:
    // its outer and inner edges each to the nearest, so the halves of a
    // collapsed table border that meet inside one pixel fill it.
    double snap(double value) => (value * scale).roundToDouble() / scale;
    final outer = box.outerRect;
    final snapped = ui.Rect.fromLTRB(
      snap(outer.left),
      snap(outer.top),
      snap(outer.right),
      snap(outer.bottom),
    );
    final edges = [
      snap(outer.top + top) - snapped.top,
      snapped.right - snap(outer.right - right),
      snapped.bottom - snap(outer.bottom - bottom),
      snap(outer.left + left) - snapped.left,
    ];
    BorderRing.paint(
      canvas,
      ui.RRect.fromRectAndCorners(snapped),
      [for (final edge in edges) math.max(0.0, edge)],
      styles,
      colors,
      scale: scale,
    );
  }

  double _width(ComputedStyle style, int prop) => style.pxOf(prop);

  /// The color Chrome shades a 3D border side of `currentcolor` from.
  static const int _defaultShade = 0xFFEEEEEE;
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
