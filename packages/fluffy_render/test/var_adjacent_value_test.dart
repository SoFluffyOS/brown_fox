import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Minified sheets write `var(--c)0` for a gradient stop; the substituted
// colour and the position are two tokens, never one (`#ff00000`).
void main() {
  test(
    'a value that follows a var() reference directly is its own token',
    () async {
      final doc = layoutHtml(
        '<div id="a"></div>',
        css:
            '#a { --c: #ff0000; width: 60px; height: 10px; '
            'background: linear-gradient(to right, var(--c)0, var(--c)30px, '
            'transparent 30px, transparent) }',
        width: 100,
        height: 40,
      );
      final pixels = await renderPixels(doc, width: 100, height: 40);
      expect(pixels.at(10, 5), 0xFFFF0000);
      expect(pixels.at(50, 5), 0xFFFFFFFF);
    },
  );
}
