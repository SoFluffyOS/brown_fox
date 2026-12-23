import 'dart:ui' as ui;

/// The outline of a shape, drawn as the simplest thing the canvas has for
/// it: a rectangle, a rounded one or an oval goes to the rasterizer as
/// itself, which draws those without cutting a path into triangles. What
/// needs a path (dashes, a gradient's box) asks for [path], made then.
sealed class SvgOutline {
  const SvgOutline();

  /// The outline as a path.
  ui.Path get path;

  /// The box around the outline.
  ui.Rect get bounds;

  /// Fills or strokes the outline as [paint] says, under [fillType] when
  /// it crosses itself.
  void draw(ui.Canvas canvas, ui.Paint paint, {ui.PathFillType? fillType});
}

/// An outline of any form, whose [bounds] may be known without asking the
/// engine.
final class SvgPathOutline extends SvgOutline {
  SvgPathOutline(this.path, [this._bounds]);

  @override
  final ui.Path path;

  final ui.Rect? _bounds;

  @override
  late final ui.Rect bounds = _bounds ?? path.getBounds();

  @override
  void draw(ui.Canvas canvas, ui.Paint paint, {ui.PathFillType? fillType}) {
    if (fillType != null) path.fillType = fillType;
    canvas.drawPath(path, paint);
  }
}

/// A rectangle, its corners rounded or not.
final class SvgRectOutline extends SvgOutline {
  const SvgRectOutline(this.rounded);

  final ui.RRect rounded;

  @override
  ui.Path get path => ui.Path()..addRRect(rounded);

  @override
  ui.Rect get bounds => rounded.outerRect;

  @override
  void draw(ui.Canvas canvas, ui.Paint paint, {ui.PathFillType? fillType}) {
    if (rounded.isRect) {
      canvas.drawRect(rounded.outerRect, paint);
      return;
    }
    canvas.drawRRect(rounded, paint);
  }
}

/// A circle or an ellipse.
final class SvgOvalOutline extends SvgOutline {
  const SvgOvalOutline(this.bounds);

  @override
  final ui.Rect bounds;

  @override
  ui.Path get path => ui.Path()..addOval(bounds);

  @override
  void draw(ui.Canvas canvas, ui.Paint paint, {ui.PathFillType? fillType}) =>
      canvas.drawOval(bounds, paint);
}
