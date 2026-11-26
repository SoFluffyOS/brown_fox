import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SvgImage.paint', () {
    test(
      'a picture without a viewBox is scaled to the box, as <img> does',
      () async {
        final px = await renderSvg(
          '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">'
          '<rect width="5" height="5" fill="#ff0000"/></svg>',
          width: 20,
          height: 20,
        );
        expect(px.at(8, 8), 0xFFFF0000);
        expect(px.at(12, 12), 0xFFFFFFFF);
      },
    );

    test('a picture with no size and no viewBox is drawn unscaled', () async {
      final px = await renderSvg(
        '<svg xmlns="http://www.w3.org/2000/svg">'
        '<rect width="50" height="50" fill="#008000"/></svg>',
      );
      expect(px.at(40, 40), 0xFF008000);
      expect(px.at(60, 60), 0xFFFFFFFF);
    });

    test('the root transform turns the box about its middle', () async {
      final px = await renderSvg(
        '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" '
        'viewBox="0 0 100 100" transform="scale(0.5)">'
        '<rect width="100" height="100" fill="#008000"/></svg>',
      );
      expect(px.at(10, 10), 0xFFFFFFFF);
      expect(px.at(30, 30), 0xFF008000);
      expect(px.at(90, 90), 0xFFFFFFFF);
    });

    test('the root background-color fills the box', () async {
      final px = await renderSvg(
        '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" '
        'style="background-color: #0000ff"><rect x="50" width="50" '
        'height="100" fill="#008000"/></svg>',
      );
      expect(px.at(10, 10), 0xFF0000FF);
      expect(px.at(60, 10), 0xFF008000);
    });
  });

  group('documents parsed one after another', () {
    test('keep their own elements and styles under the same names', () async {
      String document(String color, String className) =>
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
          '<style>.$className { fill: $color }</style>'
          '<defs><rect id="shape" class="$className" width="10" '
          'height="10"/></defs><use href="#shape"/></svg>';
      final red = await renderSvg(
        document('#ff0000', 'a'),
        width: 10,
        height: 10,
      );
      final blue = await renderSvg(
        document('#0000ff', 'a'),
        width: 10,
        height: 10,
      );
      final green = await renderSvg(
        document('#00ff00', 'b'),
        width: 10,
        height: 10,
      );
      expect(red.at(5, 5), 0xFFFF0000);
      expect(blue.at(5, 5), 0xFF0000FF);
      expect(green.at(5, 5), 0xFF00FF00);
    });
  });
}
