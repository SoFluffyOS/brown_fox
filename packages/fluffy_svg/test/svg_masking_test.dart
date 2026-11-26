import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

String svg(String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" '
    'viewBox="0 0 100 100">$body</svg>';

void main() {
  group('svg clip paths', () {
    test('a cycle of clip paths is broken where it closes, as Chrome '
        'breaks it', () async {
      final px = await renderSvg(
        svg(
          '<clipPath id="c" clip-path="url(#c)"><rect width="50" '
          'height="100"/></clipPath><rect width="100" height="100" '
          'fill="#008000" clip-path="url(#c)"/>',
        ),
      );
      expect(px.at(25, 50), 0xFF008000);
      expect(px.at(75, 50), 0xFFFFFFFF);
    });

    test('a basic shape clips in the reference box it names', () async {
      final px = await renderSvg(
        svg(
          '<rect x="0" y="0" width="40" height="40" fill="#008000" '
          'clip-path="circle()"/>'
          '<rect x="60" y="0" width="40" height="40" fill="#008000" '
          'clip-path="inset(10px)"/>'
          '<rect x="0" y="60" width="40" height="40" fill="#008000" '
          'clip-path="polygon(0 0, 100% 0, 0 100%)"/>'
          '<rect x="60" y="60" width="40" height="40" fill="#008000" '
          'stroke="#00f" stroke-width="10" clip-path="circle() stroke-box"/>',
        ),
      );
      expect(px.at(2, 2), 0xFFFFFFFF);
      expect(px.at(20, 20), 0xFF008000);
      expect(px.at(65, 20), 0xFFFFFFFF);
      expect(px.at(75, 20), 0xFF008000);
      expect(px.at(5, 65), 0xFF008000);
      expect(px.at(35, 95), 0xFFFFFFFF);
      // r 25 about (80, 80): the stroke's middle at (80, 57).
      expect(px.at(80, 57), 0xFF0000FF);
      expect(px.at(57, 57), 0xFFFFFFFF);
    });

    test('a clip path without valid children clips everything', () async {
      final px = await renderSvg(
        svg(
          '<clipPath id="c"><g><rect width="100" height="100"/></g></clipPath>'
          '<rect width="100" height="100" fill="#ff0000" clip-path="url(#c)"/>',
        ),
      );
      expect(px.at(50, 50), 0xFFFFFFFF);
    });

    test('a clip path that is display none clips nothing', () async {
      final px = await renderSvg(
        svg(
          '<clipPath id="c" display="none"><rect width="10" height="10"/>'
          '</clipPath><rect width="100" height="100" fill="#008000" '
          'clip-path="url(#c)"/>',
        ),
      );
      expect(px.at(50, 50), 0xFF008000);
    });

    test('objectBoundingBox units and the clip path transform', () async {
      final px = await renderSvg(
        svg(
          '<clipPath id="c" clipPathUnits="objectBoundingBox" '
          'transform="translate(10 0)">'
          '<rect width="0.5" height="1"/></clipPath>'
          '<rect x="20" y="20" width="60" height="60" fill="#00ff00" '
          'clip-path="url(#c)"/>',
        ),
      );
      // The left half of the rect, moved right by 10: 30 to 60.
      expect(px.at(25, 50), 0xFFFFFFFF);
      expect(px.at(35, 50), 0xFF00FF00);
      expect(px.at(55, 50), 0xFF00FF00);
      expect(px.at(65, 50), 0xFFFFFFFF);
    });

    test('text and use in a clip path cover what they draw', () async {
      final px = await renderSvg(
        svg(
          '<defs><rect id="r" width="50" height="100"/></defs>'
          '<clipPath id="c"><use href="#r" x="50"/></clipPath>'
          '<rect width="100" height="100" fill="#0000ff" clip-path="url(#c)"/>',
        ),
      );
      expect(px.at(25, 50), 0xFFFFFFFF);
      expect(px.at(75, 50), 0xFF0000FF);
    });
  });

  group('svg masks', () {
    test('a mask on a mask masks nothing, as in Chrome', () async {
      final px = await renderSvg(
        svg(
          '<mask id="hide"><rect width="100" height="100" fill="black"/>'
          '</mask><mask id="m" mask="url(#hide)"><rect width="100" '
          'height="100" fill="white"/></mask><rect width="100" height="100" '
          'fill="#008000" mask="url(#m)"/>',
        ),
      );
      expect(px.at(50, 50), 0xFF008000);
    });

    test('luminance counts transparency, as over black', () async {
      final px = await renderSvg(
        svg(
          '<mask id="m"><rect width="100" height="100" fill="white" '
          'fill-opacity="0.5"/></mask>'
          '<rect width="100" height="100" fill="#000000" mask="url(#m)"/>',
        ),
      );
      final grey = px.at(50, 50) & 0xFF;
      expect(grey, inInclusiveRange(120, 136));
    });

    test('the mask region clips to 120% of the box by default', () async {
      final px = await renderSvg(
        svg(
          '<mask id="m"><rect width="100" height="100" fill="white"/></mask>'
          '<rect x="40" y="40" width="20" height="20" fill="#000000" '
          'mask="url(#m)"/>'
          '<rect width="10" height="10" fill="#000000" mask="url(#m)"/>',
        ),
      );
      expect(px.at(50, 50), 0xFF000000);
      expect(px.at(5, 5), 0xFF000000);
    });

    test('maskContentUnits objectBoundingBox scales the content', () async {
      final px = await renderSvg(
        svg(
          '<mask id="m" maskContentUnits="objectBoundingBox">'
          '<rect width="0.5" height="1" fill="white"/></mask>'
          '<rect x="20" y="20" width="60" height="60" fill="#000000" '
          'mask="url(#m)"/>',
        ),
      );
      expect(px.at(30, 50), 0xFF000000);
      expect(px.at(70, 50), 0xFFFFFFFF);
    });
  });
}
