import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_svg/engine.dart';
import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

const String bluePng =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAFklEQVR4nGNkYPjPwMDAxMD'
    'AwMDAAAALHwEDmIWXfgAAAABJRU5ErkJggg==';

Future<SvgPixels> drawn(SvgImage image) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  const box = ui.Rect.fromLTWH(0, 0, 100, 100);
  canvas.drawRect(box, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  image.paint(canvas, box);
  final raster = await recorder.endRecording().toImage(100, 100);
  final data = await raster.toByteData();
  return SvgPixels(100, 100, data?.buffer.asUint8List() ?? Uint8List(0));
}

void main() {
  group('svg <image>', () {
    test('an embedded SVG is drawn into the image box', () async {
      final inner = base64.encode(
        utf8.encode(
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2 2">'
          '<rect width="2" height="2" fill="#ff0000"/></svg>',
        ),
      );
      final px = await renderSvg(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
        '<image x="50" y="0" width="50" height="50" '
        'href="data:image/svg+xml;base64,$inner"/></svg>',
      );
      expect(px.at(75, 25), 0xFFFF0000);
      expect(px.at(25, 25), 0xFFFFFFFF);
    });

    test('an SVG picture a data: URL embeds in many documents is parsed '
        'once, and drawn in each', () async {
      final inner = base64.encode(
        utf8.encode(
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2 2">'
          '<rect width="2" height="2" fill="#00ff00"/></svg>',
        ),
      );
      String badge(int x) =>
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
          '<image x="$x" y="0" width="50" height="50" '
          'href="data:image/svg+xml;base64,$inner"/></svg>';
      final before = SvgImageEmbeds.vectorsParsed;
      for (final x in [0, 50, 0]) {
        final image = SvgImage.parse(badge(x));
        if (image == null) fail('no picture');
        if (image.hasImages) await image.loadImages();
        final px = await drawn(image);
        expect(px.at(x + 25, 25), 0xFF00FF00);
        expect(px.at(75 - x, 25), 0xFFFFFFFF);
      }
      expect(SvgImageEmbeds.vectorsParsed, before + 1);
    });

    test('a bitmap is decoded by loadImages, then drawn', () async {
      final image = SvgImage.parse(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
        '<image width="100" height="50" preserveAspectRatio="none" '
        'href="data:image/png;base64,$bluePng"/></svg>',
      );
      if (image == null) fail('no picture');
      expect(image.hasImages, isTrue);
      expect(await image.loadImages(), isTrue);
      final px = await drawn(image);
      expect(px.at(50, 25), 0xFF0000FF);
      expect(px.at(50, 75), 0xFFFFFFFF);
    });

    test('preserveAspectRatio centres the bitmap in its box', () async {
      final image = SvgImage.parse(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
        '<image width="100" height="50" href="data:image/png;base64,$bluePng"/>'
        '</svg>',
      );
      if (image == null) fail('no picture');
      await image.loadImages();
      final px = await drawn(image);
      expect(px.at(50, 25), 0xFF0000FF);
      expect(px.at(10, 25), 0xFFFFFFFF);
    });
  });
}
