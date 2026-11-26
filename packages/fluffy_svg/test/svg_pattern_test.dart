import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

String svg(String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" '
    'viewBox="0 0 100 100">$body</svg>';

void main() {
  group('svg patterns', () {
    test('a user-space tile repeats over the shape', () async {
      final px = await renderSvg(
        svg(
          '<pattern id="p" patternUnits="userSpaceOnUse" width="20" '
          'height="20"><rect width="10" height="10" fill="#ff0000"/></pattern>'
          '<rect width="100" height="100" fill="url(#p)"/>',
        ),
      );
      expect(px.at(5, 5), 0xFFFF0000);
      expect(px.at(15, 5), 0xFFFFFFFF);
      expect(px.at(25, 25), 0xFFFF0000);
      expect(px.at(85, 45), 0xFFFF0000);
      expect(px.at(95, 95), 0xFFFFFFFF);
    });

    test('bounding box tiles, content units and href', () async {
      final px = await renderSvg(
        svg(
          '<pattern id="base" width="0.5" height="0.5" '
          'patternContentUnits="objectBoundingBox">'
          '<rect width="0.25" height="0.25" fill="#0000ff"/></pattern>'
          '<pattern id="p" href="#base"/>'
          '<rect x="20" y="20" width="60" height="60" fill="url(#p)"/>',
        ),
      );
      // Tiles of 30 from 20; the first 15 of each is blue.
      expect(px.at(25, 25), 0xFF0000FF);
      expect(px.at(40, 25), 0xFFFFFFFF);
      expect(px.at(55, 55), 0xFF0000FF);
    });

    test('a viewBox fits the content into the tile', () async {
      final px = await renderSvg(
        svg(
          '<pattern id="p" patternUnits="userSpaceOnUse" width="50" '
          'height="50" viewBox="0 0 2 2"><rect width="1" height="2" '
          'fill="#00ff00"/></pattern>'
          '<rect width="100" height="100" fill="url(#p)"/>',
        ),
      );
      expect(px.at(10, 10), 0xFF00FF00);
      expect(px.at(40, 10), 0xFFFFFFFF);
      expect(px.at(60, 10), 0xFF00FF00);
    });

    test('patternTransform turns about transform-origin', () async {
      final px = await renderSvg(
        svg(
          '<pattern id="p" patternUnits="userSpaceOnUse" width="100" '
          'height="100" patternTransform="scale(0.5)" '
          'transform-origin="center"><rect width="50" height="100" '
          'fill="#ff0000"/></pattern>'
          '<rect width="100" height="100" fill="url(#p)"/>',
        ),
      );
      // Scaled about (50, 50): tiles of 50 from 25, red in their first 25.
      expect(px.at(35, 35), 0xFFFF0000);
      expect(px.at(10, 35), 0xFFFFFFFF);
    });

    test('a pattern used inside its own tile paints nothing there', () async {
      final px = await renderSvg(
        svg(
          '<pattern id="p" patternUnits="userSpaceOnUse" x="5" y="5" '
          'width="50" height="50"><rect width="50" height="50" '
          'fill="url(#p)"/><rect width="10" height="10" fill="#0000ff"/>'
          '</pattern><rect width="100" height="100" fill="url(#p)"/>',
        ),
      );
      expect(px.at(8, 8), 0xFF0000FF);
      expect(px.at(17, 17), 0xFFFFFFFF);
    });
  });
}
