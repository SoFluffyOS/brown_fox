import 'package:fluffy_svg/testing/testing.dart';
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
