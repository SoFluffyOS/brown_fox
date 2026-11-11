import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inset, outset, groove or ridge border whose color is left as
// currentcolor is shaded from rgb(238, 238, 238), whatever the text color,
// as Chrome paints it: a default <hr>, gray and inset, shows 154 above and
// 238 below. A color given to the border is shaded as before.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> render(String body) => renderPixels(
    layoutHtml(
      '<!DOCTYPE html>$body',
      css:
          'body { margin: 0; background: white } '
          'div, hr { width: 100px; height: 0; margin: 0 0 8px 0 }',
      width: 100,
      height: 40,
    ),
    width: 100,
    height: 40,
  );

  test('a default hr is shaded from light gray', () async {
    final pixels = await render('<hr>');
    expect(pixels.at(50, 0), 0xFF9A9A9A);
    expect(pixels.at(50, 1), 0xFFEEEEEE);
  });

  test('a currentcolor inset border ignores the text color', () async {
    final pixels = await render(
      '<div style="color:red;border:1px inset"></div>'
      '<div style="color:red;border:1px inset red"></div>',
    );
    expect(pixels.at(50, 0), 0xFF9A9A9A);
    expect(pixels.at(50, 1), 0xFFEEEEEE);
    expect(pixels.at(50, 10), 0xFFAB0000);
    expect(pixels.at(50, 11), 0xFFFF0000);
  });
}
