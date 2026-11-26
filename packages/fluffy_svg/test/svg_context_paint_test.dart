import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

String svg(String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" '
    'xmlns:xlink="http://www.w3.org/1999/xlink" width="100" height="100" '
    'viewBox="0 0 100 100">$body</svg>';

void main() {
  group('svg context paints', () {
    test('a copy takes the fill and stroke of its use', () async {
      final px = await renderSvg(
        svg(
          '<defs><rect id="r" x="20" y="20" width="60" height="60" '
          'fill="context-stroke" stroke="context-fill" stroke-width="10"/>'
          '</defs><use xlink:href="#r" fill="#0000ff" stroke="#008000"/>',
        ),
      );
      expect(px.at(50, 50), 0xFF008000);
      expect(px.at(20, 50), 0xFF0000FF);
    });

    test('the innermost use is the context of a nested copy', () async {
      final px = await renderSvg(
        svg(
          '<defs><rect id="r" width="100" height="100" fill="context-fill"/>'
          '</defs><use id="u" xlink:href="#r" fill="#008000"/>'
          '<use xlink:href="#u" fill="#ff0000"/>',
        ),
      );
      expect(px.at(50, 50), 0xFF008000);
    });

    test('a gradient a use gives is laid out on the use\'s box, not on '
        'each shape it shows', () async {
      // Two halves of the use's box: the gradient runs once across both,
      // red on the left half, blue on the right, not once across each.
      final px = await renderSvg(
        svg(
          '<linearGradient id="g"><stop offset="0.5" stop-color="#ff0000"/>'
          '<stop offset="0.5" stop-color="#0000ff"/></linearGradient>'
          '<defs><g id="halves">'
          '<rect width="50" height="100" fill="context-fill"/>'
          '<rect x="50" width="50" height="100" fill="context-fill"/>'
          '</g></defs><use xlink:href="#halves" fill="url(#g)"/>',
        ),
      );
      expect(px.at(10, 50), 0xFFFF0000);
      expect(px.at(40, 50), 0xFFFF0000);
      expect(px.at(60, 50), 0xFF0000FF);
      expect(px.at(90, 50), 0xFF0000FF);
    });

    test('the gradient is laid out in the use\'s user space, before the '
        'shape\'s own transform', () async {
      final px = await renderSvg(
        svg(
          '<linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" '
          'x2="100"><stop offset="0.5" stop-color="#ff0000"/>'
          '<stop offset="0.5" stop-color="#0000ff"/></linearGradient>'
          '<defs><rect id="r" width="50" height="100" '
          'transform="translate(50 0)" fill="context-fill"/></defs>'
          '<use xlink:href="#r" fill="url(#g)"/>',
        ),
      );
      expect(px.at(60, 50), 0xFF0000FF);
    });

    test('a pattern a use gives fills and strokes its copy', () async {
      final px = await renderSvg(
        svg(
          '<pattern id="p" patternUnits="userSpaceOnUse" width="10" '
          'height="10"><rect width="10" height="10" fill="#008000"/>'
          '</pattern><defs><g id="g"><rect x="20" y="20" width="60" '
          'height="60" fill="context-fill" stroke="context-stroke" '
          'stroke-width="10"/></g></defs>'
          '<use xlink:href="#g" fill="url(#p)" stroke="url(#p)"/>',
        ),
      );
      expect(px.at(50, 50), 0xFF008000);
      expect(px.at(17, 50), 0xFF008000);
    });

    test('without a context element the paint is none', () async {
      final px = await renderSvg(
        svg('<rect width="100" height="100" fill="context-fill"/>'),
      );
      expect(px.at(50, 50), 0xFFFFFFFF);
    });

    test('a marker takes the paints of its shape', () async {
      final px = await renderSvg(
        svg(
          '<marker id="m" markerUnits="userSpaceOnUse" markerWidth="20" '
          'markerHeight="20" refX="10" refY="10"><rect width="20" '
          'height="20" fill="context-stroke"/></marker>'
          '<line x1="20" y1="50" x2="80" y2="50" stroke="#008000" '
          'marker-start="url(#m)"/>',
        ),
      );
      expect(px.at(15, 45), 0xFF008000);
    });
  });
}
