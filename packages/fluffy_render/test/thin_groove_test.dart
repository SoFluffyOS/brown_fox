import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Chrome draws a groove or ridge border thinner than 2px as a solid line
// of its color, as it draws a double one thinner than 3px. It was split
// into two half-pixel bands that blended into other grays.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> render(String border) => renderPixels(
    layoutHtml(
      '<!DOCTYPE html><div style="border:$border"></div>',
      css:
          'body { margin: 0; background: white } '
          'div { width: 100px; height: 0 }',
      width: 100,
      height: 10,
    ),
    width: 100,
    height: 10,
  );

  test('a 1px groove or ridge is a solid line', () async {
    for (final border in ['1px groove gray', '1px ridge gray']) {
      final pixels = await render(border);
      expect(pixels.at(50, 0), 0xFF808080);
      expect(pixels.at(50, 1), 0xFF808080);
    }
  });
}
