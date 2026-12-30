import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/graphics/path_buffer.dart';

/// Turns outlines into exact area coverage.
///
/// Each edge adds the area it covers to the cells it crosses; one running sum
/// per row then gives the coverage. There is no sampling, so small text has
/// as many levels of gray as a byte holds, and the cost grows with the
/// outline's length rather than its area.
final class CoverageRasterizer {
  Float32List _cells = Float32List(4096);
  int _width = 0;
  int _height = 0;

  /// The pixels the last [measure] found: left, top, width and height.
  int left = 0;
  int top = 0;
  int width = 0;
  int height = 0;

  /// Finds the pixels that [path] covers once moved through the matrix.
  /// Returns false if there are none.
  bool measure(
    PathBuffer path,
    double a,
    double b,
    double c,
    double d,
    double e,
    double f,
  ) {
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;
    final points = path.points;
    for (var i = 0; i < path.pointCount; i += 2) {
      final px = points[i];
      final py = points[i + 1];
      final x = a * px + c * py + e;
      final y = b * px + d * py + f;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }
    if (!(maxX > minX) || !(maxY > minY)) return false;
    if (maxX - minX > 1e5 || maxY - minY > 1e5) return false;
    left = minX.floor();
    top = minY.floor();
    width = maxX.ceil() - left;
    height = maxY.ceil() - top;
    return width > 0 && height > 0;
  }

  /// Draws [path] as alpha into the RGBA pixels [out], whose rows are
  /// [stride] pixels long, with the corner that [measure] found at [atX] and
  /// [atY]. The color is premultiplied white.
  void draw(
    PathBuffer path,
    double a,
    double b,
    double c,
    double d,
    double e,
    double f,
    Uint32List out,
    int stride,
    int atX,
    int atY,
  ) {
    _width = width + 2;
    _height = height;
    final size = _width * _height;
    if (_cells.length < size) {
      _cells = Float32List(size * 2);
    } else {
      _cells.fillRange(0, size, 0);
    }
    final ox = e - left;
    final oy = f - top;
    final points = path.points;
    final verbs = path.verbs;
    var at = 0;
    var x = 0.0;
    var y = 0.0;
    var startX = 0.0;
    var startY = 0.0;
    for (var i = 0; i < path.verbCount; i++) {
      switch (verbs[i]) {
        case PathVerb.move:
          if (x != startX || y != startY) _line(x, y, startX, startY);
          final px = points[at];
          final py = points[at + 1];
          at += 2;
          startX = x = a * px + c * py + ox;
          startY = y = b * px + d * py + oy;
        case PathVerb.line:
          final px = points[at];
          final py = points[at + 1];
          at += 2;
          final nx = a * px + c * py + ox;
          final ny = b * px + d * py + oy;
          _line(x, y, nx, ny);
          x = nx;
          y = ny;
        case PathVerb.cubic:
          final p1 = points[at];
          final q1 = points[at + 1];
          final p2 = points[at + 2];
          final q2 = points[at + 3];
          final p3 = points[at + 4];
          final q3 = points[at + 5];
          at += 6;
          final x1 = a * p1 + c * q1 + ox;
          final y1 = b * p1 + d * q1 + oy;
          final x2 = a * p2 + c * q2 + ox;
          final y2 = b * p2 + d * q2 + oy;
          final x3 = a * p3 + c * q3 + ox;
          final y3 = b * p3 + d * q3 + oy;
          _cubic(x, y, x1, y1, x2, y2, x3, y3);
          x = x3;
          y = y3;
        default:
          if (x != startX || y != startY) _line(x, y, startX, startY);
          x = startX;
          y = startY;
      }
    }
    if (x != startX || y != startY) _line(x, y, startX, startY);

    final cells = _cells;
    for (var row = 0; row < _height; row++) {
      var sum = 0.0;
      var from = row * _width;
      var to = (atY + row) * stride + atX;
      for (var i = 0; i < width; i++) {
        sum += cells[from++];
        var cover = sum;
        if (cover < 0) cover = -cover;
        if (cover > 1) cover = 1;
        final alpha = (cover * 255 + 0.5).toInt();
        if (alpha != 0) out[to] = alpha * 0x01010101;
        to++;
      }
    }
  }

  void _cubic(
    double x0,
    double y0,
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    // The distance of the control points from a straight line bounds the
    // error, which falls with the square of the number of steps.
    final dx1 = x0 - 2 * x1 + x2;
    final dy1 = y0 - 2 * y1 + y2;
    final dx2 = x1 - 2 * x2 + x3;
    final dy2 = y1 - 2 * y2 + y3;
    final bend = math.max(dx1 * dx1 + dy1 * dy1, dx2 * dx2 + dy2 * dy2);
    final steps = (math.sqrt(math.sqrt(bend) * 7.5) + 1).toInt().clamp(1, 64);
    var px = x0;
    var py = y0;
    final step = 1 / steps;
    for (var i = 1; i < steps; i++) {
      final t = i * step;
      final u = 1 - t;
      final w0 = u * u * u;
      final w1 = 3 * u * u * t;
      final w2 = 3 * u * t * t;
      final w3 = t * t * t;
      final x = w0 * x0 + w1 * x1 + w2 * x2 + w3 * x3;
      final y = w0 * y0 + w1 * y1 + w2 * y2 + w3 * y3;
      _line(px, py, x, y);
      px = x;
      py = y;
    }
    _line(px, py, x3, y3);
  }

  void _line(double x0, double y0, double x1, double y1) {
    if (y0 == y1) return;
    var direction = 1.0;
    var topX = x0;
    var topY = y0;
    var endX = x1;
    var endY = y1;
    if (y0 > y1) {
      direction = -1;
      topX = x1;
      topY = y1;
      endX = x0;
      endY = y0;
    }
    final cells = _cells;
    final slope = (endX - topX) / (endY - topY);
    var x = topX;
    if (topY < 0) x -= topY * slope;
    var row = topY.toInt();
    if (row < 0) row = 0;
    final rows = math.min(_height, endY.ceil());
    for (; row < rows; row++) {
      final base = row * _width;
      var from = row.toDouble();
      if (topY > from) from = topY;
      var to = row + 1.0;
      if (endY < to) to = endY;
      final dy = to - from;
      if (dy <= 0) continue;
      final next = x + slope * dy;
      final area = direction * dy;
      var low = x;
      var high = next;
      if (low > high) {
        low = next;
        high = x;
      }
      if (low < 0) low = 0;
      if (high < 0) high = 0;
      final first = low.toInt();
      final last = high.ceil();
      if (last <= first + 1) {
        final middle = (low + high) * 0.5 - first;
        cells[base + first] += area - area * middle;
        cells[base + first + 1] += area * middle;
      } else {
        final inverse = 1 / (high - low);
        final start = low - first;
        final one = 1 - start;
        final a0 = 0.5 * inverse * one * one;
        final end = high - last + 1;
        final am = 0.5 * inverse * end * end;
        cells[base + first] += area * a0;
        if (last == first + 2) {
          cells[base + first + 1] += area * (1 - a0 - am);
        } else {
          final a1 = inverse * (1.5 - start);
          cells[base + first + 1] += area * (a1 - a0);
          for (var i = first + 2; i < last - 1; i++) {
            cells[base + i] += area * inverse;
          }
          final a2 = a1 + (last - first - 3) * inverse;
          cells[base + last - 1] += area * (1 - a2 - am);
        }
        cells[base + last] += area * am;
      }
      x = next;
    }
  }
}
