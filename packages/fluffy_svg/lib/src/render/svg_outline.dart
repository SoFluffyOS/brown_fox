import 'dart:ui' as ui;

/// The outline of a shape, drawn as the simplest thing the canvas has for
/// it: a rectangle, a rounded one or an oval goes to the rasterizer as
/// itself, which draws those without cutting a path into triangles. What
/// needs a path (dashes, a gradient's box) asks for [path], made then.
sealed class SvgOutline {
  const SvgOutline();

  /// The outline as a path.
  ui.Path get path;

  /// The outline as a path that starts and runs as SVG has the shape do,
  /// which dashes follow.
  ui.Path get traced => path;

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

/// A rectangle, its corners all alike, rounded or not. The engine
/// takes its [path] for a rounded rectangle when it clips with it, but
/// starts it at the bottom left; [traced] starts at the top left, after
/// the corner, and runs clockwise.
final class SvgRectOutline extends SvgOutline {
  const SvgRectOutline(this.rounded);

  final ui.RRect rounded;

  @override
  ui.Path get path => ui.Path()..addRRect(rounded);

  @override
  ui.Path get traced {
    final ui.RRect(:left, :top, :right, :bottom) = rounded;
    if (rounded.isRect) {
      return ui.Path()
        ..moveTo(left, top)
        ..lineTo(right, top)
        ..lineTo(right, bottom)
        ..lineTo(left, bottom)
        ..close();
    }
    final corner = rounded.tlRadius;
    final (rx, ry) = (corner.x, corner.y);
    return ui.Path()
      ..moveTo(left + rx, top)
      ..lineTo(right - rx, top)
      ..arcToPoint(ui.Offset(right, top + ry), radius: corner)
      ..lineTo(right, bottom - ry)
      ..arcToPoint(ui.Offset(right - rx, bottom), radius: corner)
      ..lineTo(left + rx, bottom)
      ..arcToPoint(ui.Offset(left, bottom - ry), radius: corner)
      ..lineTo(left, top + ry)
      ..arcToPoint(ui.Offset(left + rx, top), radius: corner)
      ..close();
  }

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
