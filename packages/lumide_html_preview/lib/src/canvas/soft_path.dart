import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// A path flattened to polylines. Each contour is an `x, y` pair list.
final class FlatPath {
  final List<Float64List> contours = [];
  final List<bool> closed = [];

  bool get isEmpty => contours.isEmpty;
}

const double _tolerance = 0.08;
const double _maxTurn = 0.1;
const int _minDepth = 3;
const int _maxDepth = 40;

/// Flattens [path] into polylines whose error stays under a fraction of a
/// device pixel at [scale]. Corners are found by bisecting where the tangent
/// jumps, so rectangles keep their exact vertices.
FlatPath flattenPath(ui.Path path, {double scale = 1}) {
  final result = FlatPath();
  final pixel = math.max(scale.abs(), 1e-6);
  for (final metric in path.computeMetrics()) {
    final length = metric.length;
    if (length <= 0) continue;
    final points = <double>[];

    ui.Offset at(double distance) =>
        metric.getTangentForOffset(distance)?.position ?? ui.Offset.zero;
    double angleAt(double distance) {
      final vector = metric.getTangentForOffset(distance)?.vector;
      if (vector == null) return 0;
      return math.atan2(vector.dy, vector.dx);
    }

    void split(
      double from,
      double to,
      ui.Offset start,
      ui.Offset end,
      int depth,
    ) {
      final span = to - from;
      final tiny = span * pixel < 0.01 || depth >= _maxDepth;
      if (tiny) {
        points
          ..add(end.dx)
          ..add(end.dy);
        return;
      }
      final inset = span * 0.001;
      var turn = (angleAt(to - inset) - angleAt(from + inset)).abs();
      if (turn > math.pi) turn = 2 * math.pi - turn;
      final middle = (from + to) / 2;
      final centre = at(middle);
      final chordX = end.dx - start.dx;
      final chordY = end.dy - start.dy;
      final chord = math.sqrt(chordX * chordX + chordY * chordY);
      final deviation = switch (chord < 1e-9) {
        true => (centre - start).distance,
        false =>
          ((centre.dx - start.dx) * chordY - (centre.dy - start.dy) * chordX)
                  .abs() /
              chord,
      };
      final smooth =
          depth >= _minDepth &&
          turn <= _maxTurn &&
          deviation * pixel <= _tolerance;
      if (smooth) {
        points
          ..add(end.dx)
          ..add(end.dy);
        return;
      }
      split(from, middle, start, centre, depth + 1);
      split(middle, to, centre, end, depth + 1);
    }

    final first = at(0);
    points
      ..add(first.dx)
      ..add(first.dy);
    split(0, length, first, at(length), 0);
    if (metric.isClosed && points.length >= 4) {
      final dx = points[points.length - 2] - points[0];
      final dy = points[points.length - 1] - points[1];
      if (dx * dx + dy * dy < 1e-12) {
        points
          ..removeLast()
          ..removeLast();
      }
    }
    result.contours.add(Float64List.fromList(points));
    result.closed.add(metric.isClosed);
  }
  return result;
}

/// The area a stroke of [width] covers around [source], as polygons that all
/// wind the same way so that their union is what a nonzero fill paints.
List<Float64List> strokeOutline(
  FlatPath source, {
  required double width,
  required String cap,
  required String join,
  required double miterLimit,
  double scale = 1,
}) {
  final half = width / 2;
  final polygons = <Float64List>[];
  final radiusPixels = math.max(half * scale.abs(), 0.5);
  final circleSides =
      (math.pi / math.acos(1 - 0.1 / math.max(radiusPixels, 0.2))).ceil().clamp(
        8,
        96,
      );

  void add(List<double> points) {
    var area = 0.0;
    final count = points.length ~/ 2;
    for (var i = 0; i < count; i++) {
      final next = (i + 1) % count;
      area +=
          points[2 * i] * points[2 * next + 1] -
          points[2 * next] * points[2 * i + 1];
    }
    if (area == 0) return;
    if (area > 0) {
      polygons.add(Float64List.fromList(points));
      return;
    }
    final reversed = <double>[];
    for (var i = count - 1; i >= 0; i--) {
      reversed
        ..add(points[2 * i])
        ..add(points[2 * i + 1]);
    }
    polygons.add(Float64List.fromList(reversed));
  }

  void circle(double x, double y) {
    final points = <double>[];
    for (var i = 0; i < circleSides; i++) {
      final angle = 2 * math.pi * i / circleSides;
      points
        ..add(x + half * math.cos(angle))
        ..add(y + half * math.sin(angle));
    }
    add(points);
  }

  void capAt(double x, double y, double dx, double dy) {
    switch (cap) {
      case 'round':
        circle(x, y);
      case 'square':
        final nx = -dy * half;
        final ny = dx * half;
        add([
          x + nx,
          y + ny,
          x + nx + dx * half,
          y + ny + dy * half,
          x - nx + dx * half,
          y - ny + dy * half,
          x - nx,
          y - ny,
        ]);
    }
  }

  for (var index = 0; index < source.contours.length; index++) {
    final raw = source.contours[index];
    final xs = <double>[];
    final ys = <double>[];
    for (var i = 0; i < raw.length; i += 2) {
      final repeats =
          xs.isNotEmpty &&
          (raw[i] - xs.last).abs() < 1e-9 &&
          (raw[i + 1] - ys.last).abs() < 1e-9;
      if (repeats) continue;
      xs.add(raw[i]);
      ys.add(raw[i + 1]);
    }
    final wraps =
        xs.length > 1 &&
        (xs.first - xs.last).abs() < 1e-9 &&
        (ys.first - ys.last).abs() < 1e-9;
    if (wraps) {
      xs.removeLast();
      ys.removeLast();
    }
    final count = xs.length;
    if (count == 0) continue;
    if (count == 1) {
      capAt(xs[0], ys[0], 1, 0);
      capAt(xs[0], ys[0], -1, 0);
      continue;
    }
    final loops = source.closed[index] && count > 2;
    final segments = switch (loops) {
      true => count,
      false => count - 1,
    };
    final dirX = List<double>.filled(segments, 0);
    final dirY = List<double>.filled(segments, 0);
    for (var s = 0; s < segments; s++) {
      final next = (s + 1) % count;
      final dx = xs[next] - xs[s];
      final dy = ys[next] - ys[s];
      final length = math.sqrt(dx * dx + dy * dy);
      dirX[s] = dx / length;
      dirY[s] = dy / length;
      final nx = -dirY[s] * half;
      final ny = dirX[s] * half;
      add([
        xs[s] + nx,
        ys[s] + ny,
        xs[next] + nx,
        ys[next] + ny,
        xs[next] - nx,
        ys[next] - ny,
        xs[s] - nx,
        ys[s] - ny,
      ]);
    }
    final joinFrom = switch (loops) {
      true => 0,
      false => 1,
    };
    final joinTo = switch (loops) {
      true => count,
      false => count - 1,
    };
    for (var v = joinFrom; v < joinTo; v++) {
      final before = (v - 1 + segments) % segments;
      final after = v % segments;
      final cross = dirX[before] * dirY[after] - dirY[before] * dirX[after];
      final dot = dirX[before] * dirX[after] + dirY[before] * dirY[after];
      final angle = math.atan2(cross, dot).abs();
      if (angle < 0.15) continue;
      final x = xs[v];
      final y = ys[v];
      if (join == 'round') {
        circle(x, y);
        continue;
      }
      final outer = switch (cross > 0) {
        true => -1.0,
        false => 1.0,
      };
      final n1x = -dirY[before] * half * outer;
      final n1y = dirX[before] * half * outer;
      final n2x = -dirY[after] * half * outer;
      final n2y = dirX[after] * half * outer;
      final ratio = 1 / math.max(math.sqrt((1 + dot) / 2), 1e-9);
      final useMiter = join == 'miter' && ratio <= miterLimit && dot > -0.999;
      if (!useMiter) {
        add([x, y, x + n1x, y + n1y, x + n2x, y + n2y]);
        continue;
      }
      final tipX = x + (n1x + n2x) / (1 + dot);
      final tipY = y + (n1y + n2y) / (1 + dot);
      add([x, y, x + n1x, y + n1y, tipX, tipY, x + n2x, y + n2y]);
    }
    if (loops) continue;
    capAt(xs[0], ys[0], -dirX[0], -dirY[0]);
    capAt(xs[count - 1], ys[count - 1], dirX[segments - 1], dirY[segments - 1]);
  }
  return polygons;
}

/// Whether `(x, y)` lies inside [polygons] under the nonzero or even-odd rule.
bool polygonsContain(
  List<Float64List> polygons,
  double x,
  double y, {
  required bool evenOdd,
}) {
  var winding = 0;
  for (final polygon in polygons) {
    final count = polygon.length ~/ 2;
    for (var i = 0; i < count; i++) {
      final next = (i + 1) % count;
      final x0 = polygon[2 * i];
      final y0 = polygon[2 * i + 1];
      final x1 = polygon[2 * next];
      final y1 = polygon[2 * next + 1];
      final crossesUp = y0 <= y && y1 > y;
      final crossesDown = y1 <= y && y0 > y;
      if (!crossesUp && !crossesDown) continue;
      final at = x0 + (y - y0) / (y1 - y0) * (x1 - x0);
      if (at <= x) continue;
      winding += switch (crossesUp) {
        true => 1,
        false => -1,
      };
    }
  }
  return switch (evenOdd) {
    true => winding.isOdd,
    false => winding != 0,
  };
}
