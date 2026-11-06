import 'dart:ui';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

/// Pages of transformed SVG elements; the expected boxes are what Chrome's
/// getBoundingClientRect() gives for them.
const String turnedShapes =
    '<!doctype html><html><head><style>body{margin:8px;font:16px sans-serif} .r{rotate:90deg;transform-origin:center} .c{transform:rotate(45deg);transform-origin:50% 50%;transform-box:fill-box} .s{transform:scale(2)}</style></head><body>'
    '<svg id="a" width="200" height="120" viewBox="0 0 100 60" style="border:1px solid #000">'
    ' <g id="g1" transform="translate(10,20) rotate(30)"><rect id="r1" width="20" height="10" fill="red"/></g>'
    ' <path id="p1" class="r" d="M10 10 L30 10 L30 20 Z" fill="blue"/>'
    ' <rect id="r2" class="c" x="60" y="10" width="20" height="10" fill="green"/>'
    ' <rect id="r3" class="s" x="5" y="40" width="10" height="5" fill="orange"/>'
    ' <svg id="n1" x="50" y="30" width="40" height="20" viewBox="0 0 10 5"><rect id="r4" x="2" y="1" width="4" height="2" transform="skewX(20)"/></svg>'
    ' '
    '</svg>'
    '<div style="transform:rotate(10deg);width:300px"><svg id="b" width="100" height="50"><circle id="c1" cx="50" cy="25" r="10" transform="translate(5 5) scale(1.5)"/></svg></div>'
    '</body></html>';

const String nestedTransforms =
    '<!doctype html><html><head><style>body{margin:0} svg{display:block} .o{transform:translate(10px,5px) rotate(20deg)} .p{padding:7px;border:3px solid}</style></head><body>'
    '<svg id="a" class="p" width="200" height="100" viewBox="0 0 400 200" preserveAspectRatio="xMidYMid slice" style="margin:10px">'
    ' <g id="g1" style="transform:translate(20px,10px) scale(1.5)"><g id="g2" transform="rotate(-15 50 50)"><rect id="r1" x="10" y="10" width="40" height="20" stroke="#000" stroke-width="10"/><circle id="c1" cx="80" cy="40" r="10"/></g></g>'
    ' <use id="u1" href="#r1" x="200" y="50" transform="scale(0.5)"/>'
    ' <line id="l1" x1="10" y1="150" x2="300" y2="180" stroke="#000" transform="matrix(1 0.2 0 1 5 0)"/>'
    ' '
    '</svg>'
    '<div style="padding:20px"><svg id="b" class="o" width="150" height="80" viewBox="0 0 150 80"><g transform="translate(30 20)"><polygon id="pg" points="0,0 40,0 20,30" transform="rotate(45 20 15)"/></g></svg></div>'
    '<svg id="c" width="120" height="60"><svg id="n" x="10" y="10" width="50%" height="40" viewBox="0 0 20 20" preserveAspectRatio="none"><rect id="r5" x="5" y="5" width="10" height="10" transform="rotate(45 10 10)"/></svg></svg>'
    '</body></html>';

void _near(Rect rect, List<double> expected) {
  final actual = [rect.left, rect.top, rect.width, rect.height];
  for (var index = 0; index < 4; index++) {
    expect(actual[index], closeTo(expected[index], 0.05));
  }
}

Rect _box(FluffyDocument document, String id) =>
    ClientRects(document.layout).of(document.byId(id)).single;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('client rects of SVG elements', () {
    test('a shape turned about its own box (transform-box: fill-box)', () {
      final document = layoutHtml(
        turnedShapes,
        width: 800,
        height: 600,
        resetBody: false,
      );
      _near(_box(document, 'r2'), [127.79, 17.79, 42.43, 42.43]);
      _near(_box(document, 'r1'), [19, 49, 44.64, 37.32]);
      _near(_box(document, 'p1'), [129, -11, 20, 40]);
    });

    test('a group holds the boxes of its children carried as boxes', () {
      final document = layoutHtml(
        nestedTransforms,
        width: 800,
        height: 600,
        resetBody: false,
      );
      _near(_box(document, 'g1'), [30.76, 25.76, 65.72, 44.51]);
      _near(_box(document, 'r1'), [30.76, 33.52, 32.86, 22.25]);
      _near(_box(document, 'u1'), [72.5, 35, 10, 5]);
      _near(_box(document, 'l1'), [27.5, 96, 145, 44]);
      _near(_box(document, 'r5'), [18.79, 275.86, 42.43, 28.28]);
    });

    test('a use of a symbol has the box of the symbol fitted into it', () {
      final document = layoutHtml(
        '<!doctype html><html><body style="margin:8px">'
        '<svg width="0" height="0" style="position:absolute"><defs>'
        '<symbol id="s" viewBox="0 0 10 10">'
        '<rect x="2" y="1" width="6" height="8"/></symbol></defs></svg>'
        '<svg width="40" height="40" style="display:block">'
        '<use id="a" href="#s"/></svg>'
        '<svg width="40" height="40" style="display:block">'
        '<use id="b" href="#s" width="20" height="20" x="5" y="5"/></svg>'
        '</body></html>',
        width: 800,
        height: 600,
        resetBody: false,
      );
      // As Chrome places them on the line_probe page svguse: scaled by 4
      // into the whole viewport, by 2 into the size of the use.
      _near(_box(document, 'a'), [16, 12, 24, 32]);
      _near(_box(document, 'b'), [17, 55, 12, 16]);
    });

    test('a shape in a turned svg is carried once, by every transform', () {
      final document = layoutHtml(
        nestedTransforms,
        width: 800,
        height: 600,
        resetBody: false,
      );
      _near(_box(document, 'pg'), [61.17, 167.29, 44.09, 48.93]);
    });
  });

  group('foreignObject', () {
    const page =
        '<!doctype html><style>body { margin: 0 }</style>'
        '<svg width="200" height="100" viewBox="0 0 100 50">'
        '<foreignObject id="f" x="10" y="5" width="40" height="20" '
        'transform="translate(5 2)"><div id="d" '
        'xmlns="http://www.w3.org/1999/xhtml" style="width:30px;height:10px;'
        'margin:2px;background:#00f"></div></foreignObject></svg>';

    test('lays out its content in its box and measures it on the page', () {
      final document = layoutHtml(page, width: 400, height: 300);
      // Its box, moved and scaled twice by the view box.
      _near(_box(document, 'f'), [30, 14, 80, 40]);
      _near(_box(document, 'd'), [34, 18, 60, 20]);
    });

    test('a CSS transform of its content moves the content\'s box', () {
      final document = layoutHtml(
        page.replaceFirst(
          'margin:2px;',
          'margin:2px;transform:translate(10px,0);',
        ),
        width: 400,
        height: 300,
      );
      // 10 pixels of its user space, twice that on the page.
      _near(_box(document, 'd'), [54, 18, 60, 20]);
    });

    test('a pointer over its content hits the content', () {
      final document = layoutHtml(page, width: 400, height: 300);
      final hits = HitTester(document.layout);
      expect(hits.hitTest(60, 28), document.byId('d'));
      expect(hits.hitTest(36, 16), isNot(document.byId('d')));
    });

    test('paints its content where it stands, scaled', () async {
      final document = layoutHtml(page, width: 400, height: 300);
      final px = await renderPixels(document, width: 200, height: 100);
      expect(px.at(60, 28), 0xFF0000FF);
      expect(px.at(32, 16), 0xFFFFFFFF);
      expect(px.at(100, 28), 0xFFFFFFFF);
    });
  });
}
