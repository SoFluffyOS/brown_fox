import 'package:fluffy_svg/testing/testing.dart';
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
}
