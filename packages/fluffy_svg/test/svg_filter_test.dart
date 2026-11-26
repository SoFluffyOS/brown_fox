import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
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

    test('a filter URL that names no element of the document leaves what '
        'it filters unfiltered, alone or in a list', () async {
      final px = await renderSvg(
        svg(
          '<rect x="0" y="0" width="40" height="40" fill="#ff0000" '
          'style="filter: url(https://example.com/%23b)"/>'
          '<rect x="50" y="0" width="40" height="40" fill="#00ff00" '
          'style="filter: url(other.svg#b) grayscale(1)"/>'
          '<rect x="0" y="50" width="40" height="40" fill="#0000ff" '
          'filter="url(other.svg#b)"/>'
          '<rect x="50" y="50" width="40" height="40" fill="#0000ff" '
          'style="filter: url(url(#b))"/>',
        ),
      );
      expect(px.at(20, 20), 0xFFFF0000);
      final grey = px.at(70, 20);
      expect((grey >> 16) & 0xFF, (grey >> 8) & 0xFF);
      expect(px.at(20, 70), 0xFF0000FF);
      expect(px.at(70, 70), 0xFF0000FF);
    });

    test('a filter is worked out on the pixels it is shown on, so a region '
        'that starts between pixels does not blur what it filters', () async {
      // The region, 10% around a box 21 wide, starts at 7.9.
      final plain = await renderSvg(
        svg('<rect x="10" y="10" width="21" height="21" fill="#0000ff"/>'),
      );
      final filtered = await renderSvg(
        svg(
          '<filter id="f"><feColorMatrix type="saturate" values="1"/>'
          '</filter>'
          '<rect x="10" y="10" width="21" height="21" fill="#0000ff" '
          'filter="url(#f)"/>',
        ),
      );
      for (final (x, y) in [(9, 20), (10, 20), (30, 20), (31, 20), (20, 9)]) {
        expect(filtered.at(x, y), plain.at(x, y), reason: '($x, $y)');
      }
    });

    test('a blur drawn as a layer is made once for every picture that '
        'blurs as much', () async {
      const source =
          '<filter id="s"><feGaussianBlur stdDeviation="0.71"/></filter>'
          '<text x="5" y="20" filter="url(#s)" fill="#010101">a</text>'
          '<text x="5" y="40" filter="url(#s)" fill="#010101">b</text>';
      await renderSvg(svg(source));
      final before = SvgRenderer.layerBlursMade;
      await renderSvg(svg(source));
      await renderSvg(svg(source));
      expect(SvgRenderer.layerBlursMade - before, 0);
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

    test('feTile repeats what its input covers: an offset of a flood keeps '
        "the flood's subregion", () async {
      final px = await renderSvg(
        svg(
          '<filter id="f" filterUnits="userSpaceOnUse" x="0" y="0" '
          'width="100" height="100"><feFlood flood-color="#008000" x="10" '
          'y="10" width="10" height="10"/><feOffset dx="5" dy="5"/>'
          '<feTile/></filter><rect width="100" height="100" '
          'filter="url(#f)"/>',
        ),
      );
      expect(px.at(17, 17), 0xFF008000);
      expect(px.at(12, 12), 0xFFFFFFFF);
      expect(px.at(37, 57), 0xFF008000);
      expect(px.at(32, 52), 0xFFFFFFFF);
    });

    test('a stdDeviation Chrome does not take is 0: it leaves its direction '
        'unblurred', () async {
      final px = await renderSvg(
        svg(
          '<filter id="a"><feGaussianBlur stdDeviation="5 10 15"/></filter>'
          '<filter id="b"><feGaussianBlur stdDeviation="-5 5"/></filter>'
          '<rect x="10" y="30" width="30" height="40" filter="url(#a)"/>'
          '<rect x="60" y="30" width="30" height="40" filter="url(#b)"/>',
        ),
      );
      expect(px.at(9, 50), 0xFFFFFFFF);
      expect(px.at(11, 50), 0xFF000000);
      expect(px.at(59, 50), 0xFFFFFFFF);
      expect(px.at(75, 29) & 0xFF, inInclusiveRange(40, 240));
    });

    test('each filter of a list keeps to its own region, the ones inside '
        'others too', () async {
      final px = await renderSvg(
        svg(
          '<filter id="small" filterUnits="userSpaceOnUse" x="20" y="20" '
          'width="60" height="60"><feOffset/></filter>'
          '<filter id="large" filterUnits="userSpaceOnUse" x="0" y="0" '
          'width="100" height="100"><feOffset/></filter>'
          '<rect width="100" height="100" fill="#ff0000" '
          'filter="url(#small) url(#large)"/>',
        ),
      );
      expect(px.at(10, 10), 0xFFFFFFFF);
      expect(px.at(50, 50), 0xFFFF0000);
    });

    test('a list of filters applies each to what those before it drew, '
        'leaving out a URL that names none', () async {
      final px = await renderSvg(
        svg(
          '<filter id="o" filterUnits="userSpaceOnUse" x="0" y="0" '
          'width="100" height="100"><feOffset dx="50"/></filter>'
          '<rect width="40" height="40" fill="#ff0000" '
          'filter="url(#o) grayscale(1)"/>'
          '<rect y="60" width="40" height="40" fill="#ff0000" '
          'filter="url(#nope) grayscale(1)"/>',
        ),
      );
      expect(px.at(20, 20), 0xFFFFFFFF);
      final moved = px.at(70, 20);
      expect(moved & 0xFFFFFF, isNot(0xFFFFFF));
      expect((moved >> 16) & 0xFF, moved & 0xFF);
      final grey = px.at(20, 80);
      expect((grey >> 16) & 0xFF, grey & 0xFF);
    });

    test(
      'an invalid function in a list leaves the element unfiltered',
      () async {
        final px = await renderSvg(
          svg(
            '<filter id="o" filterUnits="userSpaceOnUse" x="0" y="0" '
            'width="100" height="100"><feOffset dx="50"/></filter>'
            '<rect width="40" height="40" fill="#ff0000" '
            'filter="url(#o) blur(5%)"/>',
          ),
        );
        expect(px.at(20, 20), 0xFFFF0000);
      },
    );

    test(
      "a filter's href brings it no primitives: it hides the element",
      () async {
        final px = await renderSvg(
          svg(
            '<filter id="a"><feFlood flood-color="#00ff00"/></filter>'
            '<filter id="b" href="#a"/>'
            '<rect width="100" height="100" fill="#ff0000" filter="url(#b)"/>',
          ),
        );
        expect(px.at(50, 50), 0xFFFFFFFF);
      },
    );

    test(
      'arithmetic composites premultiplied colors, each channel clamped',
      () async {
        final px = await renderSvg(
          svg(
            '<filter id="f" color-interpolation-filters="sRGB" '
            'filterUnits="userSpaceOnUse" x="0" y="0" width="100" '
            'height="100"><feFlood flood-color="#000080"/><feComposite '
            'operator="arithmetic" in2="SourceGraphic" k2="1.5" k3="3"/>'
            '</filter><rect width="100" height="100" fill="#404040" '
            'filter="url(#f)"/>',
          ),
        );
        expect(px.near(50, 50, 0xFFC0C0FF, tolerance: 3), isTrue);
      },
    );

    test('a kernel whose sum is zero only in exact arithmetic divides by '
        'its sum in single precision, as Chrome sums it', () async {
      String kernel(String divisor) => svg(
        '<filter id="f"><feConvolveMatrix $divisor kernelMatrix="0.1 0.1 '
        '0.1 0.1 0.1 0.1 0.1 0.1 -0.8"/></filter><rect x="20" y="20" '
        'width="60" height="60" fill="#808080" filter="url(#f)"/>',
      );
      final summed = await renderSvg(kernel(''));
      final one = await renderSvg(kernel('divisor="1"'));
      expect(summed.at(20, 50), isNot(one.at(20, 50)));
    });
  });

  group('css filter functions', () {
    test('what a filter function filters is drawn on the pixels it is shown '
        'on, not resampled between them', () async {
      final plain = await renderSvg(
        svg(
          '<rect x="10.3" y="10.6" width="20.5" height="20.5" fill="#0000ff"/>',
        ),
      );
      final filtered = await renderSvg(
        svg(
          '<rect x="10.3" y="10.6" width="20.5" height="20.5" fill="#0000ff" '
          'style="filter: grayscale(0)"/>',
        ),
      );
      // Resampled, the edges blurred and the inside lost a little blue.
      for (final (x, y) in [(10, 20), (11, 20), (20, 11), (20, 30)]) {
        expect(filtered.at(x, y), plain.at(x, y), reason: '($x, $y)');
      }
    });

    test('blur() takes no length without a unit; the drop-shadow() of the '
        'attribute does, and its em lengths are of the font', () async {
      final px = await renderSvg(
        svg(
          '<rect x="10" y="10" width="30" height="30" fill="#000" '
          'filter="blur(4)"/>'
          '<rect x="60" y="10" width="30" height="30" fill="#000" '
          'filter="drop-shadow(0 20 0 #00f)"/>'
          '<rect x="10" y="50" width="30" height="20" fill="#000" '
          'font-size="40" filter="drop-shadow(#00f 0 0.5em 0)"/>',
        ),
      );
      expect(px.at(9, 25), 0xFFFFFFFF);
      expect(px.at(75, 45), 0xFF0000FF);
      expect(px.at(25, 85), 0xFF0000FF);
    });

    test('grayscale and blur apply in order', () async {
      final px = await renderSvg(
        svg(
          '<rect x="10" y="10" width="30" height="80" fill="#ff0000" '
          'filter="grayscale(1)"/>'
          '<rect x="60" y="30" width="30" height="40" fill="#000000" '
          'filter="blur(3px)"/>',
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

    test('an element its own filter images is filtered once more when the '
        'filter writes none of its region, then drawn unfiltered, as Chrome '
        'draws the cycle', () async {
      String moved(String region) => svg(
        '<filter id="f" $region><feImage href="#r"/></filter>'
        '<rect id="r" x="20" y="20" width="60" height="60" fill="#f00" '
        'filter="url(#f)"/>',
      );
      // The filter region's corner, (14, 14), moves the copy each time.
      final twice = await renderSvg(moved(''));
      expect(twice.at(45, 60), 0xFFFFFFFF);
      expect(twice.at(52, 60), 0xFFFF0000);
      final once = await renderSvg(
        moved('x="-0.1" y="-0.1" width="1.2" height="1.2"'),
      );
      expect(once.at(30, 60), 0xFFFFFFFF);
      expect(once.at(40, 60), 0xFFFF0000);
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
