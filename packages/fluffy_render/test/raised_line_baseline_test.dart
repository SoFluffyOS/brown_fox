import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Text on a line with boxes raised and lowered off its baseline is drawn
/// on the line's baseline: the text engine draws such a line's glyphs on
/// the whole pixel nearest its baseline, not where its line metrics say.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  int lastInkedRow(Pixels pixels, int x, int height) {
    var last = -1;
    for (var y = 0; y < height; y++) {
      if (pixels.at(x, y) != 0xFFFFFFFF) last = y;
    }
    return last;
  }

  test('a line holding both a subscript and a superscript draws its text '
      'where a line holding the superscript alone does', () async {
    // The superscript raises both lines alike, a fraction of a pixel past
    // a whole one; the subscript only deepens the second.
    final document = layoutHtml(
      '<!DOCTYPE html><style>p{position:absolute;top:0;margin:0;'
      'font:14px/20px Ahem}</style>'
      '<p style="left:0">X<sup>x</sup></p>'
      '<p style="left:50px">X<sub>x</sub><sup>x</sup></p>',
      width: 100,
      height: 60,
    );
    final pixels = await renderPixels(document, width: 100, height: 60);
    expect(lastInkedRow(pixels, 55, 60), lastInkedRow(pixels, 5, 60));
  });
}
