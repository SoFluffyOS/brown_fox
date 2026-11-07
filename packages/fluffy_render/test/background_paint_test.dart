import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Pixels> render(
  String html, {
  String css = '',
  int width = 200,
  int height = 100,
}) async {
  final doc = layoutHtml(
    html,
    css: css,
    width: width.toDouble(),
    height: height.toDouble(),
  );
  return renderPixels(doc, width: width, height: height);
}

Matcher nearColor(int expected) => predicate<int>((actual) {
  for (final shift in const [16, 8, 0]) {
    final a = (actual >> shift) & 0xFF;
    final e = (expected >> shift) & 0xFF;
    if ((a - e).abs() > 24) return false;
  }
  return true;
}, 'is close to ${expected.toRadixString(16)}');

int red(int color) => (color >> 16) & 0xFF;
int green(int color) => (color >> 8) & 0xFF;
int blue(int color) => color & 0xFF;

final class _OneSvg extends ReplacedSizes {
  const _OneSvg(this.vector);

  final SvgImage vector;

  @override
  SvgImage? svgForUrl(String url) => vector;
}

/// Parses an SVG data URL as a page's image loader does.
final class _DataSvg extends ReplacedSizes {
  const _DataSvg();

  static const _prefix = 'data:image/svg+xml;utf8,';

  @override
  SvgImage? svgForUrl(String url) {
    if (!url.startsWith(_prefix)) return null;
    return SvgImage.parse(
      Uri.decodeFull(url.substring(_prefix.length)),
      fonts: FontResolver().svg,
    );
  }
}

final class _OneImage extends ReplacedSizes {
  _OneImage(this.picture);

  final ui.Image picture;

  @override
  ui.Image? imageForUrl(String url) => picture;
}

Future<ui.Image> quadrants() {
  final completer = Completer<ui.Image>();
  final bytes = Uint8List.fromList([
    255,
    0,
    0,
    255,
    0,
    255,
    0,
    255,
    0,
    0,
    255,
    255,
    255,
    255,
    255,
    255,
  ]);
  ui.decodeImageFromPixels(
    bytes,
    2,
    2,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('background images', () {
    Future<Pixels> paint(ui.Image image, String style) async {
      final doc = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
        replacedSizes: _OneImage(image),
      );
      doc.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
      doc.loadString('<div style="width:80px;height:80px;$style"></div>');
      doc.pump(200, 100);
      return renderPixels(doc, width: 200, height: 100);
    }

    test(
      'background-size stretches an image and no-repeat draws it once',
      () async {
        final image = await quadrants();
        final px = await paint(
          image,
          'background: url(a.png) no-repeat; background-size: 40px 40px',
        );
        expect(px.at(10, 10), nearColor(0xFFFF0000));
        expect(px.at(30, 10), nearColor(0xFF00FF00));
        expect(px.at(10, 30), nearColor(0xFF0000FF));
        expect(px.at(60, 10), nearColor(0xFFFFFFFF));
      },
    );

    test('repeat tiles the image across the box', () async {
      final image = await quadrants();
      final px = await paint(
        image,
        'background-image: url(a.png); background-size: 40px 40px',
      );
      expect(px.at(50, 10), nearColor(0xFFFF0000));
      expect(px.at(70, 70), nearColor(0xFFFFFFFF));
    });

    test('position centers the image and cover fills the box', () async {
      final image = await quadrants();
      final centered = await paint(
        image,
        'background: url(a.png) no-repeat center; background-size: 20px 20px',
      );
      expect(centered.at(35, 35), nearColor(0xFFFF0000));
      expect(centered.at(10, 10), nearColor(0xFFFFFFFF));
      final cover = await paint(
        image,
        'background: url(a.png) no-repeat; background-size: cover',
      );
      expect(cover.at(10, 10), nearColor(0xFFFF0000));
      expect(cover.at(70, 70), nearColor(0xFFFFFFFF));
    });
  });

  group('gradients', () {
    test(
      'a horizontal linear gradient runs from the first color to the last',
      () async {
        final px = await render(
          '<div style="width:100px;height:20px;background:linear-gradient(to right, #ff0000, #0000ff)"></div>',
        );
        expect(red(px.at(2, 10)), greaterThan(230));
        expect(blue(px.at(2, 10)), lessThan(25));
        expect(blue(px.at(97, 10)), greaterThan(230));
        expect(red(px.at(97, 10)), lessThan(25));
        final middle = px.at(50, 10);
        expect(red(middle), closeTo(128, 12));
        expect(blue(middle), closeTo(128, 12));
      },
    );

    test('an angle and hard color stops make bands', () async {
      final px = await render(
        '<div style="width:100px;height:20px;background:linear-gradient(90deg, #ff0000 50%, #00ff00 50%)"></div>',
      );
      expect(px.at(20, 10), 0xFFFF0000);
      expect(px.at(80, 10), 0xFF00FF00);
    });

    test('a stop at a calc() of a percentage and pixels sits at their sum, '
        'as grid line backgrounds put it', () async {
      final px = await render(
        '<div style="width:100px;height:20px;background-color:#ffffff;'
        'background-image:linear-gradient(to right, transparent '
        'calc(100% - 10px), #ff0000 0)">'
        '</div>',
      );
      expect(px.at(50, 10), 0xFFFFFFFF);
      expect(px.at(85, 10), 0xFFFFFFFF);
      expect(px.at(95, 10), 0xFFFF0000);
    });

    test('a vertical gradient defaults to top to bottom', () async {
      final px = await render(
        '<div style="width:40px;height:100px;background:linear-gradient(#000000, #ffffff)"></div>',
      );
      expect(red(px.at(10, 2)), lessThan(20));
      expect(red(px.at(10, 97)), greaterThan(235));
    });

    test('a radial gradient is centered', () async {
      final px = await render(
        '<div style="width:100px;height:100px;background:radial-gradient(circle, #ffffff, #000000)"></div>',
      );
      expect(red(px.at(50, 50)), greaterThan(225));
      expect(red(px.at(2, 2)), lessThan(40));
    });

    test('transparent stops do not darken the fade', () async {
      final px = await render(
        '<div style="width:100px;height:20px;background:linear-gradient(to right, transparent, #ff0000)"></div>',
      );
      final middle = px.at(50, 10);
      expect(red(middle), greaterThan(240));
      expect(green(middle), greaterThan(110));
    });
  });

  group('shadows and outlines', () {
    test('an outer shadow paints outside the box and not under it', () async {
      final px = await render(
        '<div style="margin:30px;width:40px;height:20px;background:#ffffff;box-shadow:0 0 0 10px #ff0000"></div>',
      );
      expect(px.at(60, 40), 0xFFFFFFFF);
      expect(px.at(25, 40), 0xFFFF0000);
      expect(px.at(5, 5), 0xFFFFFFFF);
    });

    test('a blurred shadow fades out', () async {
      final px = await render(
        '<div style="margin:40px;width:40px;height:20px;background:#ffffff;box-shadow:0 0 20px #000000"></div>',
      );
      final near = px.at(37, 50);
      final far = px.at(15, 50);
      expect(red(near), lessThan(red(far)));
    });

    test('an inset shadow paints inside the box', () async {
      final px = await render(
        '<div style="margin:20px;width:60px;height:40px;background:#ffffff;box-shadow:inset 0 0 0 5px #0000ff"></div>',
      );
      expect(px.at(22, 40), 0xFF0000FF);
      expect(px.at(50, 40), 0xFFFFFFFF);
    });

    test('an outline set off a square box keeps square corners', () async {
      final px = await render(
        '<div style="margin:20px;width:40px;height:20px;'
        'outline:4px solid #00ff00;outline-offset:4px"></div>',
      );
      expect(px.at(12, 12), 0xFF00FF00);
      expect(px.at(67, 47), 0xFF00FF00);
    });

    test('an outline sits outside the border box', () async {
      final px = await render(
        '<div style="margin:20px;width:40px;height:20px;outline:4px solid #00ff00"></div>',
      );
      expect(px.at(18, 30), 0xFF00FF00);
      expect(px.at(30, 30), 0xFFFFFFFF);
    });
  });

  test('a background of currentcolor is painted in the box\'s color, '
      'its own or inherited', () async {
    final px = await render(
      '<div style="color:#f00"><div style="width:20px;height:20px;'
      'background-color:currentcolor"></div><div class="p"></div></div>',
      css:
          '.p::after { display:block; content:""; width:20px; height:20px; '
          'background:currentColor; color:#00f }',
    );
    expect(px.at(10, 10), nearColor(0xFFFF0000));
    expect(px.at(10, 30), nearColor(0xFF0000FF));
  });

  test('a body gradient paints the whole canvas', () async {
    final px = await render(
      '<p>x</p>',
      css: 'body { background: linear-gradient(to right, #ff0000, #0000ff) }',
    );
    expect(red(px.at(2, 90)), greaterThan(200));
    expect(blue(px.at(197, 90)), greaterThan(200));
  });

  group('masks', () {
    test('a gradient mask fades the element out', () async {
      final px = await render(
        '<div style="width:100px;height:20px;background:#ff0000;'
        '-webkit-mask-image:linear-gradient(to right, #000000, transparent)"></div>',
      );
      expect(px.at(2, 10) & 0xFF, lessThan(80));
      expect(px.at(97, 10), nearColor(0xFFFFFFFF));
    });

    test('the escaped quotes of a double-quoted data URL are quotes', () async {
      final doc = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
        replacedSizes: const _DataSvg(),
      );
      doc.extraSheets.add(
        'body { margin: 0 } #m { width: 40px; height: 40px; '
        'background: #0000ff; mask-size: 40px 40px; mask-image: '
        r'url("data:image/svg+xml;utf8,<svg xmlns=\"http://www.w3.org/2000/svg\" '
        r'viewBox=\"0 0 10 10\"><rect width=\"5\" height=\"10\"/></svg>") }',
      );
      doc.loadString('<div id="m"></div>');
      doc.pump(200, 100);
      final px = await renderPixels(doc, width: 200, height: 100);
      expect(px.at(10, 20), nearColor(0xFF0000FF));
      expect(px.at(30, 20), nearColor(0xFFFFFFFF));
    });

    test('an svg mask cuts a shape out of a solid color', () async {
      final doc = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
        replacedSizes: _OneSvg(
          SvgImage.parse(
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><rect width="5" height="10"/></svg>',
            fonts: FontResolver().svg,
          )!,
        ),
      );
      doc.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
      doc.loadString(
        '<div style="width:40px;height:40px;background:#0000ff;'
        'mask-image:url(m.svg);mask-size:40px 40px;mask-repeat:no-repeat"></div>',
      );
      doc.pump(200, 100);
      final px = await renderPixels(doc, width: 200, height: 100);
      expect(px.at(10, 20), nearColor(0xFF0000FF));
      expect(px.at(30, 20), nearColor(0xFFFFFFFF));
    });
  });

  group('background-clip: text', () {
    test('shows the background only where the glyphs are', () async {
      final pixels = await render(
        '<div id="t">MMMM</div>',
        css:
            '#t { font-size: 40px; width: 160px; background: #00ff00; '
            'background-clip: text; -webkit-text-fill-color: transparent; '
            'color: #000 }',
        width: 200,
        height: 80,
      );
      final inside = <int>[];
      var green = 0;
      var other = 0;
      for (var y = 0; y < 60; y++) {
        for (var x = 0; x < 160; x++) {
          final c = pixels.at(x, y);
          inside.add(c);
          if ((c >> 8) & 0xFF > 200 && (c >> 16) & 0xFF < 60) {
            green++;
          } else if (c != 0xFFFFFFFF) {
            other++;
          }
        }
      }
      // Some pixels carry the background colour, and the box itself is not
      // a solid block of it.
      expect(green, greaterThan(200));
      expect(inside.where((c) => c == 0xFFFFFFFF).length, greaterThan(2000));
      expect(other, lessThan(green));
    });

    test('a child clipping its own background to its text shows it over '
        'the one it is clipped in', () async {
      final pixels = await render(
        '<div id="t"><span id="c">MMMM</span></div>',
        css:
            '#t { font-size: 40px; background: #00ff00; '
            'background-clip: text; -webkit-text-fill-color: transparent } '
            '#c { display: inline-block; background: #ff0000; '
            'background-clip: text }',
        width: 200,
        height: 80,
      );
      var reds = 0;
      var greens = 0;
      for (var y = 0; y < 60; y++) {
        for (var x = 0; x < 160; x++) {
          final c = pixels.at(x, y);
          if (red(c) > 200 && green(c) < 60) reds++;
          if (green(c) > 200 && red(c) < 60) greens++;
        }
      }
      expect(reds, greaterThan(200));
      expect(greens, lessThan(20));
    });
  });

  group('units and attachment', () {
    test('em and ch in a background size are those of the element', () async {
      final pixels = await render(
        '<div id="t"></div>',
        css:
            '#t { font-size: 40px; width: 200px; height: 40px; '
            'background: linear-gradient(#ff0000, #ff0000) no-repeat; '
            'background-size: 2em 1em }',
      );
      expect(pixels.at(70, 20), nearColor(0xFFFF0000));
      expect(pixels.at(90, 20), nearColor(0xFFFFFFFF));
    });

    test('a math function of relative lengths in a background size is '
        'worked out', () async {
      final pixels = await render(
        '<div id="t"></div>',
        css:
            '#t { font-size: 40px; width: 200px; height: 40px; '
            'background: linear-gradient(#ff0000, #ff0000) no-repeat; '
            'background-size: max(calc(1em + 4px), 10px) 100% }',
      );
      expect(pixels.at(42, 20), nearColor(0xFFFF0000));
      expect(pixels.at(46, 20), nearColor(0xFFFFFFFF));
    });

    test('a fixed background is placed against the viewport', () async {
      final pixels = await render(
        '<div id="t"></div>',
        css:
            'body { margin: 0 } #t { margin-top: 50px; height: 50px; '
            'background: linear-gradient(#ff0000 50%, #0000ff 50%) fixed }',
      );
      expect(pixels.at(100, 55), nearColor(0xFF0000FF));
      expect(pixels.at(100, 95), nearColor(0xFF0000FF));
    });
  });

  group('filter', () {
    test('blur softens an edge', () async {
      final pixels = await render(
        '<div id="b"></div>',
        css:
            '#b { width: 60px; height: 60px; margin: 20px; background: #000; '
            'filter: blur(6px) }',
        width: 100,
        height: 100,
      );
      // Mid-edge pixels are neither black nor white.
      final edge = pixels.at(20, 50) & 0xFF;
      expect(edge, inInclusiveRange(40, 215));
      expect(pixels.at(50, 50) & 0xFF, lessThan(40));
    });

    test('invert flips colours and grayscale removes them', () async {
      final inverted = await render(
        '<div id="b"></div>',
        css:
            '#b { width: 40px; height: 40px; background: #ff0000; filter: invert(1) }',
        width: 60,
        height: 60,
      );
      expect(inverted.at(10, 10), nearColor(0xFF00FFFF));
      final gray = await render(
        '<div id="b"></div>',
        css:
            '#b { width: 40px; height: 40px; background: #ff0000; filter: grayscale(1) }',
        width: 60,
        height: 60,
      );
      final c = gray.at(10, 10);
      expect((red(c) - green(c)).abs(), lessThan(10));
    });
  });

  group('border-image', () {
    Future<Pixels> paint(ui.Image? image, String style) {
      final doc = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
        replacedSizes: switch (image) {
          final loaded? => _OneImage(loaded),
          null => const ReplacedSizes(),
        },
      );
      doc.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
      doc.loadString(
        '<div style="width:60px;height:60px;border:10px solid #000;$style"></div>',
      );
      doc.pump(200, 100);
      return renderPixels(doc, width: 200, height: 100);
    }

    test('the corners of the image fill the corners of the border', () async {
      final image = await quadrants();
      final px = await paint(image, 'border-image: url(a.png) 1 stretch');
      expect(px.at(5, 5), nearColor(0xFFFF0000));
      expect(px.at(75, 5), nearColor(0xFF00FF00));
      expect(px.at(5, 75), nearColor(0xFF0000FF));
      expect(px.at(75, 75), nearColor(0xFFFFFFFF));
      // The padding box stays empty without `fill`.
      expect(px.at(40, 40), nearColor(0xFFFFFFFF));
    });

    test('the prefixed spelling is read and edges tile', () async {
      final image = await quadrants();
      // Slice only the left column of the image: it tiles down the left edge.
      final px = await paint(
        image,
        '-webkit-border-image: url(a.png) 0 1 0 0 repeat',
      );
      // Right edge uses the image's right column; red and blue alternate.
      expect(px.at(75, 20), isNot(nearColor(0xFF000000)));
      // A zero-width slice leaves that side of the border empty.
      expect(px.at(5, 20), nearColor(0xFFFFFFFF));
    });

    test('a border-image that is not loaded leaves the plain border', () async {
      final px = await paint(null, 'border-image: url(a.png) 1 stretch');
      expect(px.at(5, 20), nearColor(0xFF000000));
    });
  });

  group('inline backgrounds', () {
    test('a gradient on an inline span shows behind its text', () async {
      final pixels = await render(
        '<p style="margin:0;font-size:30px"><span id="s" style="background: linear-gradient(#00ff00, #00ff00)">M M M</span></p>',
        width: 200,
        height: 60,
      );
      var green = 0;
      for (var y = 0; y < 40; y++) {
        for (var x = 0; x < 140; x++) {
          final c = pixels.at(x, y);
          if (green1(c)) green++;
        }
      }
      // The spaces between the solid glyphs show the gradient.
      expect(green, greaterThan(300));
    });

    test('background-clip: text on a span fills only the glyphs', () async {
      final pixels = await render(
        '<p style="margin:0;font-size:30px"><span style="background: #00ff00; background-clip: text; -webkit-text-fill-color: transparent">M M M</span></p>',
        width: 200,
        height: 60,
      );
      var green = 0;
      var black = 0;
      var white = 0;
      for (var y = 0; y < 40; y++) {
        for (var x = 0; x < 140; x++) {
          final c = pixels.at(x, y);
          if (green1(c)) {
            green++;
          } else if (c == 0xFFFFFFFF) {
            white++;
          } else if ((c & 0xFF) < 60 && ((c >> 8) & 0xFF) < 60) {
            black++;
          }
        }
      }
      // Three solid glyphs fill green, the two spaces stay unpainted.
      expect(green, greaterThan(1500));
      expect(white, greaterThan(500));
      // The text itself is not also painted in its own colour.
      expect(black, lessThan(10));
    });

    test(
      'prefixed gradient with a transparent fill colour clips to text',
      () async {
        final pixels = await render(
          '<p style="margin:0;font-size:60px;font-weight:900"><span style="color: #000; -webkit-text-fill-color: transparent; background: -webkit-linear-gradient(0deg, #00ff00, #0000ff); -webkit-background-clip: text">MMMM</span></p>',
          width: 240,
          height: 80,
        );
        var greenish = 0;
        var bluish = 0;
        var black = 0;
        for (var y = 0; y < 58; y++) {
          for (var x = 0; x < 240; x++) {
            final c = pixels.at(x, y);
            if (c == 0xFFFFFFFF || c >> 24 != 0xFF) continue;
            if (x < 60 && green(c) > 150 && blue(c) < 100) greenish++;
            if (x > 180 && blue(c) > 150 && green(c) < 100) bluish++;
            if (red(c) < 30 && green(c) < 30 && blue(c) < 30) black++;
          }
        }
        expect(greenish, greaterThan(300));
        expect(bluish, greaterThan(300));
        expect(black, lessThan(20));
      },
    );
  });

  test(
    'a painter that keeps gradient shaders draws the same at any scroll',
    () async {
      final doc = layoutHtml(
        '<div style="height:300px;background:linear-gradient(#f00,#00f)"></div>'
        '<div style="height:300px;background:radial-gradient(#0f0,#000)"></div>',
        width: 200,
        height: 100,
      );
      final kept = HtmlPainter(doc);
      Future<ByteData?> frame(HtmlPainter painter, double scroll) async {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder)
          ..drawRect(
            const ui.Rect.fromLTWH(0, 0, 200, 100),
            ui.Paint()..color = const ui.Color(0xFFFFFFFF),
          )
          ..translate(0, -scroll);
        painter.paint(canvas, ui.Rect.fromLTWH(0, scroll, 200, 100));
        final image = await recorder.endRecording().toImage(200, 100);
        final data = await image.toByteData();
        image.dispose();
        return data;
      }

      for (final scroll in [0.0, 40.0, 250.0, 40.0, 0.0]) {
        final reused = await frame(kept, scroll);
        final fresh = await frame(HtmlPainter(doc), scroll);
        expect(
          reused?.buffer.asUint8List(),
          fresh?.buffer.asUint8List(),
          reason: 'scroll $scroll',
        );
      }
      kept.dispose();
    },
  );

  test('a ::first-line background is painted behind the first line\'s '
      'text, as tall as its font', () async {
    final px = await render(
      '<p id="p" style="width:60px;font:10px/20px Ahem;margin:0">'
      'aa bb cc</p>',
      css: '#p::first-line { background: #00ff00 }',
    );
    // Between the words of the first line, inside its font's height.
    expect(px.at(25, 10), nearColor(0xFF00FF00));
    // Past the line's last glyph, above the font, and on the next line.
    expect(px.at(55, 10), nearColor(0xFFFFFFFF));
    expect(px.at(25, 2), nearColor(0xFFFFFFFF));
    expect(px.at(25, 30), nearColor(0xFFFFFFFF));
  });
}

bool green1(int c) => ((c >> 8) & 0xFF) > 200 && ((c >> 16) & 0xFF) < 60;
