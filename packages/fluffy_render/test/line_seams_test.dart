import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ahem glyphs fill their em box from 0.8em above the baseline to 0.2em
/// below. The text engine stacks the lines of a paragraph closer than they
/// stand laid out where a line holds much taller text, so each line is
/// drawn on its own, cut from the others.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  int blue(int color) => color & 0xFF;
  int red(int color) => (color >> 16) & 0xFF;

  test('the line under a line with tall text keeps the top of its glyphs '
      'and none of them is drawn under the tall line', () async {
    // The first line's baseline is 44 down, the tall glyph reaching 9.6
    // below it; the second line's glyphs stand from 62.2 to 78.2.
    final doc = layoutHtml(
      '<p style="margin:0;width:300px;font:16px/1.25 Ahem;color:#00f">'
      'Words <span style="font-size:48px;color:#f00">T</span> and more '
      'words that wrap onto a second line here.</p>',
      width: 320,
      height: 120,
    );
    final pixels = await renderPixels(doc, width: 320, height: 120);
    // Under "Words" between the lines: blank.
    for (var y = 49; y < 61; y++) {
      expect(blue(pixels.at(5, y)), greaterThan(200), reason: 'at y $y');
      expect(red(pixels.at(5, y)), greaterThan(200), reason: 'at y $y');
    }
    // The top of the second line's first glyph.
    expect(red(pixels.at(5, 63)), lessThan(60));
    expect(blue(pixels.at(5, 63)), greaterThan(200));
  });
}
