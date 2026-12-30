import 'dart:math' as math;

import 'package:fluffy_pdf/src/api/pdf_annotation.dart';
import 'package:fluffy_pdf/src/graphics/path_buffer.dart';

/// The outline of a drawing, for the file and for the view, so that it doesn't
/// change when a finger lifts. [box] is what shapes fill: left, top, right and
/// bottom.
PathBuffer drawingPath(
  PdfAnnotationKind kind,
  List<List<double>> strokes,
  List<double> box,
  double lineWidth,
) {
  final path = PathBuffer();
  switch (kind) {
    case PdfAnnotationKind.ink:
      for (final stroke in strokes) {
        _smooth(path, stroke);
      }
    case PdfAnnotationKind.line || PdfAnnotationKind.arrow:
      for (final stroke in strokes) {
        if (stroke.length < 4) continue;
        final [x0, y0, x1, y1, ...] = stroke;
        path
          ..moveTo(x0, y0)
          ..lineTo(x1, y1);
        if (kind == PdfAnnotationKind.arrow) {
          _head(path, x0, y0, x1, y1, lineWidth);
        }
      }
    case PdfAnnotationKind.rectangle:
      final [left, top, right, bottom, ...] = box;
      path
        ..moveTo(left, top)
        ..lineTo(right, top)
        ..lineTo(right, bottom)
        ..lineTo(left, bottom)
        ..close();
    case PdfAnnotationKind.ellipse:
      _ellipse(path, box);
    case _:
      break;
  }
  return path;
}

/// The box around all points of [strokes], which are x and y in turn: left,
/// top, right and bottom.
List<double> boundsOf(List<List<double>> strokes) {
  var left = double.infinity;
  var top = double.infinity;
  var right = double.negativeInfinity;
  var bottom = double.negativeInfinity;
  for (final stroke in strokes) {
    for (var i = 0; i + 1 < stroke.length; i += 2) {
      left = math.min(left, stroke[i]);
      top = math.min(top, stroke[i + 1]);
      right = math.max(right, stroke[i]);
      bottom = math.max(bottom, stroke[i + 1]);
    }
  }
  if (left > right) return const [0, 0, 0, 0];
  return [left, top, right, bottom];
}

/// How far the head of an arrow reaches from its tip.
double arrowReach(double lineWidth) => math.max(8, lineWidth * 4);

/// Goes through the middle between each two points, and uses the points
/// themselves to bend the line.
void _smooth(PathBuffer path, List<double> points) {
  if (points.length < 2) return;
  var x = points[0];
  var y = points[1];
  path.moveTo(x, y);
  // A line without a length still leaves a dot.
  if (points.length < 4) return path.lineTo(x, y);
  for (var i = 2; i + 3 < points.length; i += 2) {
    final cx = points[i];
    final cy = points[i + 1];
    final nextX = (cx + points[i + 2]) / 2;
    final nextY = (cy + points[i + 3]) / 2;
    path.cubicTo(
      x + (cx - x) * 2 / 3,
      y + (cy - y) * 2 / 3,
      nextX + (cx - nextX) * 2 / 3,
      nextY + (cy - nextY) * 2 / 3,
      nextX,
      nextY,
    );
    x = nextX;
    y = nextY;
  }
  path.lineTo(points[points.length - 2], points[points.length - 1]);
}

void _head(
  PathBuffer path,
  double x0,
  double y0,
  double x1,
  double y1,
  double lineWidth,
) {
  final length = math.sqrt(math.pow(x1 - x0, 2) + math.pow(y1 - y0, 2));
  if (length == 0) return;
  final reach = math.min(arrowReach(lineWidth), length);
  final along = math.atan2(y1 - y0, x1 - x0);
  const spread = math.pi / 6;
  path
    ..moveTo(
      x1 - reach * math.cos(along - spread),
      y1 - reach * math.sin(along - spread),
    )
    ..lineTo(x1, y1)
    ..lineTo(
      x1 - reach * math.cos(along + spread),
      y1 - reach * math.sin(along + spread),
    );
}

void _ellipse(PathBuffer path, List<double> box) {
  final [left, top, right, bottom, ...] = box;
  final x = (left + right) / 2;
  final y = (top + bottom) / 2;
  final rx = (right - left) / 2;
  final ry = (bottom - top) / 2;
  const k = 0.5522847;
  path
    ..moveTo(x + rx, y)
    ..cubicTo(x + rx, y + k * ry, x + k * rx, y + ry, x, y + ry)
    ..cubicTo(x - k * rx, y + ry, x - rx, y + k * ry, x - rx, y)
    ..cubicTo(x - rx, y - k * ry, x - k * rx, y - ry, x, y - ry)
    ..cubicTo(x + k * rx, y - ry, x + rx, y - k * ry, x + rx, y)
    ..close();
}

/// Whether the point ([x], [y]) is on [drawing], or no further than [slack]
/// from its lines.
bool drawingCovers(PdfAnnotation drawing, double x, double y, double slack) {
  final near = drawing.lineWidth / 2 + slack;
  final [left, top, right, bottom] = drawing.bounds;
  final isInside =
      x >= left - near &&
      y >= top - near &&
      x <= right + near &&
      y <= bottom + near;
  if (!isInside) return false;
  switch (drawing.kind) {
    case PdfAnnotationKind.rectangle:
      if (drawing.fillColor != null) return true;
      return x <= left + near ||
          y <= top + near ||
          x >= right - near ||
          y >= bottom - near;
    case PdfAnnotationKind.ellipse:
      double share(double by) {
        final rx = math.max(0.01, (right - left) / 2 + by);
        final ry = math.max(0.01, (bottom - top) / 2 + by);
        final dx = (x - (left + right) / 2) / rx;
        final dy = (y - (top + bottom) / 2) / ry;
        return dx * dx + dy * dy;
      }

      if (share(near) > 1) return false;
      return drawing.fillColor != null || share(-near) >= 1;
    case _:
      for (final stroke in drawing.strokes) {
        for (var i = 0; i + 1 < stroke.length; i += 2) {
          final to = math.min(i + 2, stroke.length - 2);
          final distance = _distance(
            x - stroke[i],
            y - stroke[i + 1],
            stroke[to] - stroke[i],
            stroke[to + 1] - stroke[i + 1],
          );
          if (distance <= near) return true;
        }
      }
      return false;
  }
}

/// How far the point ([x], [y]) is from the line from the origin to
/// ([dx], [dy]).
double _distance(double x, double y, double dx, double dy) {
  final length = dx * dx + dy * dy;
  final share = switch (length > 0) {
    true => ((x * dx + y * dy) / length).clamp(0.0, 1.0),
    false => 0.0,
  };
  return math.sqrt(math.pow(x - dx * share, 2) + math.pow(y - dy * share, 2));
}
