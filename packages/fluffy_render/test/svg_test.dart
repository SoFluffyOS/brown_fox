import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Pixels> render(
  String html, {
  String css = '',
  int width = 120,
  int height = 120,
}) async {
  final doc = layoutHtml(
    html,
    css: css,
    width: width.toDouble(),
    height: height.toDouble(),
  );
  return renderPixels(doc, width: width, height: height);
}

Future<Pixels> renderSvgFile(String source, {int size = 100}) async {
  final image = SvgImage.parse(
    source,
    fonts: FontResolver(
      sansSerif: 'Ahem',
      monospace: 'Ahem',
      serif: 'Ahem',
    ).svg,
  )!;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );
  image.paint(canvas, ui.Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()));
  final picture = recorder.endRecording();
  final result = await picture.toImage(size, size);
  final data = (await result.toByteData())!;
  return Pixels(size, size, data);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('inline svg', () {
    test('shapes fill with their attribute colors', () async {
      final px = await render(
        '<svg width="100" height="100" viewBox="0 0 100 100">'
        '<rect x="10" y="10" width="30" height="30" fill="#ff0000"/>'
        '<circle cx="70" cy="70" r="20" fill="#0000ff"/></svg>',
      );
      expect(px.at(20, 20), 0xFFFF0000);
      expect(px.at(70, 70), 0xFF0000FF);
      expect(px.at(90, 20), 0xFFFFFFFF);
    });

    test('the viewBox scales the drawing to the element size', () async {
      final px = await render(
        '<svg width="100" height="100" viewBox="0 0 10 10"><rect width="5" height="5" fill="#00ff00"/></svg>',
      );
      expect(px.at(40, 40), 0xFF00FF00);
      expect(px.at(60, 60), 0xFFFFFFFF);
    });

    test('CSS sets fill and stroke through classes and currentColor', () async {
      final px = await render(
        '<svg width="100" height="100" viewBox="0 0 100 100" style="color:#ff0000">'
        '<path class="a" d="M10 10 H50 V50 H10 Z"/></svg>',
        css: '.a { fill: currentColor }',
      );
      expect(px.at(30, 30), 0xFFFF0000);
    });

    test('stroke only paths draw their outline', () async {
      final px = await render(
        '<svg width="100" height="100" viewBox="0 0 100 100">'
        '<path d="M10 50 H90" fill="none" stroke="#0000ff" stroke-width="10"/></svg>',
      );
      expect(px.at(50, 50), 0xFF0000FF);
      expect(px.at(50, 30), 0xFFFFFFFF);
    });

    test('linear gradients from defs fill shapes', () async {
      final px = await render(
        '<svg width="100" height="100" viewBox="0 0 100 100"><defs>'
        '<linearGradient id="g" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#ff0000"/>'
        '<stop offset="1" stop-color="#0000ff"/></linearGradient></defs>'
        '<rect width="100" height="100" fill="url(#g)"/></svg>',
      );
      expect((px.at(3, 50) >> 16) & 0xFF, greaterThan(220));
      expect(px.at(96, 50) & 0xFF, greaterThan(220));
    });

    test('the copy a use shows inherits custom properties and colors from '
        'the use', () async {
      final px = await render(
        '<svg width="0" height="0" style="position:absolute"><symbol '
        'id="s" viewBox="0 0 10 10"><path class="back" d="M0 0 H10 V5 H0 Z"/>'
        '<path class="front" d="M0 5 H10 V10 H0 Z"/></symbol></svg>'
        '<div class="pink" style="color:#0000ff"><svg width="100" '
        'height="100"><use href="#s"/></svg></div>',
        css:
            '.pink { --folder: #ff0000 } .back { fill: var(--folder) }'
            ' .front { fill: currentColor }',
      );
      expect(px.at(50, 25), 0xFFFF0000);
      expect(px.at(50, 75), 0xFF0000FF);
    });

    test('use draws a referenced symbol and groups apply transforms', () async {
      final px = await render(
        '<svg width="100" height="100" viewBox="0 0 100 100">'
        '<defs><rect id="r" width="20" height="20" fill="#ff0000"/></defs>'
        '<g transform="translate(50 50)"><use href="#r"/></g></svg>',
      );
      expect(px.at(60, 60), 0xFFFF0000);
      expect(px.at(10, 10), 0xFFFFFFFF);
    });

    test('arcs and relative commands parse', () async {
      final px = await render(
        '<svg width="100" height="100" viewBox="0 0 100 100">'
        '<path d="M10 50 a40 40 0 0 1 80 0 z" fill="#ff0000"/></svg>',
      );
      expect(px.at(50, 30), 0xFFFF0000);
      expect(px.at(50, 70), 0xFFFFFFFF);
    });

    test('an svg without width and height takes the viewBox shape', () async {
      final doc = layoutHtml(
        '<div style="width:200px"><svg id="s" viewBox="0 0 20 10" style="width:100px"></svg></div>',
        width: 300,
      );
      final box = doc.layout.borderBoxInDocument(doc.byId('s'));
      expect(box.width, 100);
      expect(box.height, 50);
    });
  });

  group('svg files', () {
    test('a standalone document renders at any size', () async {
      final px = await renderSvgFile(
        '<?xml version="1.0"?><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
        '<style>.x{fill:#ff0000}</style><rect class="x" width="5" height="5"/></svg>',
      );
      expect(px.at(20, 20), 0xFFFF0000);
      expect(px.at(80, 80), 0xFFFFFFFF);
    });
  });

  group('mask', () {
    const defs =
        '<mask id="m" x="0" y="0" width="100" height="100">'
        '<rect width="50" height="100" fill="white"/></mask>';

    test('a luminance mask keeps what its white area covers', () async {
      final px = await renderSvgFile(
        '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">'
        '$defs<rect width="100" height="100" fill="#ff0000" mask="url(#m)"/></svg>',
      );
      expect(px.at(20, 50), 0xFFFF0000);
      expect(px.at(80, 50), 0xFFFFFFFF);
    });

    test('mask-type alpha uses opacity, not brightness', () async {
      final px = await renderSvgFile(
        '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">'
        '<mask id="m" style="mask-type:alpha"><rect width="50" height="100" fill="black"/></mask>'
        '<rect width="100" height="100" fill="#0000ff" mask="url(#m)"/></svg>',
      );
      expect(px.at(20, 50), 0xFF0000FF);
      expect(px.at(80, 50), 0xFFFFFFFF);
    });
  });

  test('an inline svg with opacity is faded once', () async {
    final px = await render(
      '<svg width="100" height="100" style="opacity:0.5">'
      '<rect width="100" height="100" fill="#ff0000"/></svg>',
    );
    final pixel = px.at(50, 50);
    // Half red over white: green and blue at half, not three quarters.
    expect((pixel >> 8) & 0xFF, inInclusiveRange(125, 130));
  });

  test('filter: url() draws an HTML box through an SVG filter', () async {
    final px = await render(
      '<svg width="0" height="0" style="position:absolute">'
      '<filter id="f" x="0" y="0" width="1" height="1">'
      '<feFlood flood-color="#00ff00"/><feComposite in2="SourceAlpha" '
      'operator="in"/></filter><filter id="none"></filter></svg>'
      '<div style="width:50px;height:50px;background:#f00;filter:url(#f)">'
      '</div><div style="width:50px;height:50px;background:#f00;'
      'filter:url(#none)"></div>',
    );
    expect(px.at(25, 25), 0xFF00FF00);
    // A filter without primitives hides the box.
    expect(px.at(25, 75), 0xFFFFFFFF);
    expect(px.at(75, 25), 0xFFFFFFFF);
  });
}
