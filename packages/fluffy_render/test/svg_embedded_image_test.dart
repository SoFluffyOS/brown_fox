import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pictures by URL, as a page's image loader holds them, recording the
/// inline `<svg>` elements that asked.
final class _Pictures extends ReplacedSizes {
  _Pictures({this.bitmaps = const {}, this.vectors = const {}});

  final Map<String, ui.Image> bitmaps;
  final Map<String, SvgImage> vectors;
  final List<(int, String)> asked = [];

  @override
  ui.Image? imageForUrl(String url) => bitmaps[url];

  @override
  SvgImage? svgForUrl(String url) => vectors[url];

  @override
  SvgEmbedded? svgEmbed(int svg, String url) {
    asked.add((svg, url));
    return super.svgEmbed(svg, url);
  }
}

/// Two pixels: red, then blue.
Future<ui.Image> redBlue() {
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    Uint8List.fromList([255, 0, 0, 255, 0, 0, 255, 255]),
    2,
    1,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

Future<Pixels> paint(String html, ReplacedSizes pictures) async {
  final doc = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    replacedSizes: pictures,
  );
  doc.extraSheets.add('body { margin: 0 }');
  doc.loadString(html);
  doc.pump(100, 100);
  return renderPixels(doc, width: 100, height: 100);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('<image> in an inline svg', () {
    test('draws the bitmap the page loaded for its href', () async {
      final pictures = _Pictures(bitmaps: {'pic.png': await redBlue()});
      final px = await paint(
        '<svg width="100" height="100"><image width="100" height="50" '
        'preserveAspectRatio="none" image-rendering="pixelated" '
        'href="pic.png"/></svg>',
        pictures,
      );
      expect(px.at(25, 25), 0xFFFF0000);
      expect(px.at(75, 25), 0xFF0000FF);
      expect(px.at(50, 75), 0xFFFFFFFF);
      expect(pictures.asked.map((ask) => ask.$2), contains('pic.png'));
    });

    test('draws an SVG file by its xlink:href', () async {
      final inner = SvgImage.parse(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2 2">'
        '<rect width="2" height="2" fill="#00ff00"/></svg>',
      );
      if (inner == null) fail('no picture');
      final px = await paint(
        '<svg width="100" height="100" '
        'xmlns:xlink="http://www.w3.org/1999/xlink">'
        '<image x="50" width="50" height="50" xlink:href="a.svg"/></svg>',
        _Pictures(vectors: {'a.svg': inner}),
      );
      expect(px.at(75, 25), 0xFF00FF00);
      expect(px.at(25, 25), 0xFFFFFFFF);
    });

    test('asks for the picture on behalf of its outer svg', () async {
      final pictures = _Pictures();
      final doc = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
        replacedSizes: pictures,
      );
      doc.loadString(
        '<svg id="s" width="10" height="10"><g><image width="10" '
        'height="10" href="later.png"/></g></svg>',
      );
      doc.pump(100, 100);
      await renderPixels(doc, width: 100, height: 100);
      final arena = doc.arena;
      final svg = arena.atoms.intern('svg');
      final outer = [
        for (var node = 0; node < arena.length; node++)
          if (arena.tagAtom[node] == svg) node,
      ].single;
      expect(pictures.asked, contains((outer, 'later.png')));
    });
  });
}
