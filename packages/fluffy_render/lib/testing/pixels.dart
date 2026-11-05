import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';

/// A rendered document as RGBA pixels.
final class Pixels {
  Pixels(this.width, this.height, this.bytes);

  final int width;
  final int height;
  final ByteData bytes;

  /// The color at `(x, y)` as `0xAARRGGBB`.
  int at(int x, int y) {
    final offset = (y * width + x) * 4;
    final red = bytes.getUint8(offset);
    final green = bytes.getUint8(offset + 1);
    final blue = bytes.getUint8(offset + 2);
    final alpha = bytes.getUint8(offset + 3);
    return (alpha << 24) | (red << 16) | (green << 8) | blue;
  }

  /// Number of pixels in the box that differ from [background].
  int inkIn(
    int left,
    int top,
    int right,
    int bottom, {
    int background = 0xFFFFFFFF,
  }) {
    var count = 0;
    for (var y = top; y < bottom; y++) {
      for (var x = left; x < right; x++) {
        if (at(x, y) != background) count++;
      }
    }
    return count;
  }
}

/// Paints [document] at [scrollY] into an image of [width] by [height] on a
/// white page and reads the pixels back. At a [scale] other than 1 the page
/// is drawn as on a screen with that many pixels to a CSS pixel, into an
/// image that many times larger.
Future<Pixels> renderPixels(
  FluffyDocument document, {
  required int width,
  required int height,
  double scrollY = 0,
  bool showScrollbars = true,
  int scale = 1,
}) async {
  // The page is laid out in the pixels of the screen it is drawn on.
  document.layout.deviceScale = scale.toDouble();
  document.pump(width.toDouble(), height.toDouble());
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..scale(scale.toDouble());
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );
  canvas.translate(0, -scrollY);
  HtmlPainter(document, showScrollbars: showScrollbars).paint(
    canvas,
    ui.Rect.fromLTWH(0, scrollY, width.toDouble(), height.toDouble()),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width * scale, height * scale);
  final data = await image.toByteData();
  image.dispose();
  picture.dispose();
  return Pixels(width * scale, height * scale, data ?? ByteData(0));
}
