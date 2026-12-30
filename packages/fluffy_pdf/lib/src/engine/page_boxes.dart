import 'dart:math' as math;

import 'package:fluffy_pdf/src/document/page_tree.dart';

typedef PageBox = ({double left, double top, double right, double bottom});

/// The `/Rect` of something on [page] in points from its top left corner.
PageBox? boxOnPage(PdfPageNode page, List<double>? rect) {
  if (rect == null || rect.length < 4) return null;
  final [a, b, c, d, e, f] = page.matrix;
  final x0 = a * rect[0] + c * rect[1] + e;
  final y0 = b * rect[0] + d * rect[1] + f;
  final x1 = a * rect[2] + c * rect[3] + e;
  final y1 = b * rect[2] + d * rect[3] + f;
  return (
    left: math.min(x0, x1),
    top: math.min(y0, y1),
    right: math.max(x0, x1),
    bottom: math.max(y0, y1),
  );
}

/// Turns points of the page's own coordinates into ones from its top left
/// corner, all as x and y in turn.
List<double> pointsOnPage(PdfPageNode page, List<double> points) {
  final [a, b, c, d, e, f] = page.matrix;
  return [
    for (var i = 0; i + 1 < points.length; i += 2) ...[
      a * points[i] + c * points[i + 1] + e,
      b * points[i] + d * points[i + 1] + f,
    ],
  ];
}

/// Turns a point on [page] from its top left corner into one of the page's
/// own coordinates.
(double, double) toPageSpace(PdfPageNode page, double x, double y) {
  // Quarter turns only, so the determinant is 1 or -1.
  final [a, b, c, d, e, f] = page.matrix;
  final area = a * d - b * c;
  final dx = x - e;
  final dy = y - f;
  return ((d * dx - c * dy) / area, (a * dy - b * dx) / area);
}
