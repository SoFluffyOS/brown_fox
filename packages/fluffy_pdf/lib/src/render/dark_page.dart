import 'dart:ui' as ui;

import 'package:fluffy_pdf/src/engine/photo_places.dart';
import 'package:fluffy_pdf/src/render/photo_path.dart';

/// What the colors of a dark page go through: it swaps light and dark, but
/// keeps the hue. Neither end becomes quite black or white.
const ui.ColorFilter darkPageFilter = ui.ColorFilter.matrix([
  0.494, -1.230, -0.124, 0, 237, //
  -0.366, -0.370, -0.124, 0, 237, //
  -0.366, -1.230, 0.736, 0, 237, //
  0, 0, 0, 1, 0, //
]);

/// Paints the page that covers [sheet], in points, light on dark with
/// [paintPage], and then its [photos] in their own colors, with all that is on
/// them.
void paintDarkPage(
  ui.Canvas canvas,
  ui.Rect sheet,
  List<PhotoPlace> photos,
  void Function() paintPage,
) {
  canvas.saveLayer(sheet, ui.Paint()..colorFilter = darkPageFilter);
  paintPage();
  canvas.restore();
  if (photos.isEmpty) return;

  canvas
    ..save()
    ..clipPath(photoPath(photos));
  paintPage();
  canvas.restore();
}
