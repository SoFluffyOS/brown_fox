import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

String svg(String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" '
    'xmlns:xlink="http://www.w3.org/1999/xlink" width="100" height="100" '
    'viewBox="0 0 100 100">$body</svg>';

const white = 0xFFFFFFFF;
const black = 0xFF000000;

void main() {
  group('svg gradient definitions', () {
    test('stops are not taken from an element that is no gradient', () async {
      final px = await renderSvg(
        svg(
          '<rect id="r"><stop offset="0" stop-color="red"/>'
          '<stop offset="1" stop-color="blue"/></rect>'
          '<radialGradient id="g" xlink:href="#r"/>'
          '<rect width="100" height="100" fill="url(#g)"/>',
        ),
      );
      expect(px.at(50, 50), white);
      expect(px.at(5, 5), white);
    });

    test(
      'geometry is inherited only from a gradient of the same kind',
      () async {
        final px = await renderSvg(
          svg(
            '<linearGradient id="l" cx="1" x2="0"/>'
            '<radialGradient id="g" xlink:href="#l">'
            '<stop offset="0" stop-color="white"/>'
            '<stop offset="1" stop-color="black"/></radialGradient>'
            '<rect width="100" height="100" fill="url(#g)"/>',
          ),
        );
        expect(px.near(50, 50, white, tolerance: 12), isTrue);
        expect(px.at(99, 50) & 0xFF, lessThan(0x20));
      },
    );

    test('spreadMethod is inherited from a gradient of another kind', () async {
      final px = await renderSvg(
        svg(
          '<radialGradient id="r" spreadMethod="reflect"/>'
          '<linearGradient id="g" xlink:href="#r" x2="0.5">'
          '<stop offset="0" stop-color="white"/>'
          '<stop offset="1" stop-color="black"/></linearGradient>'
          '<rect width="100" height="100" fill="url(#g)"/>',
        ),
      );
      // Reflected past the middle: white again at the right edge.
      expect(px.at(99, 50) & 0xFF, greaterThan(0xE0));
    });

    test('a chain of hrefs that loops still draws its stops', () async {
      final px = await renderSvg(
        svg(
          '<linearGradient id="a" xlink:href="#b"/>'
          '<linearGradient id="b" xlink:href="#a">'
          '<stop offset="0" stop-color="#0000ff"/>'
          '<stop offset="1" stop-color="#0000ff"/></linearGradient>'
          '<rect width="100" height="100" fill="url(#a)"/>',
        ),
      );
      expect(px.at(50, 50), 0xFF0000FF);
    });

    test('an offset with a unit is 0', () async {
      final px = await renderSvg(
        svg(
          '<linearGradient id="g">'
          '<stop offset="5mm" stop-color="#ffff00"/>'
          '<stop offset="1" stop-color="#008000"/></linearGradient>'
          '<rect width="100" height="100" fill="url(#g)"/>',
        ),
      );
      expect(px.near(98, 50, 0xFF008000, tolerance: 12), isTrue);
    });

    test('offsets above 1 and percentages clamp', () async {
      final px = await renderSvg(
        svg(
          '<linearGradient id="g">'
          '<stop offset="-20%" stop-color="#ff0000"/>'
          '<stop offset="50%" stop-color="#ff0000"/>'
          '<stop offset="7" stop-color="#0000ff"/></linearGradient>'
          '<rect width="100" height="100" fill="url(#g)"/>',
        ),
      );
      expect(px.at(20, 50), 0xFFFF0000);
      expect(px.near(98, 50, 0xFF0000FF, tolerance: 12), isTrue);
    });

    test('a focal radius as large as the end circle splits at it', () async {
      final px = await renderSvg(
        svg(
          '<radialGradient id="g" fr="0.5">'
          '<stop offset="0" stop-color="black"/>'
          '<stop offset="1" stop-color="white"/></radialGradient>'
          '<rect width="100" height="100" fill="url(#g)"/>',
        ),
      );
      expect(px.at(50, 50), black);
      expect(px.at(50, 10), black);
      expect(px.at(2, 2), white);
    });

    test('a focal radius widens the first stop', () async {
      final px = await renderSvg(
        svg(
          '<radialGradient id="g" fr="0.2">'
          '<stop offset="0" stop-color="black"/>'
          '<stop offset="1" stop-color="white"/></radialGradient>'
          '<rect width="100" height="100" fill="url(#g)"/>',
        ),
      );
      expect(px.at(50, 50), black);
      expect(px.at(50, 35), black);
    });

    test('a negative or zero radius paints the last stop', () async {
      final px = await renderSvg(
        svg(
          '<radialGradient id="g" r="-1">'
          '<stop offset="0" stop-color="black"/>'
          '<stop offset="1" stop-color="#008000"/></radialGradient>'
          '<rect width="100" height="100" fill="url(#g)"/>',
        ),
      );
      expect(px.at(50, 50), 0xFF008000);
    });

    test(
      'a gradientTransform that cannot be inverted paints nothing',
      () async {
        final px = await renderSvg(
          svg(
            '<linearGradient id="g" gradientTransform="matrix(0 0 0 0 0 0)">'
            '<stop offset="0" stop-color="white"/>'
            '<stop offset="1" stop-color="green"/></linearGradient>'
            '<rect width="100" height="100" fill="url(#g)"/>',
          ),
        );
        expect(px.at(50, 50), white);
        expect(px.at(95, 50), white);
      },
    );

    test('gradientTransform turns about transform-origin', () async {
      final px = await renderSvg(
        svg(
          '<linearGradient id="g" gradientUnits="userSpaceOnUse" x2="100" '
          'gradientTransform="scale(-1 1)" transform-origin="center">'
          '<stop offset="0" stop-color="#ff0000"/>'
          '<stop offset="1" stop-color="#0000ff"/></linearGradient>'
          '<rect width="100" height="100" fill="url(#g)"/>',
        ),
      );
      // Mirrored about x=50: red on the right, blue on the left.
      expect(px.at(97, 50) >> 16 & 0xFF, greaterThan(0xE0));
      expect(px.at(3, 50) & 0xFF, greaterThan(0xE0));
    });
  });

  group('svg paint servers in paints', () {
    test('fill-opacity applies to a gradient', () async {
      final px = await renderSvg(
        svg(
          '<linearGradient id="g"><stop offset="0" stop-color="black"/>'
          '<stop offset="1" stop-color="black"/></linearGradient>'
          '<rect width="100" height="100" fill="url(#g)" fill-opacity="0.5"/>',
        ),
      );
      expect(px.near(50, 50, 0xFF808080, tolerance: 4), isTrue);
    });

    test('stroke-opacity applies to a gradient', () async {
      final px = await renderSvg(
        svg(
          '<linearGradient id="g"><stop offset="0" stop-color="black"/>'
          '<stop offset="1" stop-color="black"/></linearGradient>'
          '<rect x="20" y="20" width="60" height="60" fill="none" '
          'stroke="url(#g)" stroke-width="10" stroke-opacity="0.5"/>',
        ),
      );
      expect(px.near(20, 50, 0xFF808080, tolerance: 4), isTrue);
    });

    test('a missing reference falls back to currentColor', () async {
      final px = await renderSvg(
        svg(
          '<rect width="100" height="100" color="#008000" '
          'fill="url(#none) currentColor"/>',
        ),
      );
      expect(px.at(50, 50), 0xFF008000);
    });

    test(
      'a reference to an element that is no paint server falls back',
      () async {
        final px = await renderSvg(
          svg(
            '<rect id="r" width="1" height="1"/>'
            '<rect width="100" height="100" fill="url(#r) #0000ff"/>',
          ),
        );
        expect(px.at(50, 50), 0xFF0000FF);
      },
    );

    test('a gradient without stops paints nothing, fallback or not', () async {
      final px = await renderSvg(
        svg(
          '<linearGradient id="g"/>'
          '<rect width="100" height="100" fill="url(#g) #008000"/>',
        ),
      );
      expect(px.at(50, 50), white);
    });

    test('a gradient under display none paints nothing', () async {
      final px = await renderSvg(
        svg(
          '<defs display="none"><linearGradient id="g">'
          '<stop offset="0" stop-color="#008000"/>'
          '<stop offset="1" stop-color="#008000"/></linearGradient></defs>'
          '<rect width="100" height="100" fill="url(#g)"/>',
        ),
      );
      expect(px.at(50, 50), white);
    });

    test('a pattern on a shape without area uses the fallback', () async {
      final px = await renderSvg(
        svg(
          '<pattern id="p"><rect width="50" height="50" fill="red"/></pattern>'
          '<line x1="50" y1="0" x2="50" y2="100" stroke-width="10" '
          'stroke="url(#p) #008000"/>',
        ),
      );
      expect(px.at(50, 50), 0xFF008000);
    });

    test('a gradient under failing conditions paints nothing', () async {
      final px = await renderSvg(
        svg(
          '<defs systemLanguage="x-none"><linearGradient id="g">'
          '<stop offset="0" stop-color="#008000"/>'
          '<stop offset="1" stop-color="#008000"/></linearGradient></defs>'
          '<rect width="100" height="100" fill="url(#g)"/>',
        ),
      );
      expect(px.at(50, 50), white);
    });

    test('the conditions of a gradient itself do not apply', () async {
      final px = await renderSvg(
        svg(
          '<linearGradient id="g" systemLanguage="x-none">'
          '<stop offset="0" stop-color="#008000"/>'
          '<stop offset="1" stop-color="#008000"/></linearGradient>'
          '<rect width="100" height="100" fill="url(#g)"/>',
        ),
      );
      expect(px.at(50, 50), 0xFF008000);
    });
  });
}
