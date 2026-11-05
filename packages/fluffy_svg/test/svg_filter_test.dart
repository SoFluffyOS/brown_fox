import 'package:fluffy_svg/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

String svg(String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" '
    'viewBox="0 0 100 100">$body</svg>';

void main() {
  group('svg filters', () {
    test('feGaussianBlur spreads the ink past the shape', () async {
      final px = await renderSvg(
        svg(
          '<filter id="f"><feGaussianBlur stdDeviation="4"/></filter>'
          '<rect x="30" y="30" width="40" height="40" filter="url(#f)"/>',
        ),
      );
      // Outside the rect, within the region, grey; deep inside, black.
      final outside = px.at(27, 50) & 0xFF;
      expect(outside, inInclusiveRange(40, 230));
      expect(px.near(50, 50, 0xFF000000), isTrue);
      expect(px.at(5, 5), 0xFFFFFFFF);
    });

    test('feOffset moves and feFlood fills the region', () async {
      final px = await renderSvg(
        svg(
          '<filter id="o" x="0" y="0" width="1" height="1">'
          '<feOffset dx="20" dy="0"/></filter>'
          '<filter id="f" filterUnits="userSpaceOnUse" x="0" y="80" '
          'width="100" height="20"><feFlood flood-color="#00ff00"/></filter>'
          '<rect x="0" y="0" width="40" height="40" fill="#ff0000" '
          'filter="url(#o)"/>'
          '<rect x="0" y="0" width="1" height="1" filter="url(#f)"/>',
        ),
      );
      expect(px.at(10, 20), 0xFFFFFFFF);
      expect(px.at(30, 20), 0xFFFF0000);
      expect(px.at(50, 90), 0xFF00FF00);
    });

    test('feColorMatrix recolors in sRGB when asked', () async {
      final px = await renderSvg(
        svg(
          '<filter id="m" color-interpolation-filters="sRGB">'
          '<feColorMatrix values="0 0 1 0 0  0 1 0 0 0  1 0 0 0 0  0 0 0 1 0"/>'
          '</filter>'
          '<rect x="10" y="10" width="80" height="80" fill="#ff0000" '
          'filter="url(#m)"/>',
        ),
      );
      expect(px.at(50, 50), 0xFF0000FF);
    });

    test('a missing filter draws the element, an empty one hides it', () async {
      final px = await renderSvg(
        svg(
          '<filter id="empty"/>'
          '<rect width="50" height="100" fill="#ff0000" filter="url(#nope)"/>'
          '<rect x="50" width="50" height="100" fill="#ff0000" '
          'filter="url(#empty)"/>',
        ),
      );
      expect(px.at(25, 50), 0xFFFF0000);
      expect(px.at(75, 50), 0xFFFFFFFF);
    });
  });

  group('css filter functions', () {
    test('grayscale and blur apply in order', () async {
      final px = await renderSvg(
        svg(
          '<rect x="10" y="10" width="30" height="80" fill="#ff0000" '
          'filter="grayscale(1)"/>'
          '<rect x="60" y="30" width="30" height="40" fill="#000000" '
          'filter="blur(3)"/>',
        ),
      );
      final grey = px.at(25, 50);
      expect((grey >> 16) & 0xFF, (grey >> 8) & 0xFF);
      expect(px.at(75, 27) & 0xFF, inInclusiveRange(40, 240));
    });

    test('an invalid function leaves the element unfiltered', () async {
      final px = await renderSvg(
        svg(
          '<rect width="100" height="100" fill="#ff0000" filter="blur(5%)"/>',
        ),
      );
      expect(px.at(50, 50), 0xFFFF0000);
    });
  });

  group('feImage', () {
    const redSvg =
        'data:image/svg+xml;base64,'
        'PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAg'
        'MCAyIDIiPjxyZWN0IHdpZHRoPSIyIiBoZWlnaHQ9IjIiIGZpbGw9InJlZCIvPjwvc3Zn'
        'Pg==';

    test('draws a picture into its subregion', () async {
      final px = await renderSvg(
        svg(
          '<filter id="f" filterUnits="userSpaceOnUse" x="0" y="0" '
          'width="100" height="100"><feImage x="50" y="0" width="50" '
          'height="50" preserveAspectRatio="none" href="$redSvg"/></filter>'
          '<rect width="100" height="100" fill="#00f" filter="url(#f)"/>',
        ),
      );
      expect(px.at(75, 25), 0xFFFF0000);
      expect(px.at(25, 25), 0xFFFFFFFF);
      expect(px.at(75, 75), 0xFFFFFFFF);
    });

    test('keeps the colors of what it draws in a linear RGB filter', () async {
      final px = await renderSvg(
        svg(
          '<defs><rect id="g" width="100" height="100" fill="#808080"/>'
          '<filter id="f" x="0" y="0" width="1" height="1">'
          '<feImage href="#g"/></filter></defs>'
          '<rect width="100" height="100" filter="url(#f)"/>',
        ),
      );
      expect(px.near(50, 50, 0xFF808080, tolerance: 2), isTrue);
    });

    test('reads xlink:href', () async {
      final px = await renderSvg(
        '<svg xmlns="http://www.w3.org/2000/svg" '
        'xmlns:xlink="http://www.w3.org/1999/xlink" width="100" '
        'height="100"><defs><rect id="g" width="100" height="100" '
        'fill="#00ff00"/><filter id="f" x="0" y="0" width="1" height="1">'
        '<feImage xlink:href="#g"/></filter></defs>'
        '<rect width="100" height="100" filter="url(#f)"/></svg>',
      );
      expect(px.at(50, 50), 0xFF00FF00);
    });

    test('draws an element moved to the corner of its subregion', () async {
      final px = await renderSvg(
        svg(
          '<defs><rect id="g" width="40" height="40" fill="#00ff00"/>'
          '<filter id="f"><feImage href="#g" x="30" y="30"/></filter></defs>'
          '<rect x="20" y="20" width="60" height="60" filter="url(#f)"/>',
        ),
      );
      expect(px.at(50, 50), 0xFF00FF00);
      expect(px.at(25, 25), 0xFFFFFFFF);
      expect(px.at(75, 75), 0xFFFFFFFF);
    });

    test('an element that draws its own filter draws unfiltered', () async {
      final px = await renderSvg(
        svg(
          '<filter id="f" x="0" y="0" width="1" height="1">'
          '<feImage href="#r"/></filter>'
          '<rect id="r" x="20" y="20" width="60" height="60" fill="#f00" '
          'filter="url(#f)"/>',
        ),
      );
      expect(px.at(50, 50), 0xFFFF0000);
    });
  });
}
