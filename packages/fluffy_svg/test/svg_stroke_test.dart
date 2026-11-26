import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

String svg(String body, {int height = 100}) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="$height" '
    'viewBox="0 0 100 $height">$body</svg>';

const green = 0xFF008000;
const white = 0xFFFFFFFF;

void main() {
  group('svg strokes', () {
    test('a stroke-width percentage is of the viewport diagonal', () async {
      final px = await renderSvg(
        svg(
          '<rect x="20" y="20" width="60" height="60" fill="none" '
          'stroke="#008000" stroke-width="10%"/>',
        ),
      );
      expect(px.at(16, 50), green);
      expect(px.at(24, 50), green);
      expect(px.at(50, 50), white);
    });

    test('dashes of no length are dots with square caps', () async {
      final px = await renderSvg(
        svg(
          '<line x1="10" y1="50" x2="90" y2="50" stroke="#008000" '
          'stroke-width="20" stroke-dasharray="0 40" '
          'stroke-linecap="square"/>',
        ),
      );
      expect(px.at(10, 50), green);
      expect(px.at(50, 45), green);
      expect(px.at(30, 50), white);
    });

    test('dash percentages are of the viewport diagonal', () async {
      final px = await renderSvg(
        svg(
          '<line x1="0" y1="10" x2="100" y2="10" stroke="#008000" '
          'stroke-width="4" stroke-dasharray="10%"/>',
          height: 50,
        ),
        height: 50,
      );
      // Dashes of 7.9: drawn at 5, a gap at 9.
      expect(px.at(5, 10), green);
      expect(px.at(10, 10), white);
    });

    test('em dashes are of the font size of the element', () async {
      final px = await renderSvg(
        svg(
          '<line x1="0" y1="10" x2="100" y2="10" stroke="#008000" '
          'stroke-width="4" font-size="20" stroke-dasharray="1em 1em"/>',
        ),
      );
      // Dashes of 20: drawn at 18, a gap at 22.
      expect(px.at(18, 10), green);
      expect(px.at(22, 10), white);
    });
  });
}
