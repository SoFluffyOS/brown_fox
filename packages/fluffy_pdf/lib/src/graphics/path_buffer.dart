import 'dart:typed_data';

/// What a path does next.
abstract final class PathVerb {
  static const int move = 0;
  static const int line = 1;
  static const int cubic = 2;
  static const int close = 3;
}

/// Path segments in two growing arrays, so building one allocates nothing per
/// segment. Quadratic curves are stored as cubic ones.
final class PathBuffer {
  Uint8List verbs = Uint8List(64);
  Float32List points = Float32List(256);
  int verbCount = 0;
  int pointCount = 0;
  double _x = 0;
  double _y = 0;
  double _startX = 0;
  double _startY = 0;

  bool get isEmpty => verbCount == 0;

  /// Whether there is nothing inside, because all points are on one upright
  /// or level line.
  bool get isFlat {
    var hasWidth = false;
    var hasHeight = false;
    for (var i = 2; i + 1 < pointCount; i += 2) {
      if (points[i] != points[0]) hasWidth = true;
      if (points[i + 1] != points[1]) hasHeight = true;
      if (hasWidth && hasHeight) return false;
    }
    return true;
  }

  double get currentX => _x;
  double get currentY => _y;

  void clear() {
    verbCount = 0;
    pointCount = 0;
  }

  void _reserve(int numbers) {
    if (verbCount == verbs.length) {
      verbs = Uint8List(verbCount * 2)..setRange(0, verbCount, verbs);
    }
    if (pointCount + numbers > points.length) {
      points = Float32List(points.length * 2)..setRange(0, pointCount, points);
    }
  }

  void moveTo(double x, double y) {
    _reserve(2);
    verbs[verbCount++] = PathVerb.move;
    points[pointCount++] = x;
    points[pointCount++] = y;
    _x = _startX = x;
    _y = _startY = y;
  }

  void lineTo(double x, double y) {
    _reserve(2);
    verbs[verbCount++] = PathVerb.line;
    points[pointCount++] = x;
    points[pointCount++] = y;
    _x = x;
    _y = y;
  }

  void cubicTo(double a, double b, double c, double d, double x, double y) {
    _reserve(6);
    verbs[verbCount++] = PathVerb.cubic;
    final points = this.points;
    var at = pointCount;
    points[at++] = a;
    points[at++] = b;
    points[at++] = c;
    points[at++] = d;
    points[at++] = x;
    points[at++] = y;
    pointCount = at;
    _x = x;
    _y = y;
  }

  void quadTo(double a, double b, double x, double y) => cubicTo(
    _x + (a - _x) * 2 / 3,
    _y + (b - _y) * 2 / 3,
    x + (a - x) * 2 / 3,
    y + (b - y) * 2 / 3,
    x,
    y,
  );

  void close() {
    _reserve(0);
    verbs[verbCount++] = PathVerb.close;
    _x = _startX;
    _y = _startY;
  }

  void addRect(double left, double top, double width, double height) {
    moveTo(left, top);
    lineTo(left + width, top);
    lineTo(left + width, top + height);
    lineTo(left, top + height);
    close();
  }

  /// Adds [other], moved through the matrix `a b c d e f`.
  void addPath(
    PathBuffer other,
    double a,
    double b,
    double c,
    double d,
    double e,
    double f,
  ) {
    var at = 0;
    final from = other.points;
    double x(int i) => a * from[i] + c * from[i + 1] + e;
    double y(int i) => b * from[i] + d * from[i + 1] + f;
    for (var i = 0; i < other.verbCount; i++) {
      switch (other.verbs[i]) {
        case PathVerb.move:
          moveTo(x(at), y(at));
          at += 2;
        case PathVerb.line:
          lineTo(x(at), y(at));
          at += 2;
        case PathVerb.cubic:
          cubicTo(x(at), y(at), x(at + 2), y(at + 2), x(at + 4), y(at + 4));
          at += 6;
        default:
          close();
      }
    }
  }
}
