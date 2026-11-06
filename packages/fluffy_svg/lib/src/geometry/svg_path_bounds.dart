import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_svg/src/geometry/svg_path.dart';

/// The tight box of path data: the extremes its lines and curves reach,
/// not the control points of its curves, as Chrome boxes a path. A move
/// with nothing drawn from it adds nothing.
final class SvgPathBounds implements SvgPathSink {
  var _x = 0.0;
  var _y = 0.0;
  var _startX = 0.0;
  var _startY = 0.0;
  var _left = double.infinity;
  var _top = double.infinity;
  var _right = double.negativeInfinity;
  var _bottom = double.negativeInfinity;

  /// The box of the path data [data], or `null` when it draws nothing.
  static ui.Rect? of(String data) {
    final bounds = SvgPathBounds();
    SvgPathParser.parseInto(data, bounds);
    return bounds.rect;
  }

  /// The box reached so far, or `null` when nothing was drawn.
  ui.Rect? get rect => switch (_left <= _right) {
    true => ui.Rect.fromLTRB(_left, _top, _right, _bottom),
    false => null,
  };

  void _add(double x, double y) {
    _left = math.min(_left, x);
    _right = math.max(_right, x);
    _top = math.min(_top, y);
    _bottom = math.max(_bottom, y);
  }

  @override
  void command() {}

  @override
  void moveTo(double x, double y) {
    _x = x;
    _y = y;
    _startX = x;
    _startY = y;
  }

  @override
  void lineTo(double x, double y) {
    _add(_x, _y);
    _add(x, y);
    _x = x;
    _y = y;
  }

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    _add(_x, _y);
    _add(x3, y3);
    for (final t in _cubicExtremes(_x, x1, x2, x3)) {
      _add(_cubicAt(_x, x1, x2, x3, t), _cubicAt(_y, y1, y2, y3, t));
    }
    for (final t in _cubicExtremes(_y, y1, y2, y3)) {
      _add(_cubicAt(_x, x1, x2, x3, t), _cubicAt(_y, y1, y2, y3, t));
    }
    _x = x3;
    _y = y3;
  }

  @override
  void quadraticBezierTo(double x1, double y1, double x2, double y2) {
    _add(_x, _y);
    _add(x2, y2);
    for (final t in [
      ?_quadraticExtreme(_x, x1, x2),
      ?_quadraticExtreme(_y, y1, y2),
    ]) {
      final rest = 1 - t;
      _add(
        rest * rest * _x + 2 * rest * t * x1 + t * t * x2,
        rest * rest * _y + 2 * rest * t * y1 + t * t * y2,
      );
    }
    _x = x2;
    _y = y2;
  }

  @override
  void close() {
    _x = _startX;
    _y = _startY;
  }

  static double _cubicAt(double p0, double p1, double p2, double p3, double t) {
    final rest = 1 - t;
    return rest * rest * rest * p0 +
        3 * rest * rest * t * p1 +
        3 * rest * t * t * p2 +
        t * t * t * p3;
  }

  /// Where between its ends a cubic's coordinate turns back.
  static List<double> _cubicExtremes(
    double p0,
    double p1,
    double p2,
    double p3,
  ) {
    final a = p3 - 3 * p2 + 3 * p1 - p0;
    final b = 2 * (p2 - 2 * p1 + p0);
    final c = p1 - p0;
    if (a.abs() < 1e-12) {
      if (b.abs() < 1e-12) return const [];
      return [-c / b].where(_inside).toList();
    }
    final discriminant = b * b - 4 * a * c;
    if (discriminant < 0) return const [];
    final root = math.sqrt(discriminant);
    return [
      (-b + root) / (2 * a),
      (-b - root) / (2 * a),
    ].where(_inside).toList();
  }

  static double? _quadraticExtreme(double p0, double p1, double p2) {
    final denominator = p0 - 2 * p1 + p2;
    if (denominator.abs() < 1e-12) return null;
    final t = (p0 - p1) / denominator;
    return switch (_inside(t)) {
      true => t,
      false => null,
    };
  }

  static bool _inside(double t) => t > 0 && t < 1;
}
