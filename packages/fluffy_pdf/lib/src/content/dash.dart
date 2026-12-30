import 'dart:math' as math;

import 'package:fluffy_pdf/src/graphics/path_buffer.dart';

/// The parts of [path] that a dashed line draws.
PathBuffer dashed(PathBuffer path, List<double> pattern, double phase) {
  var total = 0.0;
  for (final length in pattern) {
    if (length < 0) return path;
    total += length;
  }
  if (!(total > 0.01)) return path;
  final out = PathBuffer();
  var index = 0;
  var left = 0.0;
  var isOn = true;
  var pieces = 0;

  void restart() {
    index = 0;
    isOn = true;
    var offset = phase % (total * 2);
    while (offset >= pattern[index]) {
      offset -= pattern[index];
      index = (index + 1) % pattern.length;
      isOn = !isOn;
    }
    left = pattern[index] - offset;
  }

  var x = 0.0;
  var y = 0.0;
  var startX = 0.0;
  var startY = 0.0;

  void lineTo(double nx, double ny) {
    final length = math.sqrt((nx - x) * (nx - x) + (ny - y) * (ny - y));
    if (length == 0) return;
    final ux = (nx - x) / length;
    final uy = (ny - y) / length;
    var done = 0.0;
    while (length - done > left && pieces < 50000) {
      pieces++;
      done += left;
      if (isOn) {
        out.lineTo(x + ux * done, y + uy * done);
      } else {
        out.moveTo(x + ux * done, y + uy * done);
      }
      index = (index + 1) % pattern.length;
      left = pattern[index];
      isOn = !isOn;
    }
    left -= length - done;
    if (isOn) out.lineTo(nx, ny);
    x = nx;
    y = ny;
  }

  var at = 0;
  final points = path.points;
  for (var i = 0; i < path.verbCount; i++) {
    switch (path.verbs[i]) {
      case PathVerb.move:
        x = startX = points[at++];
        y = startY = points[at++];
        restart();
        if (isOn) out.moveTo(x, y);
      case PathVerb.line:
        lineTo(points[at], points[at + 1]);
        at += 2;
      case PathVerb.cubic:
        final x0 = x;
        final y0 = y;
        final x1 = points[at];
        final y1 = points[at + 1];
        final x2 = points[at + 2];
        final y2 = points[at + 3];
        final x3 = points[at + 4];
        final y3 = points[at + 5];
        at += 6;
        const steps = 24;
        for (var n = 1; n <= steps; n++) {
          final t = n / steps;
          final u = 1 - t;
          final a = u * u * u;
          final b = 3 * u * u * t;
          final c = 3 * u * t * t;
          final d = t * t * t;
          lineTo(
            a * x0 + b * x1 + c * x2 + d * x3,
            a * y0 + b * y1 + c * y2 + d * y3,
          );
        }
      default:
        lineTo(startX, startY);
    }
  }
  return out;
}
