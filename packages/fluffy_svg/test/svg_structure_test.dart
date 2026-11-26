import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

String svg(String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" '
    'viewBox="0 0 100 100">$body</svg>';

void main() {
  group('svg switch and conditions', () {
    test('switch draws only its first child whose conditions pass', () async {
      final px = await renderSvg(
        svg(
          '<switch><rect width="100" height="100" fill="#ff0000" '
          'requiredExtensions="http://example.org/x"/>'
          '<rect width="100" height="100" fill="#00ff00" systemLanguage="fr, en-GB"/>'
          '<rect width="100" height="100" fill="#0000ff"/></switch>',
        ),
      );
      expect(px.at(50, 50), 0xFF00FF00);
    });

    test('a standalone picture, which cannot lay out HTML, passes over a '
        'foreignObject in a switch and draws the fallback after it, as '
        'draw.io exports its labels', () async {
      final px = await renderSvg(
        svg(
          '<switch><foreignObject width="100" height="100" '
          'requiredFeatures="http://www.w3.org/TR/SVG11/feature#Extensibility">'
          '<div xmlns="http://www.w3.org/1999/xhtml">label</div>'
          '</foreignObject>'
          '<rect width="100" height="100" fill="#00ff00"/></switch>',
        ),
      );
      expect(px.at(50, 50), 0xFF00FF00);
    });

    test(
      'a first child that is not displayed leaves the switch empty',
      () async {
        final px = await renderSvg(
          svg(
            '<switch><rect width="100" height="100" display="none"/>'
            '<rect width="100" height="100" fill="#ff0000"/></switch>',
          ),
        );
        expect(px.at(50, 50), 0xFFFFFFFF);
      },
    );

    test('systemLanguage hides an element outside a switch too', () async {
      final px = await renderSvg(
        svg(
          '<rect width="100" height="100" fill="#ff0000" systemLanguage="ru-RU"/>',
        ),
      );
      expect(px.at(50, 50), 0xFFFFFFFF);
    });
  });

  group('svg lengths and the root', () {
    test('em lengths read the element font size', () async {
      final px = await renderSvg(
        svg('<rect width="2em" height="2em" font-size="20" fill="#ff0000"/>'),
      );
      expect(px.at(35, 35), 0xFFFF0000);
      expect(px.at(45, 45), 0xFFFFFFFF);
    });

    test('the root opacity applies to the whole picture', () async {
      final px = await renderSvg(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" '
        'opacity="0.5"><rect width="100" height="100"/></svg>',
      );
      expect(px.at(50, 50) & 0xFF, inInclusiveRange(120, 136));
    });
  });

  test('a flat path fills nothing under its stroke', () async {
    final px = await renderSvg(
      svg(
        '<path d="M10 50 L90 50" stroke="#000000" stroke-width="10" '
        'stroke-opacity="0"/>',
      ),
    );
    expect(px.at(50, 50), 0xFFFFFFFF);
  });

  test('an inner svg and a symbol clip to their viewport', () async {
    final px = await renderSvg(
      svg(
        '<svg x="10" y="10" width="20" height="20">'
        '<rect width="50" height="50" fill="#ff0000"/></svg>'
        '<symbol id="s"><rect width="50" height="50" fill="#0000ff"/></symbol>'
        '<use href="#s" x="50" y="50" width="20" height="20"/>',
      ),
    );
    expect(px.at(20, 20), 0xFFFF0000);
    expect(px.at(35, 35), 0xFFFFFFFF);
    expect(px.at(60, 60), 0xFF0000FF);
    expect(px.at(75, 75), 0xFFFFFFFF);
  });

  test('the translate, rotate and scale properties move a shape', () async {
    final px = await renderSvg(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
      '<style>.r { rotate: 90deg; transform-origin: center }'
      '.t { translate: 70px 0 } .s { scale: 2; translate: 0 50px }</style>'
      '<rect class="r" x="0" y="40" width="40" height="20" fill="#f00"/>'
      '<rect class="t" width="10" height="10" fill="#0f0"/>'
      '<rect class="s" width="10" height="10" fill="#00f"/></svg>',
    );
    // Turned a quarter about the middle: the bar stands upright above it.
    expect(px.at(50, 5), 0xFFFF0000);
    expect(px.at(5, 30), 0xFFFFFFFF);
    expect(px.at(55, 5), 0xFFFF0000);
    expect(px.at(5, 5), 0xFFFFFFFF);
    expect(px.at(75, 5), 0xFF00FF00);
    // translate comes before scale: 50 down, then twice the size.
    expect(px.at(15, 65), 0xFF0000FF);
    expect(px.at(15, 45), 0xFFFFFFFF);
  });

  test('a percentage in the transform property is of the viewport, the '
      'view-box an SVG element refers to', () async {
    final px = await renderSvg(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
      '<rect width="10" height="10" fill="#f00" '
      'style="transform: translate(50%, 50%)"/></svg>',
    );
    expect(px.at(55, 55), 0xFFFF0000);
    expect(px.at(5, 5), 0xFFFFFFFF);
  });

  test('transform-box: fill-box turns a shape about its own middle', () async {
    final px = await renderSvg(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
      '<rect x="60" y="10" width="20" height="10" fill="#f00" '
      'style="rotate: 90deg; transform-origin: center; '
      'transform-box: fill-box"/></svg>',
    );
    // Upright about (70, 15): 65..75 across, 5..25 down.
    expect(px.at(70, 22), 0xFFFF0000);
    expect(px.at(62, 15), 0xFFFFFFFF);
    expect(px.at(78, 15), 0xFFFFFFFF);
  });

  group('svg use and transforms', () {
    test('a use that contains itself draws nothing', () async {
      final px = await renderSvg(
        svg(
          '<g id="g"><use href="#g" x="20" y="20"/>'
          '<rect width="50" height="50" fill="#008000"/></g>',
        ),
      );
      // The group itself is drawn; the copy of it is not.
      expect(px.at(25, 25), 0xFF008000);
      expect(px.at(60, 60), 0xFFFFFFFF);
    });

    test('a use that leads back through another use draws nothing', () async {
      final px = await renderSvg(
        svg(
          '<defs><g id="a"><use href="#b"/></g><g id="b"><use href="#a"/>'
          '<rect width="100" height="100" fill="#ff0000"/></g></defs>'
          '<use href="#a"/>',
        ),
      );
      expect(px.at(50, 50), 0xFFFFFFFF);
    });

    test('a symbol transform applies to its copy', () async {
      final px = await renderSvg(
        svg(
          '<symbol id="s" transform="translate(50 0)"><rect width="50" '
          'height="100" fill="#008000"/></symbol><use href="#s"/>',
        ),
      );
      expect(px.at(25, 50), 0xFFFFFFFF);
      expect(px.at(75, 50), 0xFF008000);
    });

    test(
      'a transform attribute may space a name from its parenthesis',
      () async {
        final px = await renderSvg(
          svg(
            '<g transform="  translate  ( 50 , 0 )  "><rect width="50" '
            'height="100" fill="#008000"/></g>',
          ),
        );
        expect(px.at(25, 50), 0xFFFFFFFF);
        expect(px.at(75, 50), 0xFF008000);
      },
    );

    test(
      'percentages in an inner svg without viewBox are of its size',
      () async {
        final px = await renderSvg(
          svg(
            '<svg x="50" y="50" width="50" height="50">'
            '<rect width="50%" height="100%" fill="#008000"/></svg>',
          ),
        );
        expect(px.at(60, 60), 0xFF008000);
        expect(px.at(85, 60), 0xFFFFFFFF);
      },
    );
  });
}
