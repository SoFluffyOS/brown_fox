import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_pdf/src/engine/photo_places.dart';
import 'package:fluffy_pdf/src/graphics/path_buffer.dart';

/// The outline of all [places], in points.
ui.Path photoPath(List<PhotoPlace> places) {
  final all = ui.Path();
  for (final place in places) {
    final [x0, y0, x1, y1, x2, y2, x3, y3] = place.corners;
    var one = ui.Path()
      ..moveTo(x0, y0)
      ..lineTo(x1, y1)
      ..lineTo(x2, y2)
      ..lineTo(x3, y3)
      ..close();
    for (final clip in place.clips) {
      one = ui.Path.combine(
        ui.PathOperation.intersect,
        one,
        _path(clip.verbs, clip.points, isEvenOdd: clip.isEvenOdd),
      );
    }
    all.addPath(one, ui.Offset.zero);
  }
  return all;
}

/// The path of the framework for [path].
ui.Path outlinePath(PathBuffer path) => _path(
  Uint8List.sublistView(path.verbs, 0, path.verbCount),
  path.points,
);

ui.Path _path(Uint8List verbs, Float32List points, {bool isEvenOdd = false}) {
  final path = ui.Path();
  if (isEvenOdd) path.fillType = ui.PathFillType.evenOdd;
  var at = 0;
  for (final verb in verbs) {
    switch (verb) {
      case PathVerb.move:
        path.moveTo(points[at], points[at + 1]);
        at += 2;
      case PathVerb.line:
        path.lineTo(points[at], points[at + 1]);
        at += 2;
      case PathVerb.cubic:
        path.cubicTo(
          points[at],
          points[at + 1],
          points[at + 2],
          points[at + 3],
          points[at + 4],
          points[at + 5],
        );
        at += 6;
      default:
        path.close();
    }
  }
  return path;
}
