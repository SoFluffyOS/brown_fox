/// Helpers for tests that read the pixels of drawn pictures.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_svg/fluffy_svg.dart';

/// The pixels of a picture, read as ARGB.
final class SvgPixels {
  SvgPixels(this.width, this.height, this._rgba);

  final int width;
  final int height;
  final Uint8List _rgba;

  /// The ARGB color at ([x], [y]).
  int at(int x, int y) {
    final index = (y * width + x) * 4;
    return (_rgba[index + 3] << 24) |
        (_rgba[index] << 16) |
        (_rgba[index + 1] << 8) |
        _rgba[index + 2];
  }

  /// Whether the pixel at ([x], [y]) is close to [argb] in every channel.
  bool near(int x, int y, int argb, {int tolerance = 8}) {
    final pixel = at(x, y);
    for (var shift = 0; shift < 32; shift += 8) {
      final a = (pixel >> shift) & 0xFF;
      final b = (argb >> shift) & 0xFF;
      if ((a - b).abs() > tolerance) return false;
    }
    return true;
  }
}

/// [source] drawn on white into a [width] by [height] box.
Future<SvgPixels> renderSvg(
  String source, {
  int width = 100,
  int height = 100,
  SvgFonts fonts = SvgFonts.platform,
}) async {
  await SvgFilterShaders.load();
  final image = SvgImage.parse(source, fonts: fonts);
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final box = ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  canvas.drawRect(box, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  image?.paint(canvas, box);
  final picture = recorder.endRecording();
  final raster = await picture.toImage(width, height);
  final data = await raster.toByteData();
  picture.dispose();
  raster.dispose();
  return SvgPixels(width, height, data?.buffer.asUint8List() ?? Uint8List(0));
}
