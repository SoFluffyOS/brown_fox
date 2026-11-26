import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

String svg(String body) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" '
    'viewBox="0 0 100 100">$body</svg>';

void main() {
  group('svg blending', () {
    test('mix-blend-mode multiplies with what is behind', () async {
      final px = await renderSvg(
        svg(
          '<rect width="50" height="100" fill="#008000"/>'
          '<rect width="100" height="100" fill="#ffff00" '
          'style="mix-blend-mode: multiply"/>',
        ),
      );
      expect(px.at(25, 50), 0xFF008000);
      expect(px.at(75, 50), 0xFFFFFF00);
    });

    test('difference blends with the picture, not the page behind', () async {
      final px = await renderSvg(
        svg(
          '<rect width="100" height="100" fill="#0000ff" '
          'style="mix-blend-mode: difference"/>',
        ),
      );
      // Over the white the picture is drawn on, it would be yellow.
      expect(px.at(50, 50), 0xFF0000FF);
    });

    test(
      'a blend mode set by a style sheet blends with the picture too',
      () async {
        final px = await renderSvg(
          svg(
            '<style>.d { mix-blend-mode: difference }</style>'
            '<defs><rect id="r" class="d" width="100" height="100" '
            'fill="#0000ff"/></defs><use href="#r"/>',
          ),
        );
        expect(px.at(50, 50), 0xFF0000FF);
      },
    );

    test('isolation keeps a blend inside its group', () async {
      final px = await renderSvg(
        svg(
          '<rect width="100" height="100" fill="#008000"/>'
          '<g style="isolation: isolate"><rect width="100" height="100" '
          'fill="#ffff00" style="mix-blend-mode: multiply"/></g>',
        ),
      );
      expect(px.at(50, 50), 0xFFFFFF00);
    });
  });
}
