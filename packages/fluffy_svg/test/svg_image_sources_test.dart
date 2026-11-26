import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

/// A 4 by 4 picture, red on its left half and blue on its right, in
/// [format] (png, jpg, webp), or green then red frames for gif.
String fixture(String name) =>
    base64.encode(File('test/data/images/$name').readAsBytesSync());

String svgOf(String body, {int size = 100}) =>
    '<svg xmlns="http://www.w3.org/2000/svg" '
    'xmlns:xlink="http://www.w3.org/1999/xlink" '
    'viewBox="0 0 $size $size">$body</svg>';

Future<SvgPixels> drawnAfterLoad(
  String source, {
  SvgFetcher? fetch,
  int size = 100,
}) async {
  final image = SvgImage.parse(source);
  if (image == null) fail('no picture');
  await image.loadImages(fetch: fetch);
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final box = ui.Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble());
  canvas.drawRect(box, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  image.paint(canvas, box);
  final raster = await recorder.endRecording().toImage(size, size);
  final data = await raster.toByteData();
  return SvgPixels(size, size, data?.buffer.asUint8List() ?? Uint8List(0));
}

String wholeImage(String href) =>
    svgOf('<image width="100" height="100" href="$href"/>');

const String redSvg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2 2">'
    '<rect width="2" height="2" fill="#ff0000"/></svg>';

/// Chrome's broken-image icon, 16 by 16 pixels, fitted into the whole
/// 100 by 100 picture: its sky in the middle, its hill low on the left,
/// its first column empty.
void expectBrokenIcon(SvgPixels px) {
  expect(px.near(50, 50, 0xFFC5D6F3, tolerance: 24), isTrue);
  expect(px.near(28, 84, 0xFF58AE39, tolerance: 24), isTrue);
  expect(px.at(2, 50), 0xFFFFFFFF);
}

void main() {
  group('data: pictures', () {
    for (final (name, type) in [
      ('half.png', 'image/png'),
      ('half.jpg', 'image/jpeg'),
      ('half.webp', 'image/webp'),
    ]) {
      test('a $type bitmap is drawn', () async {
        final px = await drawnAfterLoad(
          wholeImage('data:$type;base64,${fixture(name)}'),
        );
        expect(px.near(10, 50, 0xFFFF0000, tolerance: 24), isTrue);
        expect(px.near(90, 50, 0xFF0000FF, tolerance: 24), isTrue);
      });
    }

    test('a gif shows its first frame', () async {
      final px = await drawnAfterLoad(
        wholeImage('data:image/gif;base64,${fixture('green_then_red.gif')}'),
      );
      expect(px.near(50, 50, 0xFF00FF00), isTrue);
    });

    test('a bitmap with no media type is sniffed', () async {
      final px = await drawnAfterLoad(
        wholeImage('data:;base64,${fixture('half.png')}'),
      );
      expect(px.near(90, 50, 0xFF0000FF), isTrue);
    });

    test('a percent-encoded SVG is drawn', () async {
      final px = await drawnAfterLoad(
        wholeImage('data:image/svg+xml,${Uri.encodeComponent(redSvg)}'),
      );
      expect(px.at(50, 50), 0xFFFF0000);
    });

    test('an SVG with no media type is not sniffed, as bitmaps are: Chrome '
        'shows its broken-image icon', () async {
      final px = await drawnAfterLoad(
        wholeImage('data:;base64,${base64.encode(utf8.encode(redSvg))}'),
      );
      expectBrokenIcon(px);
    });

    test('a picture at a web URL a picture shown as an image cannot fetch is '
        'its broken-image icon, as in Chrome; one at a relative URL shows '
        'nothing', () async {
      expectBrokenIcon(
        await drawnAfterLoad(wholeImage('https://example.org/a.png')),
      );
      final relative = await drawnAfterLoad(wholeImage('a.png'));
      expect(relative.at(50, 50), 0xFFFFFFFF);
    });

    test('a gzipped SVG in a data: URL is shown as Chrome\'s broken-image '
        'icon, as Chrome shows it', () async {
      final packed = base64.encode(gzip.encode(utf8.encode(redSvg)));
      final px = await drawnAfterLoad(
        wholeImage('data:image/svg+xml;base64,$packed'),
      );
      expectBrokenIcon(px);
    });

    test('a fetched gzipped SVG is unpacked', () async {
      final packed = Uint8List.fromList(gzip.encode(utf8.encode(redSvg)));
      final px = await drawnAfterLoad(
        wholeImage('a.svgz'),
        fetch: (_) async => packed,
      );
      expect(px.at(50, 50), 0xFFFF0000);
    });

    test('an SVG without a viewBox is stretched to the image box', () async {
      const wide =
          '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20">'
          '<rect width="20" height="20" fill="#ff0000"/></svg>';
      final px = await drawnAfterLoad(
        wholeImage('data:image/svg+xml,${Uri.encodeComponent(wide)}'),
      );
      expect(px.at(25, 90), 0xFFFF0000);
      expect(px.at(75, 50), 0xFFFFFFFF);
    });

    test('an SVG picture draws the bitmaps it embeds itself', () async {
      final inner = base64.encode(
        utf8.encode(
          '<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4">'
          '<image width="4" height="4" preserveAspectRatio="none" '
          'href="data:image/png;base64,${fixture('half.png')}"/></svg>',
        ),
      );
      final px = await drawnAfterLoad(
        wholeImage('data:image/svg+xml;base64,$inner'),
      );
      expect(px.near(90, 50, 0xFF0000FF, tolerance: 24), isTrue);
    });

    test('pictures that nest without end stop', () async {
      var source = redSvg;
      for (var level = 0; level < 12; level++) {
        source =
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2 2">'
            '<image width="2" height="2" href="data:image/svg+xml;base64,'
            '${base64.encode(utf8.encode(source))}"/></svg>';
      }
      final px = await drawnAfterLoad(source);
      expect(px.at(50, 50), 0xFFFFFFFF);
    });
  });

  group('external pictures', () {
    final pngBytes = File('test/data/images/half.png').readAsBytesSync();

    test('are not fetched without a fetcher, as for an <img>', () async {
      final px = await drawnAfterLoad(wholeImage('half.png'));
      expect(px.at(50, 50), 0xFFFFFFFF);
    });

    test('are fetched by their href, relative or absolute', () async {
      final asked = <String>[];
      final px = await drawnAfterLoad(
        svgOf(
          '<image width="50" height="100" preserveAspectRatio="none" '
          'href="half.png"/>'
          '<image x="50" width="50" height="100" preserveAspectRatio="none" '
          'xlink:href="https://example.com/half.png"/>',
        ),
        fetch: (href) async {
          asked.add(href);
          return pngBytes;
        },
      );
      expect(asked, ['half.png', 'https://example.com/half.png']);
      expect(px.near(10, 50, 0xFFFF0000, tolerance: 24), isTrue);
      expect(px.near(60, 50, 0xFFFF0000, tolerance: 24), isTrue);
      expect(px.near(90, 50, 0xFF0000FF, tolerance: 24), isTrue);
    });

    test('a fetched SVG loads data: pictures only', () async {
      final asked = <String>[];
      final inner = utf8.encode(
        '<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4">'
        '<image width="4" height="4" href="other.png"/>'
        '<rect width="2" height="4" fill="#00ff00"/></svg>',
      );
      final px = await drawnAfterLoad(
        wholeImage('inner.svg'),
        fetch: (href) async {
          asked.add(href);
          return switch (href) {
            'inner.svg' => Uint8List.fromList(inner),
            _ => pngBytes,
          };
        },
      );
      expect(asked, ['inner.svg']);
      expect(px.at(10, 50), 0xFF00FF00);
      expect(px.at(90, 50), 0xFFFFFFFF);
    });

    test('a failed fetch shows the broken-image icon', () async {
      final px = await drawnAfterLoad(
        wholeImage('missing.png'),
        fetch: (_) async => throw const FileSystemException('missing'),
      );
      expectBrokenIcon(px);
    });

    test('bytes that are no picture show the broken-image icon', () async {
      final px = await drawnAfterLoad(
        wholeImage('data:image/png;base64,${base64.encode([1, 2, 3])}'),
      );
      expectBrokenIcon(px);
    });
  });

  group('how a bitmap is drawn', () {
    final half = 'data:image/png;base64,${fixture('half.png')}';

    test('image-rendering: pixelated keeps hard pixel edges', () async {
      final smooth = await drawnAfterLoad(wholeImage(half));
      final sharp = await drawnAfterLoad(
        svgOf(
          '<image width="100" height="100" image-rendering="pixelated" '
          'href="$half"/>',
        ),
      );
      expect(smooth.at(45, 50), isNot(0xFFFF0000));
      expect(sharp.at(45, 50), 0xFFFF0000);
      expect(sharp.at(55, 50), 0xFF0000FF);
    });

    test('optimizeSpeed is smoothed, as Chrome draws it', () async {
      final smooth = await drawnAfterLoad(
        svgOf(
          '<g style="image-rendering: optimizeSpeed">'
          '<image width="100" height="100" href="$half"/></g>',
        ),
      );
      expect(smooth.at(45, 50), isNot(0xFFFF0000));
    });

    test('opacity and clip paths apply to an image', () async {
      final px = await drawnAfterLoad(
        svgOf(
          '<clipPath id="c"><rect width="25" height="100"/></clipPath>'
          '<image width="100" height="100" opacity="0.5" '
          'clip-path="url(#c)" href="$half"/>',
        ),
      );
      expect(px.near(10, 50, 0xFFFF7F7F, tolerance: 4), isTrue);
      expect(px.at(40, 50), 0xFFFFFFFF);
    });

    test('an image is drawn through <use>', () async {
      final px = await drawnAfterLoad(
        svgOf(
          '<defs><image id="i" width="50" height="50" '
          'preserveAspectRatio="none" image-rendering="pixelated" '
          'href="$half"/></defs>'
          '<use href="#i" x="50" y="50"/>',
        ),
      );
      expect(px.at(60, 75), 0xFFFF0000);
      expect(px.at(90, 75), 0xFF0000FF);
      expect(px.at(25, 25), 0xFFFFFFFF);
    });

    test('an image fills a pattern', () async {
      final px = await drawnAfterLoad(
        svgOf(
          '<pattern id="p" width="50" height="50" '
          'patternUnits="userSpaceOnUse">'
          '<image width="50" height="50" image-rendering="pixelated" '
          'href="$half"/></pattern>'
          '<rect width="100" height="100" fill="url(#p)"/>',
        ),
      );
      expect(px.at(10, 10), 0xFFFF0000);
      expect(px.at(40, 10), 0xFF0000FF);
      expect(px.at(60, 60), 0xFFFF0000);
      expect(px.at(90, 60), 0xFF0000FF);
    });

    test('an image is a mask', () async {
      final white = base64.encode(
        utf8.encode(
          '<svg xmlns="http://www.w3.org/2000/svg" width="2" height="2">'
          '<rect width="1" height="2" fill="#fff"/></svg>',
        ),
      );
      final px = await drawnAfterLoad(
        svgOf(
          '<mask id="m"><image width="100" height="100" '
          'preserveAspectRatio="none" '
          'href="data:image/svg+xml;base64,$white"/></mask>'
          '<rect width="100" height="100" fill="#00f" mask="url(#m)"/>',
        ),
      );
      expect(px.at(25, 50), 0xFF0000FF);
      expect(px.at(75, 50), 0xFFFFFFFF);
    });

    test('an image is a marker', () async {
      final px = await drawnAfterLoad(
        svgOf(
          '<marker id="k" markerWidth="20" markerHeight="20" '
          'markerUnits="userSpaceOnUse">'
          '<image width="20" height="20" href="data:image/svg+xml;base64,'
          '${base64.encode(utf8.encode(redSvg))}"/></marker>'
          '<path d="M 40 40 L 90 90" stroke="none" marker-start="url(#k)"/>',
        ),
      );
      expect(px.at(50, 50), 0xFFFF0000);
      expect(px.at(20, 20), 0xFFFFFFFF);
    });
  });
}
